use crate::advanced::{auto_bw_mix, auto_tone_from_rgba};

#[test]
fn auto_tone_returns_balanced_values() {
    let w = 16usize;
    let h = 16usize;
    // Dark image -> auto tone should lift exposure
    let mut dark = vec![40u8; w * h * 4];
    for px in dark.as_chunks_mut::<4>().0 {
        px[3] = 255;
    }
    let res = auto_tone_from_rgba(&dark, w, h);
    assert!(
        res.exposure > 0.0,
        "expected positive exposure lift, got {}",
        res.exposure
    );
    assert!(res.contrast >= -1.0 && res.contrast <= 1.0);
}

#[test]
fn auto_bw_mix_returns_8_values() {
    let w = 16usize;
    let h = 16usize;
    let mut warm = vec![0u8; w * h * 4];
    for px in warm.as_chunks_mut::<4>().0 {
        px[0] = 220;
        px[1] = 100;
        px[2] = 60;
        px[3] = 255;
    }
    let mix = auto_bw_mix(&warm, w, h);
    assert_eq!(mix.len(), 8);
}
