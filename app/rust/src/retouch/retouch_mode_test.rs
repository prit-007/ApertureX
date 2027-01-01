use crate::retouch::{ranked_sources, RetouchMode, RetouchPatch};

#[test]
fn retouch_heal_is_frequency_separation() {
    let w = 24usize;
    let h = 24usize;
    let mut rgba = vec![0u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) * 4;
            let v = if x < 12 { 100u8 } else { 180u8 };
            rgba[i] = v;
            rgba[i + 1] = v;
            rgba[i + 2] = v;
            rgba[i + 3] = 255;
        }
    }
    let patch = RetouchPatch {
        target_x: 0.75,
        target_y: 0.5,
        source_x: 0.25,
        source_y: 0.5,
        radius: 0.12,
        feather: 0.3,
        opacity: 1.0,
        mode: RetouchMode::Heal,
        points: Vec::new(),
    };
    let out = crate::retouch::apply_retouch(&rgba, w, h, &[patch]);
    // Healed region should preserve target luminance (~180) rather than copying source (~100)
    let center = out[(12 * w + 18) * 4];
    assert!(
        center > 150,
        "heal should preserve target tone, got {center}"
    );
}

#[test]
fn retouch_remove_auto_source_returns_best_candidate() {
    let w = 32usize;
    let h = 32usize;
    let mut rgba = vec![0u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) * 4;
            // Top half is dark, bottom half is bright (180); target is at (0.5, 0.75) in bright half
            let v = if y < 16 { 30u8 } else { 180u8 };
            rgba[i] = v;
            rgba[i + 1] = v;
            rgba[i + 2] = v;
            rgba[i + 3] = 255;
        }
    }
    let candidates = ranked_sources(&rgba, w, h, 0.5, 0.75, 0.08);
    assert!(!candidates.is_empty());
    // Best candidate should be in the bottom (bright) half, matching the target's surroundings
    let best = candidates[0];
    assert!(
        best.1 >= 0.45,
        "expected best source in matching bright half, got y={}",
        best.1
    );
}
