use crate::mask_effects::{BrushSettings, LocalAdjustments, MaskEffect};

#[test]
fn mask_effect_apply_filters_by_fields() {
    let effect = MaskEffect {
        name: "Soften".into(),
        adjust: LocalAdjustments {
            exposure: 0.75,
            contrast: 0.5,
            ..Default::default()
        },
        group: "Portrait".into(),
        favorite: true,
        fields: vec!["exposure".into()],
        with_amount: false,
        brush: Some(BrushSettings::default()),
        extra: Default::default(),
    };
    let mut target = LocalAdjustments {
        exposure: 0.0,
        contrast: -0.25,
        amount: 0.8,
        ..Default::default()
    };
    effect.apply(&mut target);
    assert!((target.exposure - 0.75).abs() < 1e-6);
    assert!((target.contrast - (-0.25)).abs() < 1e-6);
    assert!((target.amount - 0.8).abs() < 1e-6);
}

#[test]
fn mask_effect_with_amount_sets_mask_amount() {
    let effect = MaskEffect {
        name: "Full".into(),
        adjust: LocalAdjustments {
            amount: 1.5,
            saturation: 0.4,
            ..Default::default()
        },
        group: "General".into(),
        favorite: false,
        fields: vec![],
        with_amount: true,
        brush: None,
        extra: Default::default(),
    };
    let mut target = LocalAdjustments {
        amount: 0.5,
        ..Default::default()
    };
    effect.apply(&mut target);
    assert!((target.amount - 1.5).abs() < 1e-6);
    assert!((target.saturation - 0.4).abs() < 1e-6);
}

#[test]
fn lceffect_json_round_trips_with_all_adjust_fields() {
    // The Dart side emits the full adjust struct; the engine must accept it
    // unchanged (Phase 12 import/export).
    let json = r#"{
      "name": "Soften Skin",
      "adjust": {
        "exposure": 0.1, "contrast": -0.2, "highlights": 0.3, "shadows": 0.0,
        "whites": 0.0, "blacks": 0.0, "temperature": 0.4, "tint": 0.0,
        "saturation": 0.5, "vibrance": 0.0, "clarity": -0.4, "texture": -0.2,
        "dehaze": 0.0, "sharpness": 0.0, "noise": 0.0, "moire": 0.0,
        "defringe": 0.0, "hue": 0.0, "amount": 0.8
      },
      "group": "Portrait",
      "favorite": true,
      "fields": ["clarity", "texture"],
      "withAmount": false,
      "brush": { "size": 0.08, "feather": 60.0, "flow": 75.0, "density": 100.0, "autoMask": true }
    }"#;

    let effect = MaskEffect::from_lceffect_json(json).expect("parse lceffect");
    assert_eq!(effect.name, "Soften Skin");
    assert_eq!(effect.group, "Portrait");
    assert!(effect.favorite);
    assert_eq!(
        effect.fields,
        vec!["clarity".to_string(), "texture".to_string()]
    );
    assert!((effect.adjust.clarity - (-0.4)).abs() < 1e-6);
    assert!((effect.adjust.amount - 0.8).abs() < 1e-6);
    let brush = effect.brush.expect("brush settings");
    assert!(brush.auto_mask);

    let exported = effect.to_lceffect_json().expect("export lceffect");
    let reparsed = MaskEffect::from_lceffect_json(&exported).expect("reparse lceffect");
    assert_eq!(reparsed, effect);
}
