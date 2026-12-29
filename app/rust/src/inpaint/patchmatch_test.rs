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

#[test]
fn patchmatch_removes_object_without_hole_leak() {
    let w = 24usize;
    let h = 24usize;
    let mut rgba = vec![0u8; w * h * 4];
    let mut mask = vec![0u8; w * h];
    for y in 0..h {
        for x in 0..w {
            let i = y * w + x;
            // Clean sky-blue background
            rgba[i * 4] = 80;
            rgba[i * 4 + 1] = 150;
            rgba[i * 4 + 2] = 210;
            rgba[i * 4 + 3] = 255;
            // Red object/person in center to remove
            if (8..16).contains(&x) && (8..16).contains(&y) {
                mask[i] = 255;
                rgba[i * 4] = 240;
                rgba[i * 4 + 1] = 20;
                rgba[i * 4 + 2] = 20;
            }
        }
    }
    let out = complete(&rgba, &mask, w, h);
    for y in 8..16 {
        for x in 8..16 {
            let c = (y * w + x) * 4;
            assert!(
                (out[c] as i32 - 80).abs() <= 5
                    && (out[c + 1] as i32 - 150).abs() <= 5
                    && (out[c + 2] as i32 - 210).abs() <= 5,
                "leaked red object pixel at ({x},{y}): ({}, {}, {})",
                out[c],
                out[c + 1],
                out[c + 2]
            );
        }
    }
}
