use crate::export_options::{output_sharpen, SharpenAmount, SharpenFor};

#[test]
fn output_sharpen_screen_applies_unsharp() {
    let w = 16usize;
    let h = 16usize;
    let mut img = vec![0u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) * 4;
            let v = if x < 8 { 40u8 } else { 200u8 };
            img[i] = v;
            img[i + 1] = v;
            img[i + 2] = v;
            img[i + 3] = 255;
        }
    }
    let original = img.clone();
    output_sharpen(&mut img, w, h, SharpenFor::Screen, SharpenAmount::Standard);
    assert_ne!(img, original);
}
