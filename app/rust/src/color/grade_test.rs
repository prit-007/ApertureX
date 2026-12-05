use crate::color::{grade_pixel_with_global, vibrance_rgb, GradeParams};

#[test]
fn grade_global_wheel_applies_to_all_pixels() {
    let p = GradeParams {
        grade_global_hue: 0.0,
        grade_global_sat: 0.5,
        grade_global_lum: 0.2,
        ..Default::default()
    };

    // Dark pixel and bright pixel both shift toward red/brighter
    let dark = grade_pixel_with_global([0.1, 0.1, 0.1], &p);
    let bright = grade_pixel_with_global([0.7, 0.7, 0.7], &p);
    assert!(dark[0] > dark[2]);
    assert!(bright[0] > bright[2]);
}

#[test]
fn grade_balance_shifts_split() {
    let p_neg = GradeParams {
        grade_shadow_hue: 0.66,
        grade_shadow_sat: 0.6,
        grade_highlight_hue: 0.1,
        grade_highlight_sat: 0.6,
        grade_balance: -0.8,
        ..Default::default()
    };

    let p_pos = GradeParams {
        grade_balance: 0.8,
        ..p_neg
    };

    let mid = [0.5f32, 0.5, 0.5];
    let out_neg = grade_pixel_with_global(mid, &p_neg);
    let out_pos = grade_pixel_with_global(mid, &p_pos);
    // Positive balance favors highlights (warmer, higher R-B);
    // negative balance favors shadows (cooler, lower R-B).
    assert!((out_pos[0] - out_pos[2]) > (out_neg[0] - out_neg[2]));
}

#[test]
fn vibrance_protects_skin_tones() {
    let skin = [0.6f32, 0.4, 0.3];
    let blue = [0.3f32, 0.4, 0.6];
    let boosted_skin = vibrance_rgb(skin, 0.8);
    let boosted_blue = vibrance_rgb(blue, 0.8);
    let skin_delta = (boosted_skin[0] - boosted_skin[2]) - (skin[0] - skin[2]);
    let blue_delta = (boosted_blue[2] - boosted_blue[0]) - (blue[2] - blue[0]);
    assert!(
        blue_delta > skin_delta,
        "vibrance should protect skin tones: blue_delta={blue_delta}, skin_delta={skin_delta}"
    );
}
