use crate::inpaint::complete;

#[test]
fn patchmatch_complete_is_deterministic() {
    let w = 24usize;
    let h = 24usize;
    let mut rgba = vec![0u8; w * h * 4];
    let mut mask = vec![0u8; w * h];
    for y in 0..h {
        for x in 0..w {
            let i = y * w + x;
            rgba[i * 4] = 120;
            rgba[i * 4 + 1] = 140;
            rgba[i * 4 + 2] = 160;
            rgba[i * 4 + 3] = 255;
            if (10..14).contains(&x) && (10..14).contains(&y) {
                mask[i] = 255;
                rgba[i * 4] = 0;
                rgba[i * 4 + 1] = 0;
                rgba[i * 4 + 2] = 0;
            }
        }
    }
    let run1 = complete(&rgba, &mask, w, h);
    let run2 = complete(&rgba, &mask, w, h);
    assert_eq!(run1, run2);
    // Filled center pixel should be close to surrounding color (120, 140, 160), not 0
    let c = (12 * w + 12) * 4;
    assert!(run1[c] > 80, "expected filled R > 80, got {}", run1[c]);
}
