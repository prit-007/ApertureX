//! Persistent content-addressed preview cache with LRU byte eviction,
//! staleness pruning, atomic writes, and deduplicating job pool (Phase 19).

use std::collections::HashMap;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, SystemTime};

/// Bumped whenever the pixel pipeline changes so stale cached frames are never served.
pub const RENDERER_VERSION: u32 = 1;

const CACHEDIR_TAG_CONTENT: &[u8] =
    b"Signature: 8a477f597d28d172789f06886806bc55\n# Created by ApertureX preview cache.\n";

/// Content-addressed key for a baked preview frame.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub struct PreviewCacheKey {
    pub content_hash: [u8; 32],
    pub settings_hash: u64,
    pub width: u32,
    pub height: u32,
    pub renderer_version: u32,
}

impl PreviewCacheKey {
    pub const fn new(
        content_hash: [u8; 32],
        settings_hash: u64,
        width: u32,
        height: u32,
        renderer_version: u32,
    ) -> Self {
        Self {
            content_hash,
            settings_hash,
            width,
            height,
            renderer_version,
        }
    }

    pub fn to_hex(&self) -> String {
        use std::fmt::Write;
        let mut s = String::with_capacity(64 + 1 + 16 + 1 + 24);
        for b in self.content_hash {
            let _ = write!(s, "{b:02x}");
        }
        let _ = write!(
            s,
            "_{:016x}_{}x{}_v{}",
            self.settings_hash, self.width, self.height, self.renderer_version
        );
        s
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct PreviewCacheStats {
    pub entry_count: u32,
    pub total_bytes: u64,
    pub budget_bytes: u64,
}

/// Content-addressed on-disk preview cache with atomic writes and byte-budget LRU eviction.
#[derive(Clone, Debug)]
pub struct PreviewDiskCache {
    root: PathBuf,
    budget_bytes: u64,
}

impl PreviewDiskCache {
    pub fn open(root: impl AsRef<Path>, budget_bytes: u64) -> io::Result<Self> {
        let root = root.as_ref().to_path_buf();
        fs::create_dir_all(&root)?;
        let tag = root.join("CACHEDIR.TAG");
        if !tag.exists() {
            let _ = fs::write(&tag, CACHEDIR_TAG_CONTENT);
        }
        Ok(Self {
            root,
            budget_bytes: budget_bytes.max(1024),
        })
    }

    fn entry_path(&self, key: &PreviewCacheKey) -> PathBuf {
        self.root.join(format!("{}.bin", key.to_hex()))
    }

    pub fn get(&self, key: &PreviewCacheKey) -> io::Result<Option<Vec<u8>>> {
        let p = self.entry_path(key);
        match fs::read(&p) {
            Ok(bytes) => {
                // Touch file to refresh mtime for LRU ordering.
                if let Ok(f) = fs::OpenOptions::new().write(true).open(&p) {
                    let _ = f.set_modified(SystemTime::now());
                }
                Ok(Some(bytes))
            }
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(e),
        }
    }

    pub fn put(&self, key: &PreviewCacheKey, bytes: &[u8]) -> io::Result<()> {
        let target = self.entry_path(key);
        let part = self.root.join(format!("{}.part", key.to_hex()));
        fs::write(&part, bytes)?;
        fs::rename(&part, &target)?;
        let _ = self.evict_to_budget()?;
        Ok(())
    }

    fn list_entries(&self) -> io::Result<Vec<(PathBuf, u64, SystemTime)>> {
        let mut out = Vec::new();
        for entry in fs::read_dir(&self.root)? {
            let entry = entry?;
            let path = entry.path();
            if path.extension().and_then(|e| e.to_str()) != Some("bin") {
                continue;
            }
            if let Ok(meta) = entry.metadata() {
                let mtime = meta.modified().unwrap_or(SystemTime::UNIX_EPOCH);
                out.push((path, meta.len(), mtime));
            }
        }
        Ok(out)
    }

    pub fn evict_to_budget(&self) -> io::Result<u64> {
        let mut entries = self.list_entries()?;
        let mut total: u64 = entries.iter().map(|(_, len, _)| *len).sum();
        if total <= self.budget_bytes {
            return Ok(total);
        }
        entries.sort_by_key(|(_, _, mtime)| *mtime);
        for (path, len, _) in entries {
            if total <= self.budget_bytes {
                break;
            }
            if fs::remove_file(&path).is_ok() {
                total = total.saturating_sub(len);
            }
        }
        Ok(total)
    }

    pub fn prune_stale(&self, max_age: Duration) -> io::Result<u32> {
        let now = SystemTime::now();
        let mut removed = 0u32;
        for (path, _, mtime) in self.list_entries()? {
            if let Ok(age) = now.duration_since(mtime) {
                if age > max_age && fs::remove_file(&path).is_ok() {
                    removed += 1;
                }
            }
        }
        Ok(removed)
    }

    pub fn stats(&self) -> io::Result<PreviewCacheStats> {
        let entries = self.list_entries()?;
        let total_bytes: u64 = entries.iter().map(|(_, len, _)| *len).sum();
        Ok(PreviewCacheStats {
            entry_count: entries.len() as u32,
            total_bytes,
            budget_bytes: self.budget_bytes,
        })
    }

    pub fn clear(&self) -> io::Result<()> {
        for (path, _, _) in self.list_entries()? {
            let _ = fs::remove_file(path);
        }
        Ok(())
    }
}

type InFlightSlot = Arc<(Mutex<Option<Result<Vec<u8>, String>>>, Condvar)>;

/// Deduplicating job pool: concurrent requests for the same `PreviewCacheKey`
/// share one producer execution.
#[derive(Default)]
pub struct JobPool {
    inflight: Mutex<HashMap<PreviewCacheKey, InFlightSlot>>,
}

impl JobPool {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn run_dedup<F>(&self, key: PreviewCacheKey, producer: F) -> Result<Vec<u8>, String>
    where
        F: FnOnce() -> Result<Vec<u8>, String>,
    {
        let (slot, is_owner) = {
            let mut guard = self.inflight.lock().unwrap_or_else(|e| e.into_inner());
            if let Some(existing) = guard.get(&key) {
                (Arc::clone(existing), false)
            } else {
                let s: InFlightSlot = Arc::new((Mutex::new(None), Condvar::new()));
                guard.insert(key, Arc::clone(&s));
                (s, true)
            }
        };

        if is_owner {
            let res = producer();
            {
                let mut rguard = slot.0.lock().unwrap_or_else(|e| e.into_inner());
                *rguard = Some(res.clone());
                slot.1.notify_all();
            }
            let mut guard = self.inflight.lock().unwrap_or_else(|e| e.into_inner());
            guard.remove(&key);
            res
        } else {
            let mut rguard = slot.0.lock().unwrap_or_else(|e| e.into_inner());
            while rguard.is_none() {
                rguard = slot.1.wait(rguard).unwrap_or_else(|e| e.into_inner());
            }
            rguard.as_ref().unwrap().clone()
        }
    }
}
