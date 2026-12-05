use crate::nr::{blemish_detection, dust_detection, joint_colour_nr, speck_brake, FaceBox};

#[test]
fn joint_nr_dyadic_diffusion_two_passes() {
    let w = 16usize;
    let h = 16usize;
    let mut rgba = vec![128u8; w * h * 4];
    for y in 0..h {
        for x in 0..w {
            let i = (y * w + x) * 4;
            if (x + y) % 2 == 0 {
                rgba[i] = 160;
                rgba[i + 2] = 96;
            } else {
                rgba[i] = 96;
                rgba[i + 2] = 160;
            }
            rgba[i + 3] = 255;
        }
    }
    let out = joint_colour_nr(&rgba, w, h, 0.8, 1.5, 0.3);
    let diff_before = (rgba[0] as i32 - rgba[2] as i32).abs();
    let diff_after = (out[0] as i32 - out[2] as i32).abs();
    assert!(diff_after < diff_before);
}

#[test]
fn speck_brake_removes_isoluminant_specks() {
    let w = 9usize;
    let h = 9usize;
    let mut rgba = vec![128u8; w * h * 4];
    for px in rgba.as_chunks_mut::<4>().0 {
        px[3] = 255;
    }
    // Single isolated magenta speck at center (4,4)
    let c = (4 * w + 4) * 4;
    rgba[c] = 200;
    rgba[c + 1] = 80;
    rgba[c + 2] = 200;
    let out = speck_brake(&rgba, w, h, 0.8);
    assert!((out[c] as i32 - 128).abs() < (rgba[c] as i32 - 128).abs());
}

#[test]
fn dust_detection_caps_at_60_spots() {
    let w = 64usize;
    let h = 64usize;
    let mut rgba = vec![200u8; w * h * 4];
    for px in rgba.as_chunks_mut::<4>().0 {
        px[3] = 255;
    }
    // Place 80 dark dust dots in a grid
    for r in 0..8 {
        for c in 0..10 {
            let x = 4 + c * 6;
            let y = 4 + r * 7;
            let i = (y * w + x) * 4;
            rgba[i] = 40;
            rgba[i + 1] = 40;
            rgba[i + 2] = 40;
        }
    }
    let spots = dust_detection(&rgba, w, h);
    assert!(!spots.is_empty());
    assert!(spots.len() <= 60);
}

#[test]
fn blemish_detection_caps_at_6_per_face() {
    let w = 64usize;
    let h = 64usize;
    let mut rgba = vec![0u8; w * h * 4];
    for px in rgba.as_chunks_mut::<4>().0 {
        px[0] = 210;
        px[1] = 160;
        px[2] = 140;
        px[3] = 255;
    }
    // 10 dark/reddish spots inside face
    for k in 0..10 {
        let x = 16 + (k % 5) * 6;
        let y = 16 + (k / 5) * 12;
        let i = (y * w + x) * 4;
        rgba[i] = 150;
        rgba[i + 1] = 70;
        rgba[i + 2] = 70;
    }
    let face = FaceBox {
        x: 0.15,
        y: 0.15,
        w: 0.7,
        h: 0.7,
    };
    let spots = blemish_detection(&rgba, w, h, &[face]);
    assert!(spots.len() <= 6);
}
