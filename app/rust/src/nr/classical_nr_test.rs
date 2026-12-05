use crate::nr::{apply_chroma_nr, apply_luminance_nr, nr_radius};

#[test]
fn luminance_nr_guided_filter() {
    let w = 16usize;
    let h = 16usize;
    let mut rgba = vec![0u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) * 4;
            let base = if x < 8 { 60i32 } else { 200i32 };
            let noise = if (x + y) % 2 == 0 { 15 } else { -15 };
            let v = (base + noise).clamp(0, 255) as u8;
            rgba[i] = v;
            rgba[i + 1] = v;
            rgba[i + 2] = v;
            rgba[i + 3] = 255;
        }
    }
    let out = apply_luminance_nr(&rgba, w, h, 0.8, 0.3);
    // Edge preserved: left side dark, right side bright
    assert!(out[(8 * w + 2) * 4] < 100);
    assert!(out[(8 * w + 13) * 4] > 160);
    assert!(nr_radius(0.5) >= 1.0);
}

#[test]
fn chroma_blur_preserves_luminance() {
    let w = 12usize;
    let h = 12usize;
    let mut rgba = vec![0u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) * 4;
            // Checkerboard color noise with constant luminance
            if (x + y) % 2 == 0 {
                rgba[i] = 150;
                rgba[i + 1] = 110;
                rgba[i + 2] = 110;
            } else {
                rgba[i] = 100;
                rgba[i + 1] = 125;
                rgba[i + 2] = 135;
            }
            rgba[i + 3] = 255;
        }
    }
    let out = apply_chroma_nr(&rgba, w, h, 0.8, 0.5, 0.5);
    let y_in = 0.299 * rgba[0] as f32 + 0.587 * rgba[1] as f32 + 0.114 * rgba[2] as f32;
    let y_out = 0.299 * out[0] as f32 + 0.587 * out[1] as f32 + 0.114 * out[2] as f32;
    assert!(
        (y_in - y_out).abs() < 4.0,
        "luma changed: {y_in} -> {y_out}"
    );
}
