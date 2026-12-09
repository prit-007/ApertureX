use crate::optics::{apply_optics, OpticsParams};

#[test]
fn defringe_purple_range_desaturates() {
    let w = 8usize;
    let h = 8usize;
    let mut rgba = vec![0u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) * 4;
            if x < 3 {
                rgba[i] = 250;
                rgba[i + 1] = 250;
                rgba[i + 2] = 250;
            } else if x == 3 || x == 4 {
                // Purple fringe on contrast edge
                rgba[i] = 210;
                rgba[i + 1] = 30;
                rgba[i + 2] = 220;
            } else {
                rgba[i] = 20;
                rgba[i + 1] = 20;
                rgba[i + 2] = 20;
            }
            rgba[i + 3] = 255;
        }
    }
    let params = OpticsParams {
        defringe_purple_amount: 1.0,
        defringe_purple_hue_min: 0.70,
        defringe_purple_hue_max: 0.95,
        ..Default::default()
    };
    let out = apply_optics(&rgba, w, h, params);
    let edge_i = (4 * w + 3) * 4;
    let chroma_before = (rgba[edge_i] as i32 - rgba[edge_i + 1] as i32).abs();
    let chroma_after = (out[edge_i] as i32 - out[edge_i + 1] as i32).abs();
    assert!(
        chroma_after < chroma_before,
        "expected purple fringe desaturation: before={chroma_before}, after={chroma_after}"
    );
}
