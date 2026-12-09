use crate::mask::{MaskShape, MASK_DEPTH_RANGE, MASK_LUMINANCE};

#[test]
fn luminance_range_mask_produces_ranked_alpha() {
    let shape = MaskShape::LuminanceRange {
        lo: 0.6,
        hi: 0.9,
        feather: 0.1,
    };
    assert_eq!(shape.to_mask_spec().kind, MASK_LUMINANCE);
    let alphas = shape.evaluate_alpha(&[0.1, 0.55, 0.75, 0.95]);
    assert!(alphas[0] < 0.05, "dark pixel out of range: {}", alphas[0]);
    assert!(
        alphas[1] > alphas[0] && alphas[1] < alphas[2],
        "feathered edge must rank between outside and inside: {alphas:?}"
    );
    assert!((alphas[2] - 1.0).abs() < 1e-4, "center must be 1.0");
}

#[test]
fn depth_range_mask_uses_depth_map_input() {
    let enabled = MaskShape::DepthRange {
        min: 0.3,
        max: 0.6,
        feather: 0.05,
        use_depth_map: true,
    };
    assert_eq!(enabled.to_mask_spec().kind, MASK_DEPTH_RANGE);
    let depth = [0.1, 0.45, 0.85];
    let on = enabled.evaluate_alpha(&depth);
    assert!(on[0] < 0.1 && on[1] > 0.9 && on[2] < 0.1, "{on:?}");

    let disabled = MaskShape::DepthRange {
        min: 0.3,
        max: 0.6,
        feather: 0.05,
        use_depth_map: false,
    };
    assert_eq!(disabled.evaluate_alpha(&depth), vec![0.0, 0.0, 0.0]);
}
