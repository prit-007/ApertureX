use crate::preview_cache::{JobPool, PreviewCacheKey, PreviewDiskCache, RENDERER_VERSION};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, SystemTime};

#[test]
fn preview_cache_key_changes_with_the_settings_hash() {
    let h = [7u8; 32];
    let a = PreviewCacheKey::new(h, 1, 1024, 1024, RENDERER_VERSION);
    let b = PreviewCacheKey::new(h, 2, 1024, 1024, RENDERER_VERSION);
    assert_ne!(a, b);
    assert_ne!(a.to_hex(), b.to_hex());
}

#[test]
fn preview_cache_key_is_stable_for_identical_inputs() {
    let h = [3u8; 32];
    let a = PreviewCacheKey::new(h, 42, 800, 600, RENDERER_VERSION);
    let b = PreviewCacheKey::new(h, 42, 800, 600, RENDERER_VERSION);
    assert_eq!(a, b);
    assert_eq!(a.to_hex(), b.to_hex());
}

#[test]
fn preview_cache_key_changes_with_the_renderer_version() {
    let h = [9u8; 32];
    let a = PreviewCacheKey::new(h, 1, 1024, 1024, 7);
    let b = PreviewCacheKey::new(h, 1, 1024, 1024, 8);
    assert_ne!(a, b);
}

#[test]
fn disk_cache_round_trips_an_entry() {
    let dir = std::env::temp_dir().join(format!("ax_pc_rt_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let cache = PreviewDiskCache::open(&dir, 8 * 1024 * 1024).unwrap();
    assert!(dir.join("CACHEDIR.TAG").exists());
    let key = PreviewCacheKey::new([1u8; 32], 11, 2, 2, RENDERER_VERSION);
    let pixels = vec![10u8, 20, 30, 255, 40, 50, 60, 255];
    cache.put(&key, &pixels).unwrap();
    assert_eq!(cache.get(&key).unwrap(), Some(pixels));
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn disk_cache_evicts_lru_over_the_byte_budget() {
    let dir = std::env::temp_dir().join(format!("ax_pc_lru_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    // Minimum budget is 1024 bytes; insert three 600-byte entries.
    let cache = PreviewDiskCache::open(&dir, 1024).unwrap();
    let k1 = PreviewCacheKey::new([1u8; 32], 1, 10, 10, RENDERER_VERSION);
    let k2 = PreviewCacheKey::new([2u8; 32], 2, 10, 10, RENDERER_VERSION);
    let k3 = PreviewCacheKey::new([3u8; 32], 3, 10, 10, RENDERER_VERSION);
    cache.put(&k1, &vec![1u8; 600]).unwrap();
    std::thread::sleep(Duration::from_millis(15));
    cache.put(&k2, &vec![2u8; 600]).unwrap();
    std::thread::sleep(Duration::from_millis(15));
    cache.put(&k3, &vec![3u8; 600]).unwrap();
    assert!(cache.stats().unwrap().total_bytes <= 1024);
    assert!(
        cache.get(&k1).unwrap().is_none(),
        "oldest entry must be evicted"
    );
    assert!(cache.get(&k3).unwrap().is_some());
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn disk_cache_drops_entries_older_than_the_staleness_window() {
    let dir = std::env::temp_dir().join(format!("ax_pc_stale_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let cache = PreviewDiskCache::open(&dir, 8 * 1024 * 1024).unwrap();
    let key = PreviewCacheKey::new([4u8; 32], 99, 4, 4, RENDERER_VERSION);
    cache.put(&key, &[1, 2, 3, 4]).unwrap();
    let p = dir.join(format!("{}.bin", key.to_hex()));
    let old = SystemTime::now() - Duration::from_secs(3600);
    std::fs::OpenOptions::new()
        .write(true)
        .open(&p)
        .unwrap()
        .set_modified(old)
        .unwrap();
    let removed = cache.prune_stale(Duration::from_secs(60)).unwrap();
    assert_eq!(removed, 1);
    assert!(cache.get(&key).unwrap().is_none());
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn job_pool_deduplicates_identical_keys() {
    let pool = Arc::new(JobPool::new());
    let runs = Arc::new(AtomicUsize::new(0));
    let key = PreviewCacheKey::new([5u8; 32], 77, 16, 16, RENDERER_VERSION);

    let p1 = Arc::clone(&pool);
    let r1 = Arc::clone(&runs);
    let t1 = std::thread::spawn(move || {
        p1.run_dedup(key, || {
            r1.fetch_add(1, Ordering::SeqCst);
            std::thread::sleep(Duration::from_millis(40));
            Ok(vec![42u8; 8])
        })
    });

    std::thread::sleep(Duration::from_millis(5));
    let p2 = Arc::clone(&pool);
    let r2 = Arc::clone(&runs);
    let t2 = std::thread::spawn(move || {
        p2.run_dedup(key, || {
            r2.fetch_add(1, Ordering::SeqCst);
            Ok(vec![99u8; 8])
        })
    });

    let v1 = t1.join().unwrap().unwrap();
    let v2 = t2.join().unwrap().unwrap();
    assert_eq!(v1, vec![42u8; 8]);
    assert_eq!(v2, vec![42u8; 8]);
    assert_eq!(runs.load(Ordering::SeqCst), 1);
}
