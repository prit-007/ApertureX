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

#[test]
fn all_export_formats_encode_valid_headers() {
    use crate::export_options::ExportFormat;
    let rgba = vec![128u8; 4 * 4 * 4];
    for fmt in [
        ExportFormat::Jpeg,
        ExportFormat::Png,
        ExportFormat::Tiff,
        ExportFormat::Psd,
        ExportFormat::Avif,
        ExportFormat::RenderedDng,
    ] {
        assert!(fmt.check_implemented().is_ok());
        let bytes = fmt.encode_rgba(&rgba, 4, 4, 90).unwrap();
        assert!(!bytes.is_empty(), "{fmt:?} produced empty output");
    }
    for fmt in [ExportFormat::Webp, ExportFormat::Jxl] {
        assert!(fmt.check_implemented().is_err());
        assert!(
            fmt.encode_rgba(&rgba, 4, 4, 90).is_err(),
            "{fmt:?} must reject unimplemented formats"
        );
    }
    assert!(ExportFormat::Psd
        .encode_rgba(&rgba, 4, 4, 90)
        .unwrap()
        .starts_with(b"8BPS"));
    assert!(ExportFormat::RenderedDng
        .encode_rgba(&rgba, 4, 4, 90)
        .unwrap()
        .starts_with(b"II"));

    // Verify PSD uses PackBits RLE (compression = 1) and shrinks uniform frames.
    let big = vec![128u8; 64 * 64 * 4];
    let psd = ExportFormat::Psd.encode_rgba(&big, 64, 64, 90).unwrap();
    assert_eq!(u16::from_be_bytes([psd[38], psd[39]]), 1);
    assert!(psd.len() < 64 * 64 * 3);

    // Verify RenderedDNG embeds 16-bit strip size (6 bytes/px).
    let dng = ExportFormat::RenderedDng
        .encode_rgba(&rgba, 4, 4, 90)
        .unwrap();
    assert!(dng.len() >= 16 * 6 + 130);
}
