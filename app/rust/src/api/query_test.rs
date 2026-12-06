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

#[test]
fn library_overview_computes_people_and_places_facets() {
    {
        let mut s = crate::session::lock_session();
        s.state.insert(
            "people".into(),
            serde_json::json!([
                {"name": "Alice", "count": 3},
                {"name": "Bob", "count": 2},
            ]),
        );
        s.state.insert(
            "places".into(),
            serde_json::json!([
                {"name": "Paris", "count": 5},
                {"name": "Tokyo", "count": 1},
            ]),
        );
    }
    let overview = library_overview();
    assert_eq!(overview.people.len(), 2);
    assert_eq!(overview.people[0].name, "Alice");
    assert_eq!(overview.people[0].count, 3);
    assert_eq!(overview.places.len(), 2);
    assert_eq!(overview.places[0].name, "Paris");
    assert_eq!(overview.places[0].count, 5);
}
