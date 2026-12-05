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
