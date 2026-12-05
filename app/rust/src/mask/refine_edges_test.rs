use crate::mask::refine_edges;

#[test]
fn refine_edges_softens_mask_boundary() {
    let w = 16usize;
    let h = 16usize;
    let mut rgba = vec![0u8; w * h * 4];
    let mut alpha = vec![0.0f32; w * h];
    for y in 0..h {
        for x in 0..w {
            let idx = y * w + x;
            let lum = 128u8;
            rgba[idx * 4] = lum;
            rgba[idx * 4 + 1] = lum;
            rgba[idx * 4 + 2] = lum;
            rgba[idx * 4 + 3] = 255;
            alpha[idx] = if x < 8 { 1.0 } else { 0.0 };
        }
    }
    let refined = refine_edges(&rgba, w, h, &alpha, 0.8);
    // Boundary column x=7 or x=8 should have intermediate softness (0 < v < 1)
    let boundary_left = refined[8 * w + 7];
    let boundary_right = refined[8 * w + 8];
    assert!(
        (boundary_left > 0.0 && boundary_left < 1.0)
            || (boundary_right > 0.0 && boundary_right < 1.0),
        "expected soft boundary, got left={boundary_left}, right={boundary_right}"
    );
}
