use crate::decode::SourceLevel;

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
