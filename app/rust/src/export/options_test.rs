use crate::export_options::{ExportOptions, Resize, ResizeMode};
use serde_json::json;

#[test]
fn export_options_from_json_unknown_key_rejected() {
    let result = ExportOptions::from_params(&json!({ "qualty": 5 }));
    assert!(result.is_err());
}

#[test]
fn export_options_from_params_strict_validation() {
    let opts = ExportOptions::from_params(&json!({
        "format": "jpeg",
        "quality": 90,
        "resize": { "mode": "longEdge", "value": 2048.0, "height": 2048, "dontEnlarge": true }
    }));
    assert!(opts.is_ok(), "unexpected err: {:?}", opts.err());
    assert_eq!(opts.unwrap().quality, 90);
}

#[test]
fn export_options_known_keys_only_drops_unknown() {
    let cleaned = ExportOptions::known_keys_only(&json!({
        "format": "jpeg",
        "unknown_key": "x"
    }));
    assert!(!cleaned.as_object().unwrap().contains_key("unknown_key"));
    assert!(cleaned.as_object().unwrap().contains_key("format"));
}

#[test]
fn resize_apply_long_edge() {
    let r = Resize {
        mode: ResizeMode::LongEdge,
        value: 2048.0,
        height: 2048,
        dont_enlarge: true,
    };
    let (w, h) = r.apply(4000.0, 3000.0);
    assert_eq!(w, 2048);
    assert_eq!(h, 1536);
}
