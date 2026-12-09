//! LRU Disk Cache keyed by `path + settings_hash` (Phase 6).

use std::collections::VecDeque;
use std::fs;
use std::path::{Path, PathBuf};

/// An LRU-bounded on-disk cache storing decoded/rendered blobs keyed by `path` + `settings_hash`.
#[derive(Debug)]
pub struct DiskCache {
    root: PathBuf,
    budget_bytes: usize,
    entries: VecDeque<(String, usize)>,
    total_bytes: usize,
}

impl DiskCache {
    pub fn new(root: impl AsRef<Path>, budget_bytes: usize) -> std::io::Result<Self> {
        let root = root.as_ref().to_path_buf();
        fs::create_dir_all(&root)?;
        Ok(Self {
            root,
            budget_bytes: budget_bytes.max(1024),
            entries: VecDeque::new(),
            total_bytes: 0,
        })
    }

    /// Computes a deterministic cache key from `path`, `settings_hash`, and `target_long`.
    pub fn cache_key(path: &str, settings_hash: u64, target_long: u32) -> String {
        let mut h = 0xcbf2_9ce4_8422_2325u64 ^ settings_hash;
        for b in path.as_bytes() {
            h ^= *b as u64;
            h = h.wrapping_mul(0x0100_0000_01b3);
        }
        format!("{h:016x}_{target_long}")
    }

    pub fn total_bytes(&self) -> usize {
        self.total_bytes
    }

    pub fn put(&mut self, key: &str, data: &[u8]) -> std::io::Result<()> {
        let p = self.root.join(format!("{key}.bin"));
        fs::write(&p, data)?;
        self.remove_entry(key);
        self.entries.push_back((key.to_string(), data.len()));
        self.total_bytes += data.len();
        self.evict_to_budget();
        Ok(())
    }

    pub fn get(&mut self, key: &str) -> Option<Vec<u8>> {
        let pos = self.entries.iter().position(|(k, _)| k == key)?;
        let p = self.root.join(format!("{key}.bin"));
        let bytes = fs::read(&p).ok()?;
        let entry = self.entries.remove(pos)?;
        self.entries.push_back(entry);
        Some(bytes)
    }

    fn remove_entry(&mut self, key: &str) {
        if let Some(pos) = self.entries.iter().position(|(k, _)| k == key) {
            if let Some((_, sz)) = self.entries.remove(pos) {
                self.total_bytes = self.total_bytes.saturating_sub(sz);
            }
        }
    }

    pub fn evict_to_budget(&mut self) {
        while self.total_bytes > self.budget_bytes && self.entries.len() > 1 {
            if let Some((old_key, old_sz)) = self.entries.pop_front() {
                self.total_bytes = self.total_bytes.saturating_sub(old_sz);
                let _ = fs::remove_file(self.root.join(format!("{old_key}.bin")));
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn disk_cache_roundtrip_and_lru_eviction() {
        let dir = std::env::temp_dir().join("ax_disk_cache_test");
        let _ = fs::remove_dir_all(&dir);
        let mut cache = DiskCache::new(&dir, 2048).unwrap();
        let k1 = DiskCache::cache_key("/a.jpg", 1, 512);
        let k2 = DiskCache::cache_key("/b.jpg", 2, 512);
        let k3 = DiskCache::cache_key("/c.jpg", 3, 512);
        cache.put(&k1, &vec![1u8; 900]).unwrap();
        cache.put(&k2, &vec![2u8; 900]).unwrap();
        assert!(cache.get(&k1).is_some()); // promotes k1
        cache.put(&k3, &vec![3u8; 900]).unwrap(); // evicts k2 (LRU)
        assert!(cache.get(&k2).is_none());
        assert!(cache.get(&k1).is_some());
        assert!(cache.total_bytes() <= 2048);
        let _ = fs::remove_dir_all(&dir);
    }
}
