use crate::advanced::{
    apply_hdr_edit, apply_redeye, apply_treatment, migrate_process, HdrEdit, ProcessVersion,
    RedEyeSpot, SettingsGroup, Treatment,
};

#[test]
fn treatment_toggle_switches_color_bw() {
    let rgb = [0.8f32, 0.3, 0.2];
    let bw = apply_treatment(rgb, Treatment::Bw, &[0.0; 8]);
    assert!((bw[0] - bw[1]).abs() < 1e-5);
    assert!((bw[1] - bw[2]).abs() < 1e-5);

    let color = apply_treatment(rgb, Treatment::Color, &[0.0; 8]);
    assert_eq!(color, rgb);
}

#[test]
fn hdr_edit_tone_maps_headroom() {
    let hdr = HdrEdit {
        max_ev: 2.0,
        sdr_brightness: 0.2,
        sdr_contrast: 0.1,
        sdr_highlights: -0.3,
        sdr_shadows: 0.2,
        sdr_whites: 0.0,
        sdr_clarity: 0.0,
    };
    let out = apply_hdr_edit([1.8, 0.9, 0.4], &hdr);
    assert!(out[0] <= 1.0 && out[0] > 0.0);
}

#[test]
fn process_version_migrates_v1_to_v7() {
    let mut controls = std::collections::HashMap::new();
    controls.insert("recovery".into(), 0.8);
    controls.insert("fillLight".into(), 0.6);
    controls.insert("brightness".into(), 0.4);
    let migrated = migrate_process(ProcessVersion::V1, ProcessVersion::V7, &mut controls);
    assert_eq!(migrated, ProcessVersion::V7);
    assert!((controls.get("highlights").copied().unwrap_or(-1.0) + 0.8).abs() < 1e-6);
    assert!((controls.get("shadows").copied().unwrap_or(-1.0) - 0.6).abs() < 1e-6);
    assert!((controls.get("exposure").copied().unwrap_or(-1.0) - 0.2).abs() < 1e-6);
    assert!(!controls.contains_key("recovery"));
    assert!(!controls.contains_key("fillLight"));
    assert!(!controls.contains_key("brightness"));
}

#[test]
fn settings_groups_has_14_plus_groups() {
    assert!(SettingsGroup::all().len() >= 14);
}

#[test]
fn redeye_correction_darkens_red_pupil() {
    let w = 16usize;
    let h = 16usize;
    let mut rgba = vec![180u8; w * h * 4];
    let c = (8 * w + 8) * 4;
    rgba[c] = 230;
    rgba[c + 1] = 30;
    rgba[c + 2] = 30;
    let spot = RedEyeSpot {
        x: 8.0 / 15.0,
        y: 8.0 / 15.0,
        radius: 0.15,
        darken: 0.8,
    };
    let out = apply_redeye(&rgba, w, h, &[spot]);
    assert!(
        out[c] < rgba[c],
        "expected darkened red pupil: {} -> {}",
        rgba[c],
        out[c]
    );
}
