//! Manual perspective & transform homography (Phase 10, LightCraft parity).

/// Composes manual transform sliders into a 3×3 row-major homography matrix:
/// vertical/horizontal keystone, rotation (degrees), aspect (-1..1), scale, offset_x/y.
pub fn manual(
    vertical: f32,
    horizontal: f32,
    rotate_deg: f32,
    aspect: f32,
    scale: f32,
    offset_x: f32,
    offset_y: f32,
) -> [f32; 9] {
    let rad = rotate_deg.to_radians();
    let (s, c) = rad.sin_cos();
    let sx = scale.max(0.05) * (1.0 + aspect * 0.5).max(0.2);
    let sy = scale.max(0.05) * (1.0 - aspect * 0.5).max(0.2);

    // Rotation + scale + translation
    let rot_scale = [
        c * sx,
        -s * sx,
        offset_x,
        s * sy,
        c * sy,
        offset_y,
        0.0,
        0.0,
        1.0,
    ];

    // Keystone projection terms
    let k = [
        1.0,
        0.0,
        0.0,
        0.0,
        1.0,
        0.0,
        horizontal * 0.35,
        vertical * 0.35,
        1.0,
    ];

    compose_homography(rot_scale, k)
}

/// Multiplies two 3×3 row-major homographies: `a ∘ b`.
pub fn compose_homography(a: [f32; 9], b: [f32; 9]) -> [f32; 9] {
    let mut out = [0.0f32; 9];
    for r in 0..3 {
        for c in 0..3 {
            out[r * 3 + c] = a[r * 3] * b[c] + a[r * 3 + 1] * b[3 + c] + a[r * 3 + 2] * b[6 + c];
        }
    }
    out
}
