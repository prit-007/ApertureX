use super::*;

#[test]
fn tone_curve_evaluates_parametric_points() {
    let curve = ToneCurveInfo::parametric(0.0, 0.0, 0.0, 0.0);
    assert_eq!(curve.master.len(), CURVE_SAMPLES);
    assert!((curve.master[0] - 0.0).abs() < 1e-4);
    assert!((curve.master[CURVE_SAMPLES - 1] - 1.0).abs() < 1e-4);
}

#[test]
fn white_balance_modes_returns_preset_list() {
    let modes = white_balance_modes();
    assert!(modes.iter().any(|m| m.id == "asShot"));
    assert!(modes.iter().any(|m| m.id == "daylight"));
}

#[test]
fn presets_returns_builtin_and_user() {
    let list = presets();
    assert!(!list.is_empty());
}
