use super::*;
use std::sync::Arc;

fn make_entry(src_ptr: usize, geo: u64, img: Arc<Vec<u8>>, width: u32, height: u32) -> CacheEntry {
    CacheEntry {
        src_ptr,
        geo,
        prepared: Prepared {
            img,
            width,
            height,
            log_l: None,
            base: None,
            clarity_blur: None,
            texture_blur: None,
            sharpen_blur: None,
            dark: None,
            chroma_blur: None,
            px_per_long: width.max(height) as f64,
        },
    }
}

#[test]
fn stage_cache_get_put_evicts_lru() {
    let cache = StageCache::new(2);
    let img_a = Arc::new(vec![1u8; 16]);
    let img_b = Arc::new(vec![2u8; 16]);
    let img_c = Arc::new(vec![3u8; 16]);

    cache.put(make_entry(100, 1, img_a, 2, 2));
    cache.put(make_entry(100, 2, img_b, 2, 2));
    cache.put(make_entry(100, 3, img_c, 2, 2)); // evicts (100, 1)

    assert!(cache.get(100, 1).is_none());
    assert!(cache.get(100, 2).is_some());
    assert!(cache.get(100, 3).is_some());
    assert_eq!(cache.len(), 2);
}

#[test]
fn stage_cache_bytes_counts_unique_buffers() {
    let cache = StageCache::new(2);
    let shared_img = Arc::new(vec![42u8; 64]);
    let shared_plane = Arc::new(vec![0.5f32; 16]);

    let mut e1 = make_entry(100, 1, Arc::clone(&shared_img), 4, 4);
    e1.prepared.log_l = Some(Arc::clone(&shared_plane));
    let mut e2 = make_entry(100, 2, Arc::clone(&shared_img), 4, 4);
    e2.prepared.log_l = Some(Arc::clone(&shared_plane));

    cache.put(e1);
    cache.put(e2);

    // Unique bytes = 64 (shared_img) + 16 * 4 (shared_plane) = 128
    assert_eq!(cache.bytes(), 64 + 16 * std::mem::size_of::<f32>());
}
