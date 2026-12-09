//! WebP encode round-trip test (Phase 30).
//!
//! Verifies that WebP encoding via `image_webp::WebPEncoder` produces
//! decodable output with matching dimensions and content, using
//! `image_webp::WebPDecoder` for the decode half.

use crate::export::encode_webp;
use image_webp::WebPDecoder;
use std::io::Cursor;

fn make_test_rgba(w: u32, h: u32) -> Vec<u8> {
    let mut rgba = Vec::with_capacity((w * h * 4) as usize);
    for y in 0..h {
        for x in 0..w {
            let r = (x * 255 / w.max(1)) as u8;
            let g = (y * 255 / h.max(1)) as u8;
            let b = 128u8;
            rgba.push(r);
            rgba.push(g);
            rgba.push(b);
            rgba.push(255);
        }
    }
    rgba
}

fn decode_webp(encoded: &[u8]) -> (u32, u32, Vec<u8>) {
    let mut decoder = WebPDecoder::new(Cursor::new(encoded)).expect("WebP should be decodable");
    let (w, h) = decoder.dimensions();
    let mut buf = vec![0u8; (w * h * 4) as usize];
    decoder
        .read_image(&mut buf)
        .expect("WebP decode should succeed");
    (w, h, buf)
}

#[test]
fn webp_encode_decodes_back() {
    let w = 64;
    let h = 64;
    let src = make_test_rgba(w, h);

    // Encode with lossless quality (100)
    let encoded = encode_webp(&src, w, h, 100).expect("WebP encode should succeed");

    // Verify output is non-empty and starts with RIFF header
    assert!(!encoded.is_empty());
    assert_eq!(
        &encoded[0..4],
        b"RIFF",
        "WebP should start with RIFF header"
    );
    assert_eq!(&encoded[8..12], b"WEBP", "WebP should have WEBP signature");

    // Decode back using WebPDecoder
    let (dw, dh, decoded_rgba) = decode_webp(&encoded);
    assert_eq!(dw, w, "decoded width should match");
    assert_eq!(dh, h, "decoded height should match");

    // Verify pixel content is preserved (lossless)
    for i in 0..(w * h) {
        let src_pixel = &src[(i * 4) as usize..(i * 4 + 4) as usize];
        let dst_pixel = &decoded_rgba[(i * 4) as usize..(i * 4 + 4) as usize];
        assert_eq!(
            src_pixel, dst_pixel,
            "pixel {i} should be preserved exactly in lossless WebP"
        );
    }
}

#[test]
fn webp_encode_lossy_quality() {
    let w = 32;
    let h = 32;
    let src = make_test_rgba(w, h);

    // Encode with lower quality (lossy)
    let encoded = encode_webp(&src, w, h, 50).expect("WebP encode should succeed");

    assert!(!encoded.is_empty());
    assert_eq!(&encoded[0..4], b"RIFF");

    // Decode back
    let (dw, dh, _) = decode_webp(&encoded);
    assert_eq!(dw, w);
    assert_eq!(dh, h);
}

#[test]
fn webp_encode_rejects_invalid_dimensions() {
    let err = encode_webp(&[], 0, 0, 100).unwrap_err();
    assert!(err.contains("dimensions"), "unexpected error: {err}");

    let err = encode_webp(&[], 100, 0, 100).unwrap_err();
    assert!(err.contains("dimensions"), "unexpected error: {err}");
}

#[test]
fn webp_encode_rejects_buffer_mismatch() {
    let src = vec![0u8; 100]; // wrong size for 10x10 image (needs 400 bytes)
    let err = encode_webp(&src, 10, 10, 100).unwrap_err();
    assert!(
        err.contains("length") || err.contains("expected"),
        "unexpected error: {err}"
    );
}
