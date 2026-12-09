use crate::advanced::{apply_hdr_edit, HdrEdit};

fn hdr_with() -> HdrEdit {
    HdrEdit {
        max_ev: 0.0,
        sdr_brightness: 0.0,
        sdr_contrast: 0.0,
        sdr_highlights: 0.0,
        sdr_shadows: 0.0,
        sdr_whites: 0.0,
        sdr_clarity: 0.0,
    }
}

#[test]
fn sdr_highlights_pull_bright_pixels_down() {
    let mut hdr = hdr_with();
    hdr.sdr_highlights = 1.0;
    let bright = apply_hdr_edit([0.9, 0.9, 0.9], &hdr)[0];
    let dark = apply_hdr_edit([0.2, 0.2, 0.2], &hdr)[0];
    assert!(bright < 0.9, "highlights must come down, got {bright}");
    assert!(
        (dark - 0.2).abs() < 0.02,
        "shadows must be untouched, got {dark}"
    );
}

#[test]
fn sdr_shadows_lift_dark_pixels() {
    let mut hdr = hdr_with();
    hdr.sdr_shadows = 1.0;
    let dark = apply_hdr_edit([0.2, 0.2, 0.2], &hdr)[0];
    let bright = apply_hdr_edit([0.9, 0.9, 0.9], &hdr)[0];
    assert!(dark > 0.2, "shadows must lift, got {dark}");
    assert!(
        (bright - 0.9).abs() < 0.02,
        "highlights must be untouched, got {bright}"
    );
}

#[test]
fn sdr_whites_shift_the_upper_range() {
    let mut hdr = hdr_with();
    hdr.sdr_whites = 1.0;
    let bright = apply_hdr_edit([0.95, 0.95, 0.95], &hdr)[0];
    let dark = apply_hdr_edit([0.3, 0.3, 0.3], &hdr)[0];
    assert!(bright > 0.95, "whites must raise the top end, got {bright}");
    assert!(
        (dark - 0.3).abs() < 0.02,
        "lower range must be untouched, got {dark}"
    );
}

#[test]
fn sdr_clarity_adds_midtone_contrast() {
    let mut hdr = hdr_with();
    hdr.sdr_clarity = 1.0;
    let upper_mid = apply_hdr_edit([0.6, 0.6, 0.6], &hdr)[0];
    let lower_mid = apply_hdr_edit([0.4, 0.4, 0.4], &hdr)[0];
    assert!(
        upper_mid > 0.6,
        "clarity must push upper midtones up, got {upper_mid}"
    );
    assert!(
        lower_mid < 0.4,
        "clarity must push lower midtones down, got {lower_mid}"
    );
}

#[test]
fn neutral_hdr_edit_is_transparent_for_midtones() {
    let hdr = hdr_with();
    let v = apply_hdr_edit([0.5, 0.5, 0.5], &hdr)[0];
    assert!(
        (v - 0.5).abs() < 1e-3,
        "neutral HDR edit must not shift tones, got {v}"
    );
}
