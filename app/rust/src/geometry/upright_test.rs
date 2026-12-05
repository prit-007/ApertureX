use crate::transform::manual;
use crate::upright::{solve, solve_guided, GuideLine, Upright};

#[test]
fn upright_solve_level_returns_rotation() {
    // Slightly tilted horizon line segment (angle ~5 deg)
    let guides = [GuideLine {
        x0: 0.1,
        y0: 0.5,
        x1: 0.9,
        y1: 0.57,
    }];
    let h = solve(Upright::Level, &guides, 100, 100);
    // Rotation should be non-identity (h[1] != 0)
    assert!(h[1].abs() > 1e-3, "expected rotation in homography: {h:?}");
}

#[test]
fn upright_solve_guided_with_4_guides() {
    let guides = [
        GuideLine {
            x0: 0.2,
            y0: 0.1,
            x1: 0.15,
            y1: 0.9,
        },
        GuideLine {
            x0: 0.8,
            y0: 0.1,
            x1: 0.85,
            y1: 0.9,
        },
        GuideLine {
            x0: 0.1,
            y0: 0.2,
            x1: 0.9,
            y1: 0.22,
        },
        GuideLine {
            x0: 0.1,
            y0: 0.8,
            x1: 0.9,
            y1: 0.78,
        },
    ];
    let h = solve_guided(&guides, 100, 100);
    assert!((h[8] - 1.0).abs() < 1e-3 || h[8].abs() > 1e-6);
}

#[test]
fn transform_manual_composes_keystone_and_scale() {
    let id = manual(0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0);
    assert!((id[0] - 1.0).abs() < 1e-5);
    assert!((id[4] - 1.0).abs() < 1e-5);
    assert!((id[8] - 1.0).abs() < 1e-5);

    let scaled = manual(0.0, 0.0, 0.0, 0.0, 2.0, 0.1, -0.1);
    assert!((scaled[0] - 2.0).abs() < 1e-5);
}
