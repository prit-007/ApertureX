//! Optics and lens corrections:
//! - Lateral Chromatic Aberration correction (radial R/B realignment)
//! - Longitudinal (Axial) Defringe (purple and green fringe desaturation on contrast edges)
//! - Lens profile distortion and vignetting

use rayon::prelude::*;

use crate::color::rgb_to_hsl;

pub mod lensdb;

use std::sync::{LazyLock, Mutex};

static ACTIVE_LENS_PROFILE: LazyLock<Mutex<Option<(lensdb::Profile, f64, f64)>>> =
    LazyLock::new(|| Mutex::new(None));

/// Stores (or clears) the matched `LensDb` profile used by [`apply_lens_profile`].
pub fn set_active_lens_profile(profile: Option<(lensdb::Profile, f64, f64)>) {
    if let Ok(mut guard) = ACTIVE_LENS_PROFILE.lock() {
        *guard = profile;
    }
}

/// Parameters for lens optics and chromatic aberration corrections.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct OpticsParams {
    /// Automatic lateral chromatic aberration removal.
    pub remove_chromatic_aberration: bool,
    /// Purple fringe reduction amount (`0..1`).
    pub defringe_purple_amount: f32,
    /// Minimum purple hue (`0..1`, default ~0.70).
    pub defringe_purple_hue_min: f32,
    /// Maximum purple hue (`0..1`, default ~0.95).
    pub defringe_purple_hue_max: f32,
    /// Green fringe reduction amount (`0..1`).
    pub defringe_green_amount: f32,
    /// Minimum green hue (`0..1`, default ~0.17).
    pub defringe_green_hue_min: f32,
    /// Maximum green hue (`0..1`, default ~0.50).
    pub defringe_green_hue_max: f32,
    /// Enable lens profile corrections (distortion & vignette).
    pub profile_corrections: bool,
    /// Distortion correction scale (`0..2`, default 1.0 = 100%).
    pub profile_distortion: f32,
    /// Vignetting correction scale (`0..2`, default 1.0 = 100%).
    pub profile_vignetting: f32,
}

impl Default for OpticsParams {
    fn default() -> Self {
        Self {
            remove_chromatic_aberration: false,
            defringe_purple_amount: 0.0,
            defringe_purple_hue_min: 0.70,
            defringe_purple_hue_max: 0.95,
            defringe_green_amount: 0.0,
            defringe_green_hue_min: 0.17,
            defringe_green_hue_max: 0.50,
            profile_corrections: false,
            profile_distortion: 1.0,
            profile_vignetting: 1.0,
        }
    }
}

impl OpticsParams {
    /// True when optics would be a no-op.
    pub fn is_neutral(&self) -> bool {
        !self.remove_chromatic_aberration
            && self.defringe_purple_amount == 0.0
            && self.defringe_green_amount == 0.0
            && (!self.profile_corrections
                || (self.profile_distortion == 0.0 && self.profile_vignetting == 0.0))
    }
}

/// Bilinear sampling of a single color channel from RGBA buffer with border clamp.
#[inline(always)]
fn sample_channel_bilinear(rgba: &[u8], w: usize, h: usize, x: f32, y: f32, channel: usize) -> f32 {
    let x = x.clamp(0.0, (w - 1) as f32);
    let y = y.clamp(0.0, (h - 1) as f32);

    let x0 = x.floor() as usize;
    let y0 = y.floor() as usize;
    let x1 = (x0 + 1).min(w - 1);
    let y1 = (y0 + 1).min(h - 1);

    let fx = x - x0 as f32;
    let fy = y - y0 as f32;

    let v00 = rgba[(y0 * w + x0) * 4 + channel] as f32;
    let v10 = rgba[(y0 * w + x1) * 4 + channel] as f32;
    let v01 = rgba[(y1 * w + x0) * 4 + channel] as f32;
    let v11 = rgba[(y1 * w + x1) * 4 + channel] as f32;

    let top = v00 * (1.0 - fx) + v10 * fx;
    let bottom = v01 * (1.0 - fx) + v11 * fx;
    top * (1.0 - fy) + bottom * fy
}

/// Applies lateral chromatic aberration correction by subpixel radial scaling
/// of red and blue channels towards green optical center.
pub fn apply_lateral_ca(rgba: &[u8], w: usize, h: usize) -> Vec<u8> {
    if w <= 1 || h <= 1 {
        return rgba.to_vec();
    }
    let mut out = rgba.to_vec();
    let cx = (w - 1) as f32 * 0.5;
    let cy = (h - 1) as f32 * 0.5;
    let max_radius_sq = (cx * cx + cy * cy).max(1.0);

    // Standard optical lateral CA scale factor (sub-percent radial dispersion)
    const K_RED: f32 = -0.0018;
    const K_BLUE: f32 = 0.0018;

    out.par_chunks_exact_mut(w * 4)
        .enumerate()
        .for_each(|(y, row)| {
            let dy = y as f32 - cy;
            for x in 0..w {
                let dx = x as f32 - cx;
                let r2 = (dx * dx + dy * dy) / max_radius_sq;

                let scale_r = 1.0 + K_RED * r2;
                let scale_b = 1.0 + K_BLUE * r2;

                let rx = cx + dx * scale_r;
                let ry = cy + dy * scale_r;

                let bx = cx + dx * scale_b;
                let by = cy + dy * scale_b;

                let idx = x * 4;
                row[idx] = sample_channel_bilinear(rgba, w, h, rx, ry, 0)
                    .round()
                    .clamp(0.0, 255.0) as u8;
                // Green channel is reference, remains unchanged
                row[idx + 2] = sample_channel_bilinear(rgba, w, h, bx, by, 2)
                    .round()
                    .clamp(0.0, 255.0) as u8;
            }
        });
    out
}

/// Longitudinal (axial) defringe: detects high-contrast edges and desaturates
/// purple and green color fringes.
#[allow(clippy::too_many_arguments)]
pub fn apply_defringe(
    rgba: &[u8],
    w: usize,
    h: usize,
    purple_amount: f32,
    purple_min: f32,
    purple_max: f32,
    green_amount: f32,
    green_min: f32,
    green_max: f32,
) -> Vec<u8> {
    let n = w * h;
    if n == 0 || (purple_amount <= 0.0 && green_amount <= 0.0) {
        return rgba.to_vec();
    }

    // 1. Calculate luminance plane for contrast gradient in parallel
    let mut luma = vec![0.0f32; n];
    luma.par_chunks_mut(w)
        .enumerate()
        .for_each(|(y, luma_row)| {
            let rgba_row = &rgba[y * w * 4..(y + 1) * w * 4];
            for x in 0..w {
                let r = rgba_row[x * 4] as f32;
                let g = rgba_row[x * 4 + 1] as f32;
                let b = rgba_row[x * 4 + 2] as f32;
                luma_row[x] = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            }
        });

    let mut out = rgba.to_vec();

    out.par_chunks_exact_mut(w * 4)
        .enumerate()
        .for_each(|(y, row)| {
            let y_prev = y.saturating_sub(1);
            let y_next = (y + 1).min(h - 1);
            for x in 0..w {
                let x_prev = x.saturating_sub(1);
                let x_next = (x + 1).min(w - 1);

                let dx = luma[y * w + x_next] - luma[y * w + x_prev];
                let dy = luma[y_next * w + x] - luma[y_prev * w + x];
                let grad = (dx * dx + dy * dy).sqrt();

                // Ignore flat regions; fringes only occur at high-contrast transitions
                if grad < 8.0 {
                    continue;
                }
                let edge_weight = ((grad - 8.0) / 40.0).clamp(0.0, 1.0);

                let idx = x * 4;
                let r = row[idx] as f32 / 255.0;
                let g = row[idx + 1] as f32 / 255.0;
                let b = row[idx + 2] as f32 / 255.0;

                let [h_val, s_val, _l_val] = rgb_to_hsl([r, g, b]);
                if s_val < 0.05 {
                    continue;
                }

                let mut new_s = s_val;

                // Purple fringe test
                if purple_amount > 0.0 && h_val >= purple_min && h_val <= purple_max {
                    let damp = 1.0 - (purple_amount * edge_weight).clamp(0.0, 1.0);
                    new_s *= damp;
                }

                // Green fringe test
                if green_amount > 0.0 && h_val >= green_min && h_val <= green_max {
                    let damp = 1.0 - (green_amount * edge_weight).clamp(0.0, 1.0);
                    new_s *= damp;
                }

                if (new_s - s_val).abs() > 1e-4 {
                    // Desaturate fringe in Oklab so perceptual lightness L* and hue stay locked.
                    let keep = (new_s / s_val.max(1e-4)).clamp(0.0, 1.0);
                    let lab = crate::color::srgb_to_oklab(r, g, b);
                    let out_rgb =
                        crate::color::oklab_to_srgb([lab[0], lab[1] * keep, lab[2] * keep]);
                    row[idx] = (out_rgb[0] * 255.0).round().clamp(0.0, 255.0) as u8;
                    row[idx + 1] = (out_rgb[1] * 255.0).round().clamp(0.0, 255.0) as u8;
                    row[idx + 2] = (out_rgb[2] * 255.0).round().clamp(0.0, 255.0) as u8;
                }
            }
        });

    out
}

/// Applies lens profile geometric distortion and vignetting correction.
///
/// - `distortion_scale`: scaling factor for lens distortion correction (barrel/pincushion).
/// - `vignetting_scale`: scaling factor for lens profile vignetting compensation.
pub fn apply_lens_profile(
    rgba: &[u8],
    w: usize,
    h: usize,
    distortion_scale: f32,
    vignetting_scale: f32,
) -> Vec<u8> {
    if w <= 1 || h <= 1 || (distortion_scale == 0.0 && vignetting_scale == 0.0) {
        return rgba.to_vec();
    }

    let mut out = vec![0u8; w * h * 4];
    let cx = (w - 1) as f32 * 0.5;
    let cy = (h - 1) as f32 * 0.5;
    let half_diag = (cx * cx + cy * cy).sqrt().max(f32::EPSILON);

    // Standard profile polynomial coefficients scaled by user parameters.
    // k_dist represents typical wide/zoom lens barrel distortion (k0 < 0, k1 > 0).
    let k_dist = [-0.04 * distortion_scale, 0.01 * distortion_scale, 0.0];
    let k_vig = [0.3 * vignetting_scale, 0.1 * vignetting_scale, 0.0];
    let active_profile = ACTIVE_LENS_PROFILE
        .lock()
        .ok()
        .and_then(|guard| guard.clone());

    out.par_chunks_exact_mut(w * 4)
        .enumerate()
        .for_each(|(y, row)| {
            let dy = (y as f32 - cy) / half_diag;
            for x in 0..w {
                let dx = (x as f32 - cx) / half_diag;
                let r = (dx * dx + dy * dy).sqrt();

                let (src_x, src_y) = if distortion_scale != 0.0 && r > 1e-6 {
                    let src_r = if let Some((ref profile, focal, _)) = active_profile {
                        let corrected = profile.distortion.correct(r as f64, focal) as f32;
                        r + (corrected - r) * distortion_scale
                    } else {
                        crate::raw::lens::undistort_radius(r, &k_dist)
                    };
                    let scale = src_r / r;
                    (cx + dx * scale * half_diag, cy + dy * scale * half_diag)
                } else {
                    (x as f32, y as f32)
                };

                let gain = if vignetting_scale != 0.0 {
                    if let Some((ref profile, focal, aperture)) = active_profile {
                        let vig_gain = profile.vignetting.gain_at(r as f64, focal, aperture) as f32;
                        1.0 + (vig_gain - 1.0) * vignetting_scale
                    } else {
                        crate::raw::lens::vignette_gain(r, &k_vig)
                    }
                } else {
                    1.0
                };

                let r_val = (sample_channel_bilinear(rgba, w, h, src_x, src_y, 0) * gain)
                    .round()
                    .clamp(0.0, 255.0) as u8;
                let g_val = (sample_channel_bilinear(rgba, w, h, src_x, src_y, 1) * gain)
                    .round()
                    .clamp(0.0, 255.0) as u8;
                let b_val = (sample_channel_bilinear(rgba, w, h, src_x, src_y, 2) * gain)
                    .round()
                    .clamp(0.0, 255.0) as u8;
                let a_val = sample_channel_bilinear(rgba, w, h, src_x, src_y, 3)
                    .round()
                    .clamp(0.0, 255.0) as u8;

                let idx = x * 4;
                row[idx] = r_val;
                row[idx + 1] = g_val;
                row[idx + 2] = b_val;
                row[idx + 3] = a_val;
            }
        });

    out
}

/// Runs the full optics pass: lateral CA removal → lens profile corrections → longitudinal defringe.
pub fn apply_optics(rgba: &[u8], w: usize, h: usize, p: OpticsParams) -> Vec<u8> {
    if p.is_neutral() || w == 0 || h == 0 {
        return rgba.to_vec();
    }

    let ca_buf = if p.remove_chromatic_aberration {
        apply_lateral_ca(rgba, w, h)
    } else {
        rgba.to_vec()
    };

    let profile_buf =
        if p.profile_corrections && (p.profile_distortion != 0.0 || p.profile_vignetting != 0.0) {
            apply_lens_profile(&ca_buf, w, h, p.profile_distortion, p.profile_vignetting)
        } else {
            ca_buf
        };

    if p.defringe_purple_amount > 0.0 || p.defringe_green_amount > 0.0 {
        apply_defringe(
            &profile_buf,
            w,
            h,
            p.defringe_purple_amount,
            p.defringe_purple_hue_min,
            p.defringe_purple_hue_max,
            p.defringe_green_amount,
            p.defringe_green_hue_min,
            p.defringe_green_hue_max,
        )
    } else {
        profile_buf
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn neutral_optics_params_is_a_noop() {
        let src = vec![128u8; 16 * 16 * 4];
        let out = apply_optics(&src, 16, 16, OpticsParams::default());
        assert_eq!(out, src);
    }

    #[test]
    fn defringe_purple_preserves_neutral_contrast_edge() {
        // High-contrast black and white edge: no chromatic fringe
        let mut src = vec![0u8; 8 * 8 * 4];
        for y in 0..8 {
            for x in 4..8 {
                let idx = (y * 8 + x) * 4;
                src[idx] = 255;
                src[idx + 1] = 255;
                src[idx + 2] = 255;
                src[idx + 3] = 255;
            }
        }
        let out = apply_defringe(&src, 8, 8, 1.0, 0.70, 0.95, 0.0, 0.17, 0.50);
        // Greyscale edges have saturation 0, so defringe should leave them completely intact
        assert_eq!(out, src);
    }

    #[test]
    fn defringe_purple_desaturates_purple_fringe_on_contrast_edge() {
        // Create an 8x8 image: left side dark (0,0,0), right side bright white (255,255,255),
        // with purple fringe pixels along the transition column (x=3)
        let mut src = vec![0u8; 8 * 8 * 4];
        for y in 0..8 {
            for x in 0..8 {
                let idx = (y * 8 + x) * 4;
                src[idx + 3] = 255;
                if x >= 4 {
                    src[idx] = 255;
                    src[idx + 1] = 255;
                    src[idx + 2] = 255;
                } else if x == 3 {
                    // Saturated purple fringe: high red and blue, low green
                    src[idx] = 200;
                    src[idx + 1] = 30;
                    src[idx + 2] = 220;
                }
            }
        }

        let out = apply_defringe(
            &src, 8, 8, 1.0, // full purple defringe
            0.70, 0.95, 0.0, 0.17, 0.50,
        );

        let fringe_before = &src[(4 * 8 + 3) * 4..(4 * 8 + 3) * 4 + 3];
        let fringe_after = &out[(4 * 8 + 3) * 4..(4 * 8 + 3) * 4 + 3];

        let [_, s_before, _] = rgb_to_hsl([
            fringe_before[0] as f32 / 255.0,
            fringe_before[1] as f32 / 255.0,
            fringe_before[2] as f32 / 255.0,
        ]);
        let [_, s_after, _] = rgb_to_hsl([
            fringe_after[0] as f32 / 255.0,
            fringe_after[1] as f32 / 255.0,
            fringe_after[2] as f32 / 255.0,
        ]);

        assert!(
            s_after < s_before * 0.5,
            "defringe should substantially reduce saturation: before={s_before}, after={s_after}"
        );
    }

    #[test]
    fn defringe_green_desaturates_green_fringe_on_contrast_edge() {
        // Create an 8x8 image with green fringe pixels along x=3
        let mut src = vec![0u8; 8 * 8 * 4];
        for y in 0..8 {
            for x in 0..8 {
                let idx = (y * 8 + x) * 4;
                src[idx + 3] = 255;
                if x >= 4 {
                    src[idx] = 255;
                    src[idx + 1] = 255;
                    src[idx + 2] = 255;
                } else if x == 3 {
                    // Saturated green fringe: low red and blue, high green
                    src[idx] = 30;
                    src[idx + 1] = 220;
                    src[idx + 2] = 50;
                }
            }
        }

        let out = apply_defringe(
            &src, 8, 8, 0.0, 0.70, 0.95, 1.0, // full green defringe
            0.17, 0.50,
        );

        let fringe_before = &src[(4 * 8 + 3) * 4..(4 * 8 + 3) * 4 + 3];
        let fringe_after = &out[(4 * 8 + 3) * 4..(4 * 8 + 3) * 4 + 3];

        let [_, s_before, _] = rgb_to_hsl([
            fringe_before[0] as f32 / 255.0,
            fringe_before[1] as f32 / 255.0,
            fringe_before[2] as f32 / 255.0,
        ]);
        let [_, s_after, _] = rgb_to_hsl([
            fringe_after[0] as f32 / 255.0,
            fringe_after[1] as f32 / 255.0,
            fringe_after[2] as f32 / 255.0,
        ]);

        assert!(
            s_after < s_before * 0.5,
            "defringe should reduce green saturation: before={s_before}, after={s_after}"
        );
    }

    #[test]
    fn lateral_ca_correction_leaves_center_pixel_unchanged() {
        let (w, h) = (33, 33);
        let mut src = vec![120u8; w * h * 4];
        let (cx, cy) = (16, 16);
        src[(cy * w + cx) * 4] = 250;
        src[(cy * w + cx) * 4 + 1] = 100;
        src[(cy * w + cx) * 4 + 2] = 50;

        let out = apply_lateral_ca(&src, w, h);
        let center_idx = (cy * w + cx) * 4;
        assert_eq!(out[center_idx], src[center_idx]);
        assert_eq!(out[center_idx + 1], src[center_idx + 1]);
        assert_eq!(out[center_idx + 2], src[center_idx + 2]);
    }

    #[test]
    fn lens_profile_neutral_is_noop() {
        let src = vec![128u8; 16 * 16 * 4];
        let out = apply_lens_profile(&src, 16, 16, 0.0, 0.0);
        assert_eq!(out, src);
    }

    #[test]
    fn lens_profile_vignette_brightens_corners_not_center() {
        let (w, h) = (33, 33);
        let src = vec![100u8; w * h * 4];
        let out = apply_lens_profile(&src, w, h, 0.0, 1.0);

        let (cx, cy) = (16, 16);
        let center_idx = (cy * w + cx) * 4;
        let corner_idx = 0; // (0, 0)

        // Center gain is 1.0, pixel should remain 100
        assert_eq!(out[center_idx], 100);
        assert_eq!(out[center_idx + 1], 100);
        assert_eq!(out[center_idx + 2], 100);

        // Corner gain > 1.0, pixel should be brightened
        assert!(
            out[corner_idx] > 100,
            "Corner should be brightened: got {}",
            out[corner_idx]
        );
    }

    #[test]
    fn lens_profile_distortion_leaves_center_unchanged() {
        let (w, h) = (33, 33);
        let mut src = vec![120u8; w * h * 4];
        let (cx, cy) = (16, 16);
        src[(cy * w + cx) * 4] = 200;
        src[(cy * w + cx) * 4 + 1] = 150;
        src[(cy * w + cx) * 4 + 2] = 80;

        let out = apply_lens_profile(&src, w, h, 1.0, 0.0);
        let center_idx = (cy * w + cx) * 4;
        assert_eq!(out[center_idx], 200);
        assert_eq!(out[center_idx + 1], 150);
        assert_eq!(out[center_idx + 2], 80);
    }

    /// The gate decides whether the scale fields matter at all — the wiring
    /// the preview/export specs feed in.
    #[test]
    fn profile_gate_truth_table() {
        assert!(
            OpticsParams::default().is_neutral(),
            "gate off with the authored neutral scales must be neutral"
        );

        let gate_off_scales_engaged = OpticsParams {
            profile_corrections: false,
            profile_distortion: 1.4,
            profile_vignetting: 0.6,
            ..Default::default()
        };
        assert!(
            gate_off_scales_engaged.is_neutral(),
            "gate off must ignore the scale fields"
        );

        let gate_on_zero_scales = OpticsParams {
            profile_corrections: true,
            profile_distortion: 0.0,
            profile_vignetting: 0.0,
            ..Default::default()
        };
        assert!(
            gate_on_zero_scales.is_neutral(),
            "gate on with both scales at zero contributes nothing"
        );

        let distortion_only = OpticsParams {
            profile_corrections: true,
            profile_distortion: 1.0,
            profile_vignetting: 0.0,
            ..Default::default()
        };
        assert!(
            !distortion_only.is_neutral(),
            "an engaged distortion scale must run optics"
        );

        let vignetting_only = OpticsParams {
            profile_corrections: true,
            profile_distortion: 0.0,
            profile_vignetting: 1.0,
            ..Default::default()
        };
        assert!(
            !vignetting_only.is_neutral(),
            "an engaged vignetting scale must run optics"
        );

        let defringe_engaged = OpticsParams {
            defringe_purple_amount: 0.5,
            ..Default::default()
        };
        assert!(
            !defringe_engaged.is_neutral(),
            "defringe engages optics regardless of the profile gate"
        );
    }

    /// Gate on + zero scales is indistinguishable from the gate being off —
    /// the lens profile stage is skipped, never a mangled frame.
    #[test]
    fn zero_scale_profile_matches_the_gate_off_path() {
        let (w, h) = (21, 17);
        let mut src = vec![0u8; w * h * 4];
        for (i, px) in src.as_chunks_mut::<4>().0.iter_mut().enumerate() {
            px[0] = (i % 251) as u8;
            px[1] = ((i * 7) % 233) as u8;
            px[2] = ((i * 13) % 199) as u8;
            px[3] = 255;
        }

        let gate_on_zero = OpticsParams {
            profile_corrections: true,
            profile_distortion: 0.0,
            profile_vignetting: 0.0,
            ..Default::default()
        };
        assert_eq!(
            apply_optics(&src, w, h, gate_on_zero),
            apply_optics(&src, w, h, OpticsParams::default()),
            "zero scales must equal the gate being off"
        );

        let defringe_on_zero = OpticsParams {
            profile_corrections: true,
            profile_distortion: 0.0,
            profile_vignetting: 0.0,
            defringe_purple_amount: 0.6,
            ..Default::default()
        };
        let defringe_off = OpticsParams {
            defringe_purple_amount: 0.6,
            ..Default::default()
        };
        assert_eq!(
            apply_optics(&src, w, h, defringe_on_zero),
            apply_optics(&src, w, h, defringe_off),
            "zero scales must not perturb another engaged optics stage"
        );
    }

    /// Gate on with the authored scales must actually reach the frame — the
    /// previous wiring hardcoded the gate off, so this could never differ.
    #[test]
    fn gate_on_with_engaged_scales_changes_the_output() {
        let (w, h) = (33, 33);
        let src = vec![100u8; w * h * 4];
        let gate_on = OpticsParams {
            profile_corrections: true,
            ..Default::default()
        };
        assert_ne!(
            apply_optics(&src, w, h, gate_on),
            apply_optics(&src, w, h, OpticsParams::default()),
            "engaged profile scales must change the pixels"
        );
    }

    #[test]
    fn dng_opcodes_and_crop_factor_work() {
        assert!((crop_factor_scale(21.63) - 2.0).abs() < 0.01);
        let ops = [DngOpcode::FixVignetteRadial([0.2, 0.0, 0.0, 0.0])];
        let src = vec![100u8; 8 * 8 * 4];
        let out = apply_dng_opcodes(&src, 8, 8, &ops);
        assert_ne!(out, src);
    }

    #[test]
    fn lensfun_lookup_and_dng_opcodes_work() {
        let p = lookup_lensfun_profile("Canon RF 24-70mm f/2.8L IS USM").unwrap();
        assert_eq!(p.maker, "Canon");
        assert!(!p.to_dng_opcodes().is_empty());
        assert!(lookup_lensfun_profile("Unknown Experimental Glass").is_none());
    }
}

/// Curated Lensfun-compatible lens calibration profile.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct LensfunProfile {
    pub maker: &'static str,
    pub model: &'static str,
    pub crop_factor: f32,
    pub distortion_a: f32,
    pub distortion_b: f32,
    pub distortion_c: f32,
    pub vignette_k1: f32,
    pub vignette_k2: f32,
}

impl LensfunProfile {
    pub fn to_dng_opcodes(&self) -> Vec<DngOpcode> {
        vec![
            DngOpcode::WarpRectilinear([
                self.distortion_a,
                self.distortion_b,
                self.distortion_c,
                0.0,
            ]),
            DngOpcode::FixVignetteRadial([self.vignette_k1, self.vignette_k2, 0.0, 0.0]),
        ]
    }
}

/// Looks up a curated Lensfun profile by case-insensitive substring match on lens model.
pub fn lookup_lensfun_profile(lens_name: &str) -> Option<LensfunProfile> {
    const DB: &[LensfunProfile] = &[
        LensfunProfile {
            maker: "Canon",
            model: "RF 24-70mm f/2.8L IS USM",
            crop_factor: 1.0,
            distortion_a: 0.008,
            distortion_b: -0.028,
            distortion_c: 0.012,
            vignette_k1: 0.28,
            vignette_k2: 0.12,
        },
        LensfunProfile {
            maker: "Sony",
            model: "FE 24-70mm f/2.8 GM II",
            crop_factor: 1.0,
            distortion_a: 0.006,
            distortion_b: -0.024,
            distortion_c: 0.010,
            vignette_k1: 0.25,
            vignette_k2: 0.10,
        },
        LensfunProfile {
            maker: "Nikon",
            model: "NIKKOR Z 24-70mm f/2.8 S",
            crop_factor: 1.0,
            distortion_a: 0.005,
            distortion_b: -0.020,
            distortion_c: 0.008,
            vignette_k1: 0.22,
            vignette_k2: 0.08,
        },
        LensfunProfile {
            maker: "Fujifilm",
            model: "XF 18-55mm f/2.8-4 R LM OIS",
            crop_factor: 1.5,
            distortion_a: 0.010,
            distortion_b: -0.035,
            distortion_c: 0.014,
            vignette_k1: 0.30,
            vignette_k2: 0.11,
        },
    ];
    let q = lens_name.trim().to_ascii_lowercase();
    if q.is_empty() {
        return None;
    }
    DB.iter()
        .find(|p| {
            let m = p.model.to_ascii_lowercase();
            q.contains(&m) || m.contains(&q)
        })
        .copied()
}

/// DNG OpcodeList2/3 subset for embedded lens profile corrections.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum DngOpcode {
    WarpRectilinear([f32; 4]),
    FixVignetteRadial([f32; 4]),
}

/// Computes full-frame crop factor relative to 35mm diagonal (`43.27mm`).
pub fn crop_factor_scale(sensor_diag_mm: f32) -> f32 {
    if sensor_diag_mm <= 0.0 {
        1.0
    } else {
        43.266_615 / sensor_diag_mm
    }
}

/// Applies DNG `WarpRectilinear` / `FixVignetteRadial` opcodes to an RGBA8 frame.
pub fn apply_dng_opcodes(rgba: &[u8], w: usize, h: usize, opcodes: &[DngOpcode]) -> Vec<u8> {
    let mut out = rgba.to_vec();
    if w == 0 || h == 0 || out.len() != w * h * 4 || opcodes.is_empty() {
        return out;
    }
    let cx = (w - 1) as f32 * 0.5;
    let cy = (h - 1) as f32 * 0.5;
    let norm = cx.hypot(cy).max(1.0);
    for op in opcodes {
        match *op {
            DngOpcode::FixVignetteRadial(k) => {
                for y in 0..h {
                    for x in 0..w {
                        let r = ((x as f32 - cx).hypot(y as f32 - cy)) / norm;
                        let r2 = r * r;
                        let gain = (1.0 + k[0] * r2 + k[1] * r2 * r2).clamp(0.5, 2.5);
                        let i = (y * w + x) * 4;
                        for c in 0..3 {
                            out[i + c] = (out[i + c] as f32 * gain).round().clamp(0.0, 255.0) as u8;
                        }
                    }
                }
            }
            DngOpcode::WarpRectilinear(k) => {
                let snap = out.clone();
                for y in 0..h {
                    for x in 0..w {
                        let dx = (x as f32 - cx) / norm;
                        let dy = (y as f32 - cy) / norm;
                        let r2 = dx * dx + dy * dy;
                        let s = 1.0 + k[0] * r2 + k[1] * r2 * r2;
                        let sx = (cx + dx * s * norm).round().clamp(0.0, (w - 1) as f32) as usize;
                        let sy = (cy + dy * s * norm).round().clamp(0.0, (h - 1) as f32) as usize;
                        let di = (y * w + x) * 4;
                        let si = (sy * w + sx) * 4;
                        out[di..di + 3].copy_from_slice(&snap[si..si + 3]);
                    }
                }
            }
        }
    }
    out
}

#[cfg(test)]
#[path = "optics/defringe_test.rs"]
mod defringe_test;

#[cfg(test)]
#[path = "optics/lensdb_test.rs"]
mod lensdb_test;
