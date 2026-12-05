//! Upright perspective & auto-straighten solver (Phase 10, LightCraft parity).

#[cfg(test)]
#[path = "geometry/upright_test.rs"]
mod upright_test;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Upright {
    #[default]
    Off = 0,
    Auto = 1,
    Guided = 2,
    Level = 3,
    Vertical = 4,
    Full = 5,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct GuideLine {
    pub x0: f32,
    pub y0: f32,
    pub x1: f32,
    pub y1: f32,
}

const IDENTITY: [f32; 9] = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];

/// Solves an Upright homography for `mode` given up to 4 user/detected guides.
pub fn solve(mode: Upright, guides: &[GuideLine], w: usize, h: usize) -> [f32; 9] {
    match mode {
        Upright::Off => IDENTITY,
        Upright::Level => {
            let mut sum_sin = 0.0f32;
            let mut sum_cos = 0.0f32;
            for g in guides {
                let dx = (g.x1 - g.x0) * w as f32;
                let dy = (g.y1 - g.y0) * h as f32;
                if dx.abs() > dy.abs() {
                    let ang = dy.atan2(dx);
                    sum_sin += ang.sin();
                    sum_cos += ang.cos();
                }
            }
            if sum_cos == 0.0 && sum_sin == 0.0 {
                IDENTITY
            } else {
                let deg = (-sum_sin.atan2(sum_cos)).to_degrees();
                crate::transform::manual(0.0, 0.0, deg, 0.0, 1.0, 0.0, 0.0)
            }
        }
        Upright::Vertical => {
            let mut tilt = 0.0f32;
            let mut count = 0.0f32;
            for g in guides {
                let dx = (g.x1 - g.x0) * w as f32;
                let dy = (g.y1 - g.y0) * h as f32;
                if dy.abs() > dx.abs() && dy.abs() > 1e-3 {
                    tilt += dx / dy;
                    count += 1.0;
                }
            }
            let v = if count > 0.0 {
                (tilt / count).clamp(-1.0, 1.0)
            } else {
                0.0
            };
            crate::transform::manual(v, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0)
        }
        Upright::Auto | Upright::Full => solve_guided(guides, w, h),
        Upright::Guided => solve_guided(guides, w, h),
    }
}

/// Solves a rectification homography from up to 4 guided lines.
pub fn solve_guided(guides: &[GuideLine], w: usize, h: usize) -> [f32; 9] {
    if guides.is_empty() {
        return IDENTITY;
    }
    let level_h = solve(Upright::Level, &guides[..guides.len().min(4)], w, h);
    let vert_h = solve(Upright::Vertical, &guides[..guides.len().min(4)], w, h);
    crate::transform::compose_homography(vert_h, level_h)
}

/// Estimates a dominant horizon straighten angle (degrees) from image gradients.
pub fn auto_straighten_angle(rgba: &[u8], w: usize, h: usize) -> f32 {
    if w < 4 || h < 4 || rgba.len() != w * h * 4 {
        return 0.0;
    }
    let luma = |x: usize, y: usize| -> f32 {
        let i = (y * w + x) * 4;
        0.299 * rgba[i] as f32 + 0.587 * rgba[i + 1] as f32 + 0.114 * rgba[i + 2] as f32
    };
    let mut sum_sin = 0.0f32;
    let mut sum_cos = 0.0f32;
    for y in 1..(h - 1) {
        for x in 1..(w - 1) {
            let gx = luma(x + 1, y) - luma(x - 1, y);
            let gy = luma(x, y + 1) - luma(x, y - 1);
            let mag = (gx * gx + gy * gy).sqrt();
            if mag > 20.0 && gy.abs() > gx.abs() {
                let ang = (-gx).atan2(gy) * 2.0;
                sum_sin += mag * ang.sin();
                sum_cos += mag * ang.cos();
            }
        }
    }
    if sum_sin == 0.0 && sum_cos == 0.0 {
        0.0
    } else {
        (0.5 * sum_sin.atan2(sum_cos))
            .to_degrees()
            .clamp(-15.0, 15.0)
    }
}
