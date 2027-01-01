//! Retouching engine: Clone Stamp, Poisson Seamless Healing, Frequency-Separation
//! Skin Smooth, Oklab-Targeted Eye/Teeth Retouch, and Content-Aware Fill.
//!
//! Non-destructive parametric patch & freehand polyline stroke repair:
//! - `Clone`: Direct feathered copy from source to target.
//! - `Heal` / `Remove`: Linear-RGB Red-Black Gauss-Seidel SOR Poisson solver
//!   ($\nabla^2 f = \nabla^2 S$ inside $\Omega$, $f|_{\partial \Omega} = T|_{\partial \Omega}$).
//! - `SkinSmooth`: Guided-filter frequency separation in linear RGB preserving
//!   high-frequency pores/micro-texture while smoothing low-frequency blotches.
//! - `EyeBrighten` / `TeethWhiten`: Oklab chroma/luminance-gated portrait retouch.
//! - `Fill`: Neural LaMa inpainting with PatchMatch fallback over polyline masks.

use crate::color::{linear_to_srgb, oklab_to_srgb, srgb_to_linear, srgb_to_oklab};
use crate::spatial::guided_filter_channel;

/// Mode of retouching.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum RetouchMode {
    Heal,
    Clone,
    SkinSmooth,
    EyeBrighten,
    TeethWhiten,
    Remove,
    Fill,
}

/// A single retouch patch or freehand polyline stroke (normalized coordinates `0..1`).
#[derive(Clone, Debug, PartialEq)]
pub struct RetouchPatch {
    pub target_x: f32,
    pub target_y: f32,
    pub source_x: f32,
    pub source_y: f32,
    pub radius: f32,
    pub feather: f32,
    pub opacity: f32,
    pub mode: RetouchMode,
    /// Optional polyline stroke vertices in normalized `[0..1]` space.
    /// When empty, `(target_x, target_y)` is evaluated as a single circular spot.
    pub points: Vec<(f32, f32)>,
}

/// Bilinear channel sample with clamp.
#[inline(always)]
fn sample_channel_bilinear(rgba: &[u8], w: usize, h: usize, x: f32, y: f32, c: usize) -> f32 {
    let x = x.clamp(0.0, (w - 1) as f32);
    let y = y.clamp(0.0, (h - 1) as f32);
    let x0 = x.floor() as usize;
    let y0 = y.floor() as usize;
    let x1 = (x0 + 1).min(w - 1);
    let y1 = (y0 + 1).min(h - 1);
    let fx = x - x0 as f32;
    let fy = y - y0 as f32;

    let v00 = rgba[(y0 * w + x0) * 4 + c] as f32;
    let v10 = rgba[(y0 * w + x1) * 4 + c] as f32;
    let v01 = rgba[(y1 * w + x0) * 4 + c] as f32;
    let v11 = rgba[(y1 * w + x1) * 4 + c] as f32;

    let top = v00 * (1.0 - fx) + v10 * fx;
    let bottom = v01 * (1.0 - fx) + v11 * fx;
    top * (1.0 - fy) + bottom * fy
}

/// Computes the smoothstep feather weight `0..1` given distance `d` and radius `r`.
#[inline(always)]
fn feather_weight(d: f32, r: f32, feather: f32, opacity: f32) -> f32 {
    if d >= r || r <= 1e-4 {
        return 0.0;
    }
    let r_in = r * (1.0 - feather.clamp(0.0, 1.0));
    let t = if d <= r_in {
        1.0
    } else {
        let f = (d - r_in) / (r - r_in);
        1.0 - (f * f * (3.0 - 2.0 * f))
    };
    (t * opacity.clamp(0.0, 1.0)).clamp(0.0, 1.0)
}

/// Returns the patch vertices in pixel coordinates (`[(px, py), ...]`).
fn patch_points_px(patch: &RetouchPatch, w: usize, h: usize) -> Vec<(f32, f32)> {
    let wf = (w - 1) as f32;
    let hf = (h - 1) as f32;
    if patch.points.is_empty() {
        vec![(patch.target_x * wf, patch.target_y * hf)]
    } else {
        patch
            .points
            .iter()
            .map(|&(nx, ny)| (nx * wf, ny * hf))
            .collect()
    }
}

/// Minimum Euclidean distance from `(px, py)` to the polyline `pts` (capsule SDF).
#[inline]
fn dist_to_polyline_px(px: f32, py: f32, pts: &[(f32, f32)]) -> f32 {
    if pts.is_empty() {
        return f32::MAX;
    }
    if pts.len() == 1 {
        let dx = px - pts[0].0;
        let dy = py - pts[0].1;
        return (dx * dx + dy * dy).sqrt();
    }
    let mut min_d2 = f32::MAX;
    for seg in pts.windows(2) {
        let (ax, ay) = seg[0];
        let (bx, by) = seg[1];
        let abx = bx - ax;
        let aby = by - ay;
        let len2 = abx * abx + aby * aby;
        let d2 = if len2 <= 1e-8 {
            (px - ax) * (px - ax) + (py - ay) * (py - ay)
        } else {
            let t = (((px - ax) * abx + (py - ay) * aby) / len2).clamp(0.0, 1.0);
            let cx = ax + t * abx;
            let cy = ay + t * aby;
            (px - cx) * (px - cx) + (py - cy) * (py - cy)
        };
        if d2 < min_d2 {
            min_d2 = d2;
        }
    }
    min_d2.sqrt()
}

/// Computes the clamped ROI bounding box `(x0, y0, x1, y1)` for a patch + radius.
fn patch_roi_bounds(
    pts_px: &[(f32, f32)],
    r_px: f32,
    w: usize,
    h: usize,
    pad: f32,
) -> (usize, usize, usize, usize) {
    let mut min_x = f32::MAX;
    let mut max_x = f32::MIN;
    let mut min_y = f32::MAX;
    let mut max_y = f32::MIN;
    for &(x, y) in pts_px {
        min_x = min_x.min(x);
        max_x = max_x.max(x);
        min_y = min_y.min(y);
        max_y = max_y.max(y);
    }
    let reach = r_px + pad;
    let x0 = (min_x - reach).floor().max(0.0) as usize;
    let x1 = (max_x + reach).ceil().min((w - 1) as f32) as usize;
    let y0 = (min_y - reach).floor().max(0.0) as usize;
    let y1 = (max_y + reach).ceil().min((h - 1) as f32) as usize;
    (x0, y0, x1, y1)
}

/// Solves $\nabla^2 f = \nabla^2 S$ inside `inside` mask with Dirichlet boundary
/// $f|_{\partial \Omega} = T|_{\partial \Omega}$ via Red-Black Gauss-Seidel SOR.
#[allow(clippy::too_many_arguments)]
fn apply_poisson_heal(
    rgba: &mut [u8],
    w: usize,
    h: usize,
    pts_px: &[(f32, f32)],
    r_px: f32,
    patch: &RetouchPatch,
    dx: f32,
    dy: f32,
) {
    // Include a 1px boundary ring outside r_px so Dirichlet values sit on clean target pixels.
    let (x0, y0, x1, y1) = patch_roi_bounds(pts_px, r_px, w, h, 2.0);
    let rw = x1.saturating_sub(x0) + 1;
    let rh = y1.saturating_sub(y0) + 1;
    if rw < 3 || rh < 3 {
        return;
    }

    let n = rw * rh;
    let mut target_lin = vec![[0.0f32; 3]; n];
    let mut source_lin = vec![[0.0f32; 3]; n];
    let mut weights = vec![0.0f32; n];
    let mut inside = vec![false; n];

    for ly in 0..rh {
        let gy = y0 + ly;
        let py = gy as f32;
        for lx in 0..rw {
            let gx = x0 + lx;
            let px = gx as f32;
            let li = ly * rw + lx;
            let gi = (gy * w + gx) * 4;

            target_lin[li] = [
                srgb_to_linear(rgba[gi] as f32 / 255.0),
                srgb_to_linear(rgba[gi + 1] as f32 / 255.0),
                srgb_to_linear(rgba[gi + 2] as f32 / 255.0),
            ];
            let sr = sample_channel_bilinear(rgba, w, h, px + dx, py + dy, 0) / 255.0;
            let sg = sample_channel_bilinear(rgba, w, h, px + dx, py + dy, 1) / 255.0;
            let sb = sample_channel_bilinear(rgba, w, h, px + dx, py + dy, 2) / 255.0;
            source_lin[li] = [srgb_to_linear(sr), srgb_to_linear(sg), srgb_to_linear(sb)];

            let dist = dist_to_polyline_px(px, py, pts_px);
            let w_val = feather_weight(dist, r_px, patch.feather, patch.opacity);
            weights[li] = w_val;
            if dist < r_px && lx > 0 && lx + 1 < rw && ly > 0 && ly + 1 < rh {
                inside[li] = true;
            }
        }
    }

    // Precompute guidance divergence div(grad S) = 4*S(c) - S(N) - S(S) - S(W) - S(E).
    let mut div_s = vec![[0.0f32; 3]; n];
    for ly in 1..(rh - 1) {
        for lx in 1..(rw - 1) {
            let li = ly * rw + lx;
            if !inside[li] {
                continue;
            }
            let c = source_lin[li];
            let l = source_lin[li - 1];
            let r = source_lin[li + 1];
            let u = source_lin[li - rw];
            let d = source_lin[li + rw];
            for ch in 0..3 {
                div_s[li][ch] = 4.0 * c[ch] - l[ch] - r[ch] - u[ch] - d[ch];
            }
        }
    }

    // Red-Black Gauss-Seidel with Successive Over-Relaxation (omega = 1.85).
    let mut f = target_lin.clone();
    const OMEGA: f32 = 1.85;
    let iters = (rw.max(rh) / 2).clamp(36, 80);

    for _ in 0..iters {
        for color_pass in 0..2 {
            for ly in 1..(rh - 1) {
                let start_lx = 1 + ((ly + color_pass) & 1);
                let mut lx = start_lx;
                while lx < rw - 1 {
                    let li = ly * rw + lx;
                    if inside[li] {
                        let fl = f[li - 1];
                        let fr = f[li + 1];
                        let fu = f[li - rw];
                        let fd = f[li + rw];
                        let dv = div_s[li];
                        for ch in 0..3 {
                            let gs = 0.25 * (fl[ch] + fr[ch] + fu[ch] + fd[ch] + dv[ch]);
                            f[li][ch] = (f[li][ch] + OMEGA * (gs - f[li][ch])).clamp(0.0, 4.0);
                        }
                    }
                    lx += 2;
                }
            }
        }
    }

    // Feather-blend solved membrane into target buffer.
    for ly in 0..rh {
        let gy = y0 + ly;
        for lx in 0..rw {
            let gx = x0 + lx;
            let li = ly * rw + lx;
            let w_val = weights[li];
            if w_val <= 0.0 {
                continue;
            }
            let gi = (gy * w + gx) * 4;
            for ch in 0..3 {
                let blended_lin = f[li][ch] * w_val + target_lin[li][ch] * (1.0 - w_val);
                rgba[gi + ch] = (linear_to_srgb(blended_lin.clamp(0.0, 1.0)) * 255.0)
                    .round()
                    .clamp(0.0, 255.0) as u8;
            }
        }
    }
}

/// Frequency separation skin smoothing in linear RGB using guided filtering.
fn apply_skin_smooth(
    rgba: &mut [u8],
    w: usize,
    h: usize,
    pts_px: &[(f32, f32)],
    r_px: f32,
    feather: f32,
    opacity: f32,
) {
    let gf_radius = (r_px * 0.25).round().clamp(2.0, 12.0) as usize;
    let (x0, y0, x1, y1) = patch_roi_bounds(pts_px, r_px, w, h, gf_radius as f32 + 2.0);
    let rw = x1.saturating_sub(x0) + 1;
    let rh = y1.saturating_sub(y0) + 1;
    if rw < 3 || rh < 3 {
        return;
    }

    let n = rw * rh;
    let mut r_ch = vec![0.0f32; n];
    let mut g_ch = vec![0.0f32; n];
    let mut b_ch = vec![0.0f32; n];

    for ly in 0..rh {
        let gy = y0 + ly;
        for lx in 0..rw {
            let gx = x0 + lx;
            let li = ly * rw + lx;
            let gi = (gy * w + gx) * 4;
            r_ch[li] = srgb_to_linear(rgba[gi] as f32 / 255.0);
            g_ch[li] = srgb_to_linear(rgba[gi + 1] as f32 / 255.0);
            b_ch[li] = srgb_to_linear(rgba[gi + 2] as f32 / 255.0);
        }
    }

    // Split into low-frequency tonal base and high-frequency pore/texture detail.
    let r_low = guided_filter_channel(&r_ch, &r_ch, rw, rh, gf_radius, 0.015);
    let g_low = guided_filter_channel(&g_ch, &g_ch, rw, rh, gf_radius, 0.015);
    let b_low = guided_filter_channel(&b_ch, &b_ch, rw, rh, gf_radius, 0.015);

    // Smooth the low-frequency layer once more to even out blotches while preserving 82% of high detail.
    let r_low2 = guided_filter_channel(&r_low, &r_low, rw, rh, gf_radius, 0.04);
    let g_low2 = guided_filter_channel(&g_low, &g_low, rw, rh, gf_radius, 0.04);
    let b_low2 = guided_filter_channel(&b_low, &b_low, rw, rh, gf_radius, 0.04);
    const DETAIL_KEEP: f32 = 0.82;

    for ly in 0..rh {
        let gy = y0 + ly;
        let py = gy as f32;
        for lx in 0..rw {
            let gx = x0 + lx;
            let px = gx as f32;
            let dist = dist_to_polyline_px(px, py, pts_px);
            let w_val = feather_weight(dist, r_px, feather, opacity);
            if w_val <= 0.0 {
                continue;
            }
            let li = ly * rw + lx;
            let gi = (gy * w + gx) * 4;

            let r_freq = (r_low2[li] + (r_ch[li] - r_low[li]) * DETAIL_KEEP).clamp(0.0, 1.0);
            let g_freq = (g_low2[li] + (g_ch[li] - g_low[li]) * DETAIL_KEEP).clamp(0.0, 1.0);
            let b_freq = (b_low2[li] + (b_ch[li] - b_low[li]) * DETAIL_KEEP).clamp(0.0, 1.0);

            let r_out = r_freq * w_val + r_ch[li] * (1.0 - w_val);
            let g_out = g_freq * w_val + g_ch[li] * (1.0 - w_val);
            let b_out = b_freq * w_val + b_ch[li] * (1.0 - w_val);

            rgba[gi] = (linear_to_srgb(r_out) * 255.0).round().clamp(0.0, 255.0) as u8;
            rgba[gi + 1] = (linear_to_srgb(g_out) * 255.0).round().clamp(0.0, 255.0) as u8;
            rgba[gi + 2] = (linear_to_srgb(b_out) * 255.0).round().clamp(0.0, 255.0) as u8;
        }
    }
}

/// Oklab-targeted Eye Brighten (luminance-gated so pupils/lashes stay black + subtle micro-contrast).
fn apply_eye_brighten(
    rgba: &mut [u8],
    w: usize,
    h: usize,
    pts_px: &[(f32, f32)],
    r_px: f32,
    feather: f32,
    opacity: f32,
) {
    let (x0, y0, x1, y1) = patch_roi_bounds(pts_px, r_px, w, h, 2.0);
    let rw = x1.saturating_sub(x0) + 1;
    let rh = y1.saturating_sub(y0) + 1;
    if rw == 0 || rh == 0 {
        return;
    }

    let n = rw * rh;
    let mut lab_buf = vec![[0.0f32; 3]; n];
    let mut l_plane = vec![0.0f32; n];
    for ly in 0..rh {
        let gy = y0 + ly;
        for lx in 0..rw {
            let gx = x0 + lx;
            let li = ly * rw + lx;
            let gi = (gy * w + gx) * 4;
            let lab = srgb_to_oklab(
                rgba[gi] as f32 / 255.0,
                rgba[gi + 1] as f32 / 255.0,
                rgba[gi + 2] as f32 / 255.0,
            );
            lab_buf[li] = lab;
            l_plane[li] = lab[0];
        }
    }
    let l_blur = if rw >= 3 && rh >= 3 {
        guided_filter_channel(&l_plane, &l_plane, rw, rh, 2, 0.01)
    } else {
        l_plane.clone()
    };

    for ly in 0..rh {
        let gy = y0 + ly;
        let py = gy as f32;
        for lx in 0..rw {
            let gx = x0 + lx;
            let px = gx as f32;
            let dist = dist_to_polyline_px(px, py, pts_px);
            let w_val = feather_weight(dist, r_px, feather, opacity);
            if w_val <= 0.0 {
                continue;
            }
            let li = ly * rw + lx;
            let lab = lab_buf[li];
            // Gate strictly on L* > 0.15 so pupils and eyelashes stay jet black.
            let luma_gate = ((lab[0] - 0.15) / 0.15).clamp(0.0, 1.0);
            if luma_gate <= 0.0 {
                continue;
            }
            let l_high = lab[0] - l_blur[li];
            let l_new =
                (lab[0] + (0.10 * (1.0 - lab[0]) + 0.20 * l_high) * luma_gate).clamp(0.0, 1.0);
            let chroma_boost = 1.0 + 0.18 * luma_gate;
            let enhanced = oklab_to_srgb([l_new, lab[1] * chroma_boost, lab[2] * chroma_boost]);

            let gi = (gy * w + gx) * 4;
            for ch in 0..3 {
                let orig = rgba[gi + ch] as f32 / 255.0;
                let out_c = enhanced[ch] * w_val + orig * (1.0 - w_val);
                rgba[gi + ch] = (out_c * 255.0).round().clamp(0.0, 255.0) as u8;
            }
        }
    }
}

/// Applies a single retouch patch or polyline stroke onto the RGBA image.
pub fn apply_patch(rgba: &mut [u8], w: usize, h: usize, patch: &RetouchPatch) {
    if w == 0 || h == 0 || patch.radius <= 0.0 || patch.opacity <= 0.0 {
        return;
    }

    let min_dim = w.min(h) as f32;
    let r_px = (patch.radius * min_dim).max(1.0);
    let pts_px = patch_points_px(patch, w, h);
    let tx = patch.target_x * (w - 1) as f32;
    let ty = patch.target_y * (h - 1) as f32;
    let sx = patch.source_x * (w - 1) as f32;
    let sy = patch.source_y * (h - 1) as f32;
    let dx = sx - tx;
    let dy = sy - ty;

    match patch.mode {
        RetouchMode::Heal | RetouchMode::Remove => {
            apply_poisson_heal(rgba, w, h, &pts_px, r_px, patch, dx, dy);
            return;
        }
        RetouchMode::SkinSmooth => {
            apply_skin_smooth(rgba, w, h, &pts_px, r_px, patch.feather, patch.opacity);
            return;
        }
        RetouchMode::EyeBrighten => {
            apply_eye_brighten(rgba, w, h, &pts_px, r_px, patch.feather, patch.opacity);
            return;
        }
        _ => {}
    }

    let (x0, y0, x1, y1) = patch_roi_bounds(&pts_px, r_px, w, h, 0.0);

    for y in y0..=y1 {
        let py = y as f32;
        for x in x0..=x1 {
            let px = x as f32;
            let dist = dist_to_polyline_px(px, py, &pts_px);
            let w_val = feather_weight(dist, r_px, patch.feather, patch.opacity);
            if w_val <= 0.0 {
                continue;
            }

            let idx = (y * w + x) * 4;
            let orig_r = rgba[idx] as f32;
            let orig_g = rgba[idx + 1] as f32;
            let orig_b = rgba[idx + 2] as f32;

            let (val_r, val_g, val_b) = match patch.mode {
                RetouchMode::Clone => {
                    let src_px = px + dx;
                    let src_py = py + dy;
                    (
                        sample_channel_bilinear(rgba, w, h, src_px, src_py, 0),
                        sample_channel_bilinear(rgba, w, h, src_px, src_py, 1),
                        sample_channel_bilinear(rgba, w, h, src_px, src_py, 2),
                    )
                }
                RetouchMode::TeethWhiten => {
                    // Oklab yellow-gated teeth whitening: target b* > 0 with low redness a*
                    // so lips and gums remain untouched.
                    let lab = srgb_to_oklab(orig_r / 255.0, orig_g / 255.0, orig_b / 255.0);
                    let yellow_gate = (lab[2] / 0.04).clamp(0.0, 1.0)
                        * (1.0 - ((lab[1] - 0.03) / 0.05).clamp(0.0, 1.0));
                    if yellow_gate <= 0.0 {
                        (orig_r, orig_g, orig_b)
                    } else {
                        let b_new = lab[2] * (1.0 - 0.65 * yellow_gate);
                        let l_new = (lab[0] + 0.09 * yellow_gate * (1.0 - lab[0])).clamp(0.0, 1.0);
                        let rgb = oklab_to_srgb([l_new, lab[1], b_new]);
                        (rgb[0] * 255.0, rgb[1] * 255.0, rgb[2] * 255.0)
                    }
                }
                _ => (orig_r, orig_g, orig_b),
            };

            rgba[idx] = (val_r * w_val + orig_r * (1.0 - w_val))
                .round()
                .clamp(0.0, 255.0) as u8;
            rgba[idx + 1] = (val_g * w_val + orig_g * (1.0 - w_val))
                .round()
                .clamp(0.0, 255.0) as u8;
            rgba[idx + 2] = (val_b * w_val + orig_b * (1.0 - w_val))
                .round()
                .clamp(0.0, 255.0) as u8;
        }
    }
}

/// Applies a slice of retouch patches onto an RGBA image buffer in order.
pub fn apply_retouch(rgba: &[u8], w: usize, h: usize, patches: &[RetouchPatch]) -> Vec<u8> {
    if patches.is_empty() || w == 0 || h == 0 {
        return rgba.to_vec();
    }

    let mut out = rgba.to_vec();
    for patch in patches {
        if patch.mode == RetouchMode::Fill {
            apply_fill_patch(&mut out, w, h, patch);
        } else if patch.mode == RetouchMode::Remove
            && ((patch.source_x - patch.target_x).abs() < 1e-4
                && (patch.source_y - patch.target_y).abs() < 1e-4)
        {
            let (sx, sy) = pick_source(
                &out,
                w,
                h,
                patch.target_x,
                patch.target_y,
                patch.radius,
                &[],
            );
            let mut resolved = patch.clone();
            resolved.source_x = sx;
            resolved.source_y = sy;
            apply_patch(&mut out, w, h, &resolved);
        } else {
            apply_patch(&mut out, w, h, patch);
        }
    }
    out
}

fn apply_fill_patch(rgba: &mut [u8], w: usize, h: usize, patch: &RetouchPatch) {
    if w == 0 || h == 0 || patch.radius <= 0.0 || patch.opacity <= 0.0 {
        return;
    }
    let min_dim = w.min(h) as f32;
    let r_px = (patch.radius * min_dim).max(1.0);
    let pts_px = patch_points_px(patch, w, h);
    let (x0, y0, x1, y1) = patch_roi_bounds(&pts_px, r_px, w, h, 0.0);

    let mut mask = vec![0u8; w * h];
    for y in y0..=y1 {
        for x in x0..=x1 {
            let d = dist_to_polyline_px(x as f32, y as f32, &pts_px);
            if d <= r_px {
                mask[y * w + x] = 255;
            }
        }
    }
    let completed = crate::ml::try_neural_inpaint(rgba, &mask, w, h)
        .unwrap_or_else(|_| crate::inpaint::complete(rgba, &mask, w, h));
    for y in y0..=y1 {
        for x in x0..=x1 {
            let d = dist_to_polyline_px(x as f32, y as f32, &pts_px);
            let w_val = feather_weight(d, r_px, patch.feather, patch.opacity);
            if w_val <= 0.0 {
                continue;
            }
            let idx = (y * w + x) * 4;
            for c in 0..3 {
                let orig = rgba[idx + c] as f32;
                let fill = completed[idx + c] as f32;
                rgba[idx + c] = (fill * w_val + orig * (1.0 - w_val))
                    .round()
                    .clamp(0.0, 255.0) as u8;
            }
        }
    }
}

/// Scores candidate source locations on 24 spokes × 3 rings around `(target_x, target_y)`
/// by annulus RGB mean/variance similarity, returning `(nx, ny, score)` sorted best-first.
pub fn ranked_sources(
    rgba: &[u8],
    w: usize,
    h: usize,
    target_x: f32,
    target_y: f32,
    radius: f32,
) -> Vec<(f32, f32, f32)> {
    if w < 2 || h < 2 || rgba.len() != w * h * 4 {
        return Vec::new();
    }
    let min_dim = w.min(h) as f32;
    let r_px = (radius * min_dim).max(2.0);
    let tx = target_x * (w - 1) as f32;
    let ty = target_y * (h - 1) as f32;

    let ring_stats = |cx: f32, cy: f32, ring_r: f32| -> [f32; 4] {
        let mut sum = [0.0f32; 3];
        let mut luma_sq = 0.0f32;
        let spokes = 16usize;
        for i in 0..spokes {
            let a = (i as f32 / spokes as f32) * std::f32::consts::TAU;
            let sx = cx + a.cos() * ring_r;
            let sy = cy + a.sin() * ring_r;
            let r = sample_channel_bilinear(rgba, w, h, sx, sy, 0);
            let g = sample_channel_bilinear(rgba, w, h, sx, sy, 1);
            let b = sample_channel_bilinear(rgba, w, h, sx, sy, 2);
            sum[0] += r;
            sum[1] += g;
            sum[2] += b;
            let l = 0.299 * r + 0.587 * g + 0.114 * b;
            luma_sq += l * l;
        }
        let inv = 1.0 / spokes as f32;
        let mean_l = (0.299 * sum[0] + 0.587 * sum[1] + 0.114 * sum[2]) * inv;
        let var = (luma_sq * inv - mean_l * mean_l).max(0.0);
        [sum[0] * inv, sum[1] * inv, sum[2] * inv, var.sqrt()]
    };

    let target_stats = ring_stats(tx, ty, r_px * 1.15);
    let mut candidates = Vec::new();
    for ring_mult in [1.8f32, 3.0, 4.5] {
        let dist = r_px * ring_mult;
        for spoke in 0..24 {
            let a = (spoke as f32 / 24.0) * std::f32::consts::TAU;
            let cx = tx + a.cos() * dist;
            let cy = ty + a.sin() * dist;
            if cx < r_px || cx > (w - 1) as f32 - r_px || cy < r_px || cy > (h - 1) as f32 - r_px {
                continue;
            }
            let st = ring_stats(cx, cy, r_px * 0.85);
            let score = (st[0] - target_stats[0]).abs()
                + (st[1] - target_stats[1]).abs()
                + (st[2] - target_stats[2]).abs()
                + (st[3] - target_stats[3]).abs() * 0.5;
            candidates.push((cx / (w - 1) as f32, cy / (h - 1) as f32, score));
        }
    }
    candidates.sort_by(|a, b| a.2.total_cmp(&b.2));
    candidates
}

/// Picks the best auto-source candidate not within `radius` of any `avoid` point.
pub fn pick_source(
    rgba: &[u8],
    w: usize,
    h: usize,
    target_x: f32,
    target_y: f32,
    radius: f32,
    avoid: &[(f32, f32)],
) -> (f32, f32) {
    let ranked = ranked_sources(rgba, w, h, target_x, target_y, radius);
    let r_sq = radius * radius;
    for (cx, cy, _) in &ranked {
        let too_close = avoid
            .iter()
            .any(|&(ax, ay)| (cx - ax).powi(2) + (cy - ay).powi(2) < r_sq);
        if !too_close {
            return (*cx, *cy);
        }
    }
    ranked
        .first()
        .map(|&(cx, cy, _)| (cx, cy))
        .unwrap_or(((target_x + radius * 2.0).clamp(0.0, 1.0), target_y))
}

/// Grows a band `[y0, y1]` to include source read rows required by `patch` for tiled export.
pub fn window_for_reads(
    w: usize,
    h: usize,
    patch: &RetouchPatch,
    y0: usize,
    y1: usize,
) -> (usize, usize) {
    if w == 0 || h == 0 || patch.radius <= 0.0 {
        return (y0, y1);
    }
    let min_dim = w.min(h) as f32;
    let r_px = (patch.radius * min_dim).ceil() as usize + 2;
    let pts = patch_points_px(patch, w, h);
    let min_ty = pts.iter().map(|p| p.1).fold(f32::MAX, f32::min).round() as usize;
    let max_ty = pts.iter().map(|p| p.1).fold(f32::MIN, f32::max).round() as usize;
    let t0 = min_ty.saturating_sub(r_px);
    let t1 = (max_ty + r_px).min(h - 1);
    if t1 < y0 || t0 > y1 {
        return (y0, y1);
    }
    let dy_px = ((patch.source_y - patch.target_y) * (h - 1) as f32).round() as isize;
    let s0 = (t0 as isize + dy_px).max(0) as usize;
    let s1 = ((t1 as isize + dy_px).max(0) as usize).min(h - 1);
    (y0.min(s0), y1.max(s1))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_patches_is_noop() {
        let src = vec![128u8; 16 * 16 * 4];
        let out = apply_retouch(&src, 16, 16, &[]);
        assert_eq!(out, src);
    }

    #[test]
    fn clone_mode_copies_source_to_target() {
        let (w, h) = (32, 32);
        let mut src = vec![50u8; w * h * 4];
        for y in 6..=10 {
            for x in 6..=10 {
                let idx = (y * w + x) * 4;
                src[idx] = 0;
                src[idx + 1] = 255;
                src[idx + 2] = 0;
                src[idx + 3] = 255;
            }
        }

        let patch = RetouchPatch {
            target_x: 24.0 / (w - 1) as f32,
            target_y: 24.0 / (h - 1) as f32,
            source_x: 8.0 / (w - 1) as f32,
            source_y: 8.0 / (h - 1) as f32,
            radius: 4.0 / 32.0,
            feather: 0.0,
            opacity: 1.0,
            mode: RetouchMode::Clone,
            points: Vec::new(),
        };

        let out = apply_retouch(&src, w, h, &[patch]);
        let target_idx = (24 * w + 24) * 4;
        assert_eq!(out[target_idx], 0);
        assert_eq!(out[target_idx + 1], 255);
        assert_eq!(out[target_idx + 2], 0);
    }

    #[test]
    fn radius_scales_from_the_shorter_side_on_a_landscape_frame() {
        let (w, h) = (64, 32);
        let mut src = vec![40u8; w * h * 4];
        for y in 12..=20 {
            for x in 6..=20 {
                let idx = (y * w + x) * 4;
                src[idx] = 255;
                src[idx + 1] = 255;
                src[idx + 2] = 255;
            }
        }

        let patch = RetouchPatch {
            target_x: 44.0 / (w - 1) as f32,
            target_y: 16.0 / (h - 1) as f32,
            source_x: 10.0 / (w - 1) as f32,
            source_y: 16.0 / (h - 1) as f32,
            radius: 4.0 / 32.0,
            feather: 0.0,
            opacity: 1.0,
            mode: RetouchMode::Clone,
            points: Vec::new(),
        };

        let out = apply_retouch(&src, w, h, &[patch]);
        let inside = (16 * w + 47) * 4;
        assert_eq!(out[inside], 255, "inside-disc pixel must be cloned");
        let outside = (16 * w + 50) * 4;
        assert_eq!(out[outside], 40, "outside-disc pixel must stay untouched");
    }

    #[test]
    fn clone_offsets_the_source_by_each_axis_independently() {
        let (w, h) = (48, 48);
        let mut src = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let idx = (y * w + x) * 4;
                src[idx] = (x * 5) as u8;
                src[idx + 1] = (y * 5) as u8;
                src[idx + 2] = 128;
            }
        }

        let patch = RetouchPatch {
            target_x: 30.0 / (w - 1) as f32,
            target_y: 34.0 / (h - 1) as f32,
            source_x: 12.0 / (w - 1) as f32,
            source_y: 18.0 / (h - 1) as f32,
            radius: 4.0 / 48.0,
            feather: 0.0,
            opacity: 1.0,
            mode: RetouchMode::Clone,
            points: Vec::new(),
        };

        let out = apply_retouch(&src, w, h, &[patch]);
        let idx = (34 * w + 30) * 4;
        assert_eq!(out[idx], 12 * 5);
        assert_eq!(out[idx + 1], 18 * 5);
        assert_eq!(out[idx + 2], 128);
    }

    #[test]
    fn heal_mode_blends_texture_with_target_boundary_illumination() {
        let (w, h) = (32, 32);
        let mut src = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let idx = (y * w + x) * 4;
                if x >= 16 {
                    if (x as i32 - 24).abs() <= 1 && (y as i32 - 24).abs() <= 1 {
                        src[idx] = 0;
                        src[idx + 1] = 0;
                        src[idx + 2] = 0;
                    } else {
                        src[idx] = 200;
                        src[idx + 1] = 50;
                        src[idx + 2] = 50;
                    }
                } else {
                    src[idx] = 50;
                    src[idx + 1] = 50;
                    src[idx + 2] = 200;
                }
                src[idx + 3] = 255;
            }
        }

        let patch = RetouchPatch {
            target_x: 24.0 / (w - 1) as f32,
            target_y: 24.0 / (h - 1) as f32,
            source_x: 8.0 / (w - 1) as f32,
            source_y: 8.0 / (h - 1) as f32,
            radius: 4.0 / 32.0,
            feather: 0.2,
            opacity: 1.0,
            mode: RetouchMode::Heal,
            points: Vec::new(),
        };

        let out = apply_retouch(&src, w, h, &[patch]);
        let target_idx = (24 * w + 24) * 4;
        assert!(
            out[target_idx] > 150,
            "Red channel should be high from boundary matching: got {}",
            out[target_idx]
        );
        assert!(
            out[target_idx + 2] < 120,
            "Blue channel should be toned down: got {}",
            out[target_idx + 2]
        );
    }

    #[test]
    fn polyline_stroke_covers_capsule_between_vertices() {
        let (w, h) = (40, 40);
        let mut src = vec![40u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let idx = (y * w + x) * 4;
                src[idx + 3] = 255;
                if y < 12 {
                    src[idx] = 0;
                    src[idx + 1] = 220;
                    src[idx + 2] = 0;
                }
            }
        }
        let patch = RetouchPatch {
            target_x: 0.25,
            target_y: 0.75,
            source_x: 0.25,
            source_y: 0.15,
            radius: 0.08,
            feather: 0.0,
            opacity: 1.0,
            mode: RetouchMode::Clone,
            points: vec![(0.25, 0.75), (0.75, 0.75)],
        };
        let out = apply_retouch(&src, w, h, &[patch]);
        // Midpoint along capsule at (0.50, 0.75) -> (20, 29) must be cloned green.
        let mid_idx = (29 * w + 20) * 4;
        assert!(out[mid_idx + 1] > 180, "capsule midpoint must be cloned");
    }

    #[test]
    fn skin_smooth_frequency_separation_preserves_pore_detail() {
        let (w, h) = (32, 32);
        let mut src = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let idx = (y * w + x) * 4;
                // Low-freq blotch + high-freq alternating micro-texture.
                let base = if x < 16 { 135i32 } else { 175i32 };
                let pore = if (x + y) % 2 == 0 { 12 } else { -12 };
                let v = (base + pore).clamp(0, 255) as u8;
                src[idx] = v;
                src[idx + 1] = (v as i32 - 20).max(0) as u8;
                src[idx + 2] = (v as i32 - 35).max(0) as u8;
                src[idx + 3] = 255;
            }
        }
        let patch = RetouchPatch {
            target_x: 0.5,
            target_y: 0.5,
            source_x: 0.5,
            source_y: 0.5,
            radius: 0.35,
            feather: 0.1,
            opacity: 1.0,
            mode: RetouchMode::SkinSmooth,
            points: Vec::new(),
        };
        let out = apply_retouch(&src, w, h, &[patch]);
        // High-frequency contrast between adjacent pixels must remain visible (> 10).
        let p_even = out[(16 * w + 16) * 4] as i32;
        let p_odd = out[(16 * w + 17) * 4] as i32;
        assert!(
            (p_even - p_odd).abs() >= 10,
            "frequency separation should preserve micro-texture: even={p_even}, odd={p_odd}"
        );
    }

    #[test]
    fn oklab_teeth_whiten_targets_yellow_and_leaves_lips_untouched() {
        let (w, h) = (16, 16);
        let mut src = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let idx = (y * w + x) * 4;
                if x < 8 {
                    // Yellowish teeth
                    src[idx] = 225;
                    src[idx + 1] = 215;
                    src[idx + 2] = 160;
                } else {
                    // Red lips
                    src[idx] = 200;
                    src[idx + 1] = 60;
                    src[idx + 2] = 70;
                }
                src[idx + 3] = 255;
            }
        }
        let patch = RetouchPatch {
            target_x: 0.5,
            target_y: 0.5,
            source_x: 0.5,
            source_y: 0.5,
            radius: 0.45,
            feather: 0.0,
            opacity: 1.0,
            mode: RetouchMode::TeethWhiten,
            points: Vec::new(),
        };
        let out = apply_retouch(&src, w, h, &[patch]);
        // Yellow tooth pixel should have higher blue channel (less yellow) and higher luma.
        let tooth_b = out[(8 * w + 4) * 4 + 2];
        assert!(
            tooth_b > 175,
            "teeth blue channel should rise: got {tooth_b}"
        );
        // Red lip pixel should remain essentially unchanged.
        let lip_r = out[(8 * w + 12) * 4];
        let lip_g = out[(8 * w + 12) * 4 + 1];
        assert!((lip_r as i32 - 200).abs() <= 4 && (lip_g as i32 - 60).abs() <= 4);
    }

    #[test]
    fn oklab_eye_brighten_preserves_black_pupil() {
        let (w, h) = (16, 16);
        let mut src = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let idx = (y * w + x) * 4;
                if x < 8 {
                    // Jet-black pupil
                    src[idx] = 8;
                    src[idx + 1] = 8;
                    src[idx + 2] = 8;
                } else {
                    // Iris / sclera
                    src[idx] = 90;
                    src[idx + 1] = 130;
                    src[idx + 2] = 170;
                }
                src[idx + 3] = 255;
            }
        }
        let patch = RetouchPatch {
            target_x: 0.5,
            target_y: 0.5,
            source_x: 0.5,
            source_y: 0.5,
            radius: 0.45,
            feather: 0.0,
            opacity: 1.0,
            mode: RetouchMode::EyeBrighten,
            points: Vec::new(),
        };
        let out = apply_retouch(&src, w, h, &[patch]);
        assert!(out[(8 * w + 4) * 4] <= 10, "pupil must remain jet black");
        assert!(out[(8 * w + 12) * 4 + 2] > 175, "iris should brighten");
    }

    #[test]
    fn window_for_reads_grows_when_target_overlaps_and_skips_when_outside() {
        let patch = RetouchPatch {
            target_x: 0.5,
            target_y: 0.75,
            source_x: 0.5,
            source_y: 0.25,
            radius: 0.1,
            feather: 0.2,
            opacity: 1.0,
            mode: RetouchMode::Heal,
            points: Vec::new(),
        };
        assert_eq!(window_for_reads(100, 100, &patch, 0, 20), (0, 20));
        let (lo, hi) = window_for_reads(100, 100, &patch, 65, 85);
        assert!(lo < 25, "expected expanded start < 25, got {lo}");
        assert_eq!(hi, 85);
    }
}

#[cfg(test)]
#[path = "retouch/retouch_mode_test.rs"]
mod retouch_mode_test;
