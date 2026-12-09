use crate::advanced::settings_hash64;
use crate::decode::SourceLevel;
use crate::disk_cache::DiskCache;

#[test]
fn decode_level_returns_thumb_for_small_target() {
    assert_eq!(SourceLevel::for_size(256), SourceLevel::Thumb);
}

#[test]
fn decode_level_returns_preview_for_medium_target() {
    assert_eq!(SourceLevel::for_size(1024), SourceLevel::Preview);
}

#[test]
fn decode_level_returns_full_for_large_target() {
    assert_eq!(SourceLevel::for_size(4000), SourceLevel::Full);
}

#[test]
fn decode_level_settings_hash_changes_cache_key() {
    let path = "/photo.jpg";
    let target = 1024;
    let key_v1 = DiskCache::cache_key(path, settings_hash64("[\"exposure\",0.0]".into()), target);
    let key_v2 = DiskCache::cache_key(path, settings_hash64("[\"exposure\",1.0]".into()), target);
    assert_ne!(
        key_v1, key_v2,
        "different settings_hash must invalidate the disk cache"
    );
}
