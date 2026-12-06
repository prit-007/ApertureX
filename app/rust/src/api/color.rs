//! Colour + LUT API exposed across the `flutter_rust_bridge` boundary.
//!
//! Thin wrappers over [`crate::color`]: bake the point-wise grade (plus tone
//! curves) into a 2D-packed 3D LUT (preview), or apply the same pipeline
//! per-pixel (export). Both call the same core, so preview and export agree.

use std::collections::HashMap;

use crate::color::{self, CurveSet, GradeParams};
use crate::decode::decode_rgba;

/// Point-wise grade parameters (all neutral at 0).
#[derive(Default)]
pub struct ColorParams {
    pub exposure: f32,
    pub contrast: f32,
    pub highlights: f32,
    pub shadows: f32,
    pub whites: f32,
    pub blacks: f32,
    pub saturation: f32,
    pub temperature: f32,
    pub tint: f32,
    pub vibrance: f32,
    pub grade_shadow_hue: f32,
    pub grade_shadow_sat: f32,
    pub grade_shadow_lum: f32,
    pub grade_mid_hue: f32,
    pub grade_mid_sat: f32,
    pub grade_mid_lum: f32,
    pub grade_highlight_hue: f32,
    pub grade_highlight_sat: f32,
    pub grade_highlight_lum: f32,
    pub grade_blending: f32,
    pub grade_balance: f32,
    pub grade_global_hue: f32,
    pub grade_global_sat: f32,
    pub grade_global_lum: f32,
}

impl ColorParams {
    pub(crate) fn to_core(&self) -> GradeParams {
        GradeParams {
            exposure: self.exposure,
            contrast: self.contrast,
            highlights: self.highlights,
            shadows: self.shadows,
            whites: self.whites,
            blacks: self.blacks,
            saturation: self.saturation,
            temperature: self.temperature,
            tint: self.tint,
            vibrance: self.vibrance,
            grade_shadow_hue: self.grade_shadow_hue,
            grade_shadow_sat: self.grade_shadow_sat,
            grade_shadow_lum: self.grade_shadow_lum,
            grade_mid_hue: self.grade_mid_hue,
            grade_mid_sat: self.grade_mid_sat,
            grade_mid_lum: self.grade_mid_lum,
            grade_highlight_hue: self.grade_highlight_hue,
            grade_highlight_sat: self.grade_highlight_sat,
            grade_highlight_lum: self.grade_highlight_lum,
            grade_blending: self.grade_blending,
            grade_balance: self.grade_balance,
            grade_global_hue: self.grade_global_hue,
            grade_global_sat: self.grade_global_sat,
            grade_global_lum: self.grade_global_lum,
        }
    }
    pub fn is_neutral(&self) -> bool {
        self.exposure == 0.0
            && self.contrast == 0.0
            && self.highlights == 0.0
            && self.shadows == 0.0
            && self.whites == 0.0
            && self.blacks == 0.0
            && self.saturation == 0.0
            && self.temperature == 0.0
            && self.tint == 0.0
            && self.vibrance == 0.0
            && self.grade_shadow_hue == 0.0
            && self.grade_shadow_sat == 0.0
            && self.grade_shadow_lum == 0.0
            && self.grade_mid_hue == 0.0
            && self.grade_mid_sat == 0.0
            && self.grade_mid_lum == 0.0
            && self.grade_highlight_hue == 0.0
            && self.grade_highlight_sat == 0.0
            && self.grade_highlight_lum == 0.0
            && self.grade_balance == 0.0
            && self.grade_global_sat == 0.0
            && self.grade_global_lum == 0.0
    }
}

/// Tone-curve control points, flat `[x0,y0,x1,y1,...]` per curve. An empty list
/// is the identity curve.
pub struct CurveParams {
    pub master: Vec<f32>,
    pub red: Vec<f32>,
    pub green: Vec<f32>,
    pub blue: Vec<f32>,
}

impl CurveParams {
    pub(crate) fn to_set(&self) -> CurveSet {
        CurveSet::from_points(&self.master, &self.red, &self.green, &self.blue)
    }
}

/// Converts a flat HSL slice (8 bands × 3) to a fixed `[f32; 24]`.
/// Returns an error if the input length is not exactly 24 (or empty for neutral default).
pub(crate) fn try_to_hsl24(v: &[f32]) -> Result<[f32; 24], String> {
    if v.is_empty() {
        return Ok([0.0f32; 24]);
    }
    if v.len() != 24 {
        return Err(format!(
            "invalid HSL array length: expected 24 (8 bands × 3), got {}",
            v.len()
        ));
    }
    let mut a = [0.0f32; 24];
    a.copy_from_slice(v);
    Ok(a)
}

/// Fallback wrapper for internal backward compatibility that converts HSL or logs an error.
pub(crate) fn to_hsl24(v: &[f32]) -> [f32; 24] {
    match try_to_hsl24(v) {
        Ok(arr) => arr,
        Err(e) => {
            eprintln!("warning: {e} (falling back to neutral)");
            [0.0f32; 24]
        }
    }
}

/// A colour pipeline baked into a 2D-packed RGBA8 LUT atlas.
pub struct LutData {
    pub size: u32,
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
}

/// Bridge struct for the point-wise advanced grade (B&W treatment + HDR edit).
#[derive(Clone, Debug)]
pub struct AdvancedGradeSpec {
    pub treatment: u8,
    pub bw_mix: Vec<f32>,
    pub hdr_max_ev: f32,
    pub hdr_sdr_brightness: f32,
    pub hdr_sdr_contrast: f32,
    pub hdr_sdr_highlights: f32,
    pub hdr_sdr_shadows: f32,
    pub hdr_sdr_whites: f32,
    pub hdr_sdr_clarity: f32,
}

impl AdvancedGradeSpec {
    pub(crate) fn to_core(&self) -> color::AdvancedGrade {
        let mut mix = [0.0f32; 8];
        for (i, &v) in self.bw_mix.iter().take(8).enumerate() {
            mix[i] = v;
        }
        color::AdvancedGrade {
            treatment: if self.treatment == 1 {
                crate::advanced::Treatment::Bw
            } else {
                crate::advanced::Treatment::Color
            },
            bw_mix: mix,
            hdr: crate::advanced::HdrEdit {
                max_ev: self.hdr_max_ev,
                sdr_brightness: self.hdr_sdr_brightness,
                sdr_contrast: self.hdr_sdr_contrast,
                sdr_highlights: self.hdr_sdr_highlights,
                sdr_shadows: self.hdr_sdr_shadows,
                sdr_whites: self.hdr_sdr_whites,
                sdr_clarity: self.hdr_sdr_clarity,
            },
        }
    }
}

/// Bakes the grade (tone curves + HSL mix) into a 3D LUT atlas.
pub fn bake_lut3d(size: u32, params: ColorParams, curves: CurveParams, hsl: Vec<f32>) -> LutData {
    let clamped_size = size.clamp(2, 256);
    let set = curves.to_set();
    let rgba =
        color::bake_lut3d_curves(clamped_size, params.to_core(), Some(&set), &to_hsl24(&hsl));
    LutData {
        size: clamped_size,
        width: clamped_size * clamped_size,
        height: clamped_size,
        rgba,
    }
}

/// Bakes the grade + point-wise [`AdvancedGradeSpec`] (B&W + HDR) into a 3D LUT atlas.
pub fn bake_lut3d_advanced(
    size: u32,
    params: ColorParams,
    curves: CurveParams,
    hsl: Vec<f32>,
    advanced: AdvancedGradeSpec,
) -> LutData {
    let clamped_size = size.clamp(2, 256);
    let set = curves.to_set();
    let rgba = color::bake_lut3d_curves_advanced(
        clamped_size,
        params.to_core(),
        Some(&set),
        &to_hsl24(&hsl),
        &advanced.to_core(),
    );
    LutData {
        size: clamped_size,
        width: clamped_size * clamped_size,
        height: clamped_size,
        rgba,
    }
}

/// Applies the same pipeline (tone curves + HSL) per-pixel over RGBA — the
/// export twin of the LUT.
pub fn grade_rgba(
    rgba: Vec<u8>,
    params: ColorParams,
    curves: CurveParams,
    hsl: Vec<f32>,
) -> Vec<u8> {
    use rayon::prelude::*;
    let p = params.to_core();
    let set = curves.to_set();
    let hsl = to_hsl24(&hsl);
    let mut out = rgba;
    out.par_chunks_exact_mut(4).for_each(|px| {
        let graded = color::grade_pixel_u8(px[0], px[1], px[2], p, Some(&set), &hsl);
        px[0] = graded[0];
        px[1] = graded[1];
        px[2] = graded[2];
    });
    out
}

/// Applies the colour pipeline in scene-linear float over RGBA f32 pixels,
/// preserving highlight headroom without 8-bit clipping.
pub fn grade_linear_rgba(
    linear_rgba: Vec<f32>,
    params: ColorParams,
    curves: CurveParams,
    hsl: Vec<f32>,
) -> Vec<f32> {
    use rayon::prelude::*;
    let p = params.to_core();
    let set = curves.to_set();
    let hsl = to_hsl24(&hsl);
    let mut out = linear_rgba;
    out.par_chunks_exact_mut(4).for_each(|px| {
        let graded = color::grade_pixel_linear(px[0], px[1], px[2], p, Some(&set), &hsl);
        px[0] = graded[0];
        px[1] = graded[1];
        px[2] = graded[2];
    });
    out
}

/// Converts a scene-linear RGBA f32 buffer to sRGB RGBA8 for display/texture upload.
pub fn linear_rgba_to_srgb_rgba8(linear_rgba: Vec<f32>) -> Vec<u8> {
    use rayon::prelude::*;
    let count = linear_rgba.len() / 4;
    let mut out = vec![0u8; count * 4];
    out.par_chunks_exact_mut(4)
        .zip(linear_rgba.par_chunks_exact(4))
        .for_each(|(dst, src)| {
            dst[0] = (color::linear_to_srgb(src[0].clamp(0.0, 1.0)) * 255.0 + 0.5) as u8;
            dst[1] = (color::linear_to_srgb(src[1].clamp(0.0, 1.0)) * 255.0 + 0.5) as u8;
            dst[2] = (color::linear_to_srgb(src[2].clamp(0.0, 1.0)) * 255.0 + 0.5) as u8;
            dst[3] = (src[3].clamp(0.0, 1.0) * 255.0 + 0.5) as u8;
        });
    out
}

/// Bilinearly downscales a scene-linear RGBA f32 buffer so its longest edge <= `max_dim`.
pub fn downscale_linear_rgba(
    linear_rgba: Vec<f32>,
    width: u32,
    height: u32,
    max_dim: u32,
) -> crate::api::decode::LinearRgbaImage {
    let w = width as usize;
    let h = height as usize;
    if w == 0 || h == 0 || max_dim == 0 || w.max(h) <= max_dim as usize {
        return crate::api::decode::LinearRgbaImage {
            width,
            height,
            data: linear_rgba,
        };
    }
    let scale = max_dim as f32 / w.max(h) as f32;
    let dst_w = ((w as f32 * scale).round() as usize).max(1);
    let dst_h = ((h as f32 * scale).round() as usize).max(1);
    let mut out = vec![0.0f32; dst_w * dst_h * 4];
    for dy in 0..dst_h {
        let sy = (dy as f32 + 0.5) * (h as f32 / dst_h as f32) - 0.5;
        let y0 = (sy.floor() as isize).clamp(0, h as isize - 1) as usize;
        let y1 = (y0 + 1).min(h - 1);
        let fy = (sy - y0 as f32).clamp(0.0, 1.0);
        for dx in 0..dst_w {
            let sx = (dx as f32 + 0.5) * (w as f32 / dst_w as f32) - 0.5;
            let x0 = (sx.floor() as isize).clamp(0, w as isize - 1) as usize;
            let x1 = (x0 + 1).min(w - 1);
            let fx = (sx - x0 as f32).clamp(0.0, 1.0);
            let i00 = (y0 * w + x0) * 4;
            let i10 = (y0 * w + x1) * 4;
            let i01 = (y1 * w + x0) * 4;
            let i11 = (y1 * w + x1) * 4;
            let dst_i = (dy * dst_w + dx) * 4;
            for c in 0..4 {
                let top = linear_rgba[i00 + c] * (1.0 - fx) + linear_rgba[i10 + c] * fx;
                let bot = linear_rgba[i01 + c] * (1.0 - fx) + linear_rgba[i11 + c] * fx;
                out[dst_i + c] = top * (1.0 - fy) + bot * fy;
            }
        }
    }
    crate::api::decode::LinearRgbaImage {
        width: dst_w as u32,
        height: dst_h as u32,
        data: out,
    }
}

/// Exports the grade (tone curves + HSL mix + color wheels) as a DaVinci Resolve / Premiere compliant `.cube` 3D LUT string.
pub fn export_cube_lut(
    size: u32,
    params: ColorParams,
    curves: CurveParams,
    hsl: Vec<f32>,
    title: Option<String>,
) -> String {
    let set = curves.to_set();
    color::export_cube_lut(
        size,
        params.to_core(),
        Some(&set),
        &to_hsl24(&hsl),
        title.as_deref(),
    )
}

/// Analyzes image luminance/color and returns suggested auto-tone adjustments.
///
/// Returns a map of parameter name → suggested value:
/// Analyzes image luminance/color and returns suggested auto-tone adjustments.
///
/// Accepts JPEG bytes (decodes internally). Returns a map of parameter name to
/// suggested value:
///   - `exposure`: EV to bring mean luminance to mid-gray (~0.18)
///   - `contrast`: based on luminance standard deviation
///   - `highlights`/`shadows`: based on histogram clipping
///   - `whites`/`blacks`: based on 99th/1st luminance percentiles
///   - `temperature`/`tint`: based on white balance analysis
pub fn auto_tone(jpeg: Vec<u8>) -> Option<HashMap<String, f64>> {
    // Decode JPEG to RGBA
    let decoded = match decode_rgba(&jpeg) {
        Ok(d) => d,
        Err(_) => return None,
    };

    let rgba = decoded.rgba;
    let width = decoded.width;
    let height = decoded.height;
    let n = width * height;
    if n == 0 || rgba.len() < n * 4 {
        return None;
    }

    // Collect luminance samples (downsample for speed)
    let step = (n / 50000).max(1);
    let mut luma_sum = 0.0f64;
    let mut luma_sq_sum = 0.0f64;
    let mut r_sum = 0.0f64;
    let mut g_sum = 0.0f64;
    let mut b_sum = 0.0f64;
    let mut sat_sum = 0.0f64;
    let mut skin_luma_sum = 0.0f64;
    let mut skin_count = 0usize;
    let mut count = 0usize;

    let mut lumas = Vec::with_capacity(n / step);
    for i in (0..n * 4).step_by(step * 4) {
        let r = rgba[i] as f64 / 255.0;
        let g = rgba[i + 1] as f64 / 255.0;
        let b = rgba[i + 2] as f64 / 255.0;
        let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        lumas.push(luma);
        luma_sum += luma;
        luma_sq_sum += luma * luma;
        r_sum += r;
        g_sum += g;
        b_sum += b;

        let max_c = r.max(g).max(b);
        let min_c = r.min(g).min(b);
        let sat = if max_c > 0.0 {
            (max_c - min_c) / max_c
        } else {
            0.0
        };
        sat_sum += sat;

        // Skin-tone detection prior (warm reddish-golden tones)
        if r > 0.25
            && g > 0.12
            && b > 0.08
            && r > g
            && g > b
            && (r - g) >= 0.03
            && (r - g) <= 0.40
            && (g - b) >= 0.015
            && (g - b) <= 0.30
        {
            skin_luma_sum += luma;
            skin_count += 1;
        }

        count += 1;
    }

    if count == 0 {
        return None;
    }

    let mean_luma = luma_sum / count as f64;
    let variance = luma_sq_sum / count as f64 - mean_luma * mean_luma;
    let std_luma = variance.max(0.0).sqrt();

    // Percentiles for clipping and whites/blacks
    lumas.sort_by(|a, b| a.total_cmp(b));
    let p0_1_idx = ((count as f64 * 0.001).round() as usize).min(count - 1);
    let p1_idx = ((count as f64 * 0.01).round() as usize).min(count - 1);
    let p99_idx = ((count as f64 * 0.99).round() as usize).min(count - 1);
    let p99_9_idx = ((count as f64 * 0.999).round() as usize).min(count - 1);

    let p0_1 = lumas.get(p0_1_idx).copied().unwrap_or(0.0);
    let p1 = lumas.get(p1_idx).copied().unwrap_or(0.0);
    let p99 = lumas.get(p99_idx).copied().unwrap_or(1.0);
    let p99_9 = lumas.get(p99_9_idx).copied().unwrap_or(1.0);

    // Target mean luminance ~0.18 (mid-gray)
    let target_luma = 0.18;
    let mut exposure = (target_luma / mean_luma.max(0.001)).log2().clamp(-2.0, 2.0);

    // Skin-tone awareness: protect portrait highlights from blowing out
    let has_skin = skin_count > (count / 100);
    if has_skin {
        let skin_mean = skin_luma_sum / skin_count as f64;
        let skin_target_exposure = (0.52 / skin_mean.max(0.05)).log2().clamp(-1.5, 1.5);
        // Blend general exposure with skin-safe exposure
        exposure = exposure * 0.4 + skin_target_exposure * 0.6;
    }

    // Contrast based on std deviation
    let contrast = (std_luma * 2.0 - 0.3).clamp(-0.5, 0.5);

    // Whites and blacks recovery from clipping percentiles
    let whites = ((p99_9 - 0.96) * 2.5).clamp(-1.0, 0.5);
    let blacks = ((0.04 - p0_1) * 2.5).clamp(-0.5, 1.0);

    // Continuous highlight/shadow recovery based on histogram clipping
    let highlights = if p99 > 0.90 || p99_9 > 0.98 {
        (-((p99 - 0.88).max(0.0) * 4.0)).clamp(-1.0, 0.0)
    } else {
        0.0
    };
    let shadows = if p1 < 0.08 || p0_1 < 0.02 {
        ((0.10 - p1).max(0.0) * 4.0).clamp(0.0, 1.0)
    } else {
        0.0
    };

    // Temperature/tint from color balance with skin tone protection
    let mean_r = r_sum / count as f64;
    let mean_g = g_sum / count as f64;
    let mean_b = b_sum / count as f64;
    let mut temperature = ((mean_r - mean_b) * 2.0).clamp(-0.5, 0.5);
    let mut tint = ((mean_g - (mean_r + mean_b) / 2.0) * 2.0).clamp(-0.5, 0.5);

    if has_skin {
        // Prevent skin tones from turning sickly green or cold blue
        temperature = (temperature * 0.5 + 0.04).clamp(-0.3, 0.4);
        tint = tint.clamp(-0.15, 0.15);
    }

    // Vibrance boost for muted scenes
    let mean_sat = sat_sum / count as f64;
    let vibrance = if mean_sat < 0.30 {
        ((0.30 - mean_sat) * 1.5).clamp(0.0, 0.4)
    } else {
        0.0
    };

    let mut map = HashMap::new();
    map.insert("exposure".to_string(), exposure);
    map.insert("contrast".to_string(), contrast);
    map.insert("highlights".to_string(), highlights);
    map.insert("shadows".to_string(), shadows);
    map.insert("whites".to_string(), whites);
    map.insert("blacks".to_string(), blacks);
    map.insert("temperature".to_string(), temperature);
    map.insert("tint".to_string(), tint);
    map.insert("vibrance".to_string(), vibrance);

    Some(map)
}

/// A normalized face box for face-aware auto-tone.
/// All values are normalized [0.0, 1.0]: cx/cy = center, rx/ry = radius.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FaceBox {
    pub cx: f32,
    pub cy: f32,
    pub rx: f32,
    pub ry: f32,
}

/// Face-aware auto-tone.
///
/// Like [`auto_tone`] but weights pixels inside detected face boxes more
/// heavily (2x weight) in luminance and color-balance calculations. This
/// ensures exposure and white balance are optimized for faces rather than
/// the whole scene, preventing underexposed portraits against bright
/// backgrounds or blown-out skin against dark scenes.
///
/// Returns `None` if the JPEG cannot be decoded.
pub fn auto_tone_with_faces(jpeg: Vec<u8>, faces: Vec<FaceBox>) -> Option<HashMap<String, f64>> {
    // Decode JPEG to RGBA
    let decoded = match decode_rgba(&jpeg) {
        Ok(d) => d,
        Err(_) => return None,
    };

    let rgba = decoded.rgba;
    let width = decoded.width;
    let height = decoded.height;
    let n = width * height;
    if n == 0 || rgba.len() < n * 4 {
        return None;
    }

    // Helper: check if a pixel is inside any face box
    let in_face = |px: usize, py: usize| {
        let cx_norm = px as f32 / (width as f32 - 1.0).max(1.0);
        let cy_norm = py as f32 / (height as f32 - 1.0).max(1.0);
        faces.iter().any(|f| {
            let dx = (cx_norm - f.cx).abs() / f.rx.max(0.01);
            let dy = (cy_norm - f.cy).abs() / f.ry.max(0.01);
            (dx * dx + dy * dy) <= 1.0
        })
    };

    // Collect luminance samples (downsample for speed)
    let step = (n / 50000).max(1);
    let mut luma_sum = 0.0f64;
    let mut luma_sq_sum = 0.0f64;
    let mut r_sum = 0.0f64;
    let mut g_sum = 0.0f64;
    let mut b_sum = 0.0f64;
    let mut sat_sum = 0.0f64;
    let mut skin_luma_sum = 0.0f64;
    let mut skin_count = 0usize;
    let mut count = 0usize;
    let mut weight_sum = 0.0f64;

    let mut lumas = Vec::with_capacity(n / step);
    for py in (0..height).step_by(step) {
        for px in (0..width).step_by(step) {
            let i = (py * width + px) * 4;
            let r = rgba[i] as f64 / 255.0;
            let g = rgba[i + 1] as f64 / 255.0;
            let b = rgba[i + 2] as f64 / 255.0;
            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
            lumas.push(luma);

            // Face pixels get 2x weight
            let weight = if in_face(px, py) { 2.0f64 } else { 1.0f64 };

            luma_sum += luma * weight;
            luma_sq_sum += luma * luma * weight;
            r_sum += r * weight;
            g_sum += g * weight;
            b_sum += b * weight;

            let max_c = r.max(g).max(b);
            let min_c = r.min(g).min(b);
            let sat = if max_c > 0.0 {
                (max_c - min_c) / max_c
            } else {
                0.0
            };
            sat_sum += sat * weight;

            // Skin-tone detection prior (warm reddish-golden tones)
            if r > 0.25
                && g > 0.12
                && b > 0.08
                && r > g
                && g > b
                && (r - g) >= 0.03
                && (r - g) <= 0.40
                && (g - b) >= 0.015
                && (g - b) <= 0.30
            {
                skin_luma_sum += luma * weight;
                skin_count += 1;
            }

            count += 1;
            weight_sum += weight;
        }
    }

    if count == 0 {
        return None;
    }

    let mean_luma = luma_sum / weight_sum.max(1.0);
    let variance = luma_sq_sum / weight_sum.max(1.0) - mean_luma * mean_luma;
    let std_luma = variance.max(0.0).sqrt();

    // Percentiles for clipping and whites/blacks
    lumas.sort_by(|a, b| a.total_cmp(b));
    let p0_1_idx = ((lumas.len() as f64 * 0.001).round() as usize).min(lumas.len() - 1);
    let p1_idx = ((lumas.len() as f64 * 0.01).round() as usize).min(lumas.len() - 1);
    let p99_idx = ((lumas.len() as f64 * 0.99).round() as usize).min(lumas.len() - 1);
    let p99_9_idx = ((lumas.len() as f64 * 0.999).round() as usize).min(lumas.len() - 1);

    let p0_1 = lumas.get(p0_1_idx).copied().unwrap_or(0.0);
    let p1 = lumas.get(p1_idx).copied().unwrap_or(0.0);
    let p99 = lumas.get(p99_idx).copied().unwrap_or(1.0);
    let p99_9 = lumas.get(p99_9_idx).copied().unwrap_or(1.0);

    // Target mean luminance ~0.18 (mid-gray)
    let target_luma = 0.18;
    let mut exposure = (target_luma / mean_luma.max(0.001)).log2().clamp(-2.0, 2.0);

    // Skin-tone awareness: protect portrait highlights from blowing out
    let has_skin = skin_count > (count / 100);
    if has_skin {
        let skin_mean = skin_luma_sum / skin_count as f64;
        let skin_target_exposure = (0.52 / skin_mean.max(0.05)).log2().clamp(-1.5, 1.5);
        // Blend general exposure with skin-safe exposure
        exposure = exposure * 0.4 + skin_target_exposure * 0.6;
    }

    // Contrast based on std deviation
    let contrast = (std_luma * 2.0 - 0.3).clamp(-0.5, 0.5);

    // Whites and blacks recovery from clipping percentiles
    let whites = ((p99_9 - 0.96) * 2.5).clamp(-1.0, 0.5);
    let blacks = ((0.04 - p0_1) * 2.5).clamp(-0.5, 1.0);

    // Continuous highlight/shadow recovery based on histogram clipping
    let highlights = if p99 > 0.90 || p99_9 > 0.98 {
        (-((p99 - 0.88).max(0.0) * 4.0)).clamp(-1.0, 0.0)
    } else {
        0.0
    };
    let shadows = if p1 < 0.08 || p0_1 < 0.02 {
        ((0.10 - p1).max(0.0) * 4.0).clamp(0.0, 1.0)
    } else {
        0.0
    };

    // Temperature/tint from color balance with skin tone protection
    let mean_r = r_sum / weight_sum.max(1.0);
    let mean_g = g_sum / weight_sum.max(1.0);
    let mean_b = b_sum / weight_sum.max(1.0);
    let mut temperature = ((mean_r - mean_b) * 2.0).clamp(-0.5, 0.5);
    let mut tint = ((mean_g - (mean_r + mean_b) / 2.0) * 2.0).clamp(-0.5, 0.5);

    if has_skin {
        // Prevent skin tones from turning sickly green or cold blue
        temperature = (temperature * 0.5 + 0.04).clamp(-0.3, 0.4);
        tint = tint.clamp(-0.15, 0.15);
    }

    // Vibrance boost for muted scenes
    let mean_sat = sat_sum / weight_sum.max(1.0);
    let vibrance = if mean_sat < 0.30 {
        ((0.30 - mean_sat) * 1.5).clamp(0.0, 0.4)
    } else {
        0.0
    };

    let mut map = HashMap::new();
    map.insert("exposure".to_string(), exposure);
    map.insert("contrast".to_string(), contrast);
    map.insert("highlights".to_string(), highlights);
    map.insert("shadows".to_string(), shadows);
    map.insert("whites".to_string(), whites);
    map.insert("blacks".to_string(), blacks);
    map.insert("temperature".to_string(), temperature);
    map.insert("tint".to_string(), tint);
    map.insert("vibrance".to_string(), vibrance);

    Some(map)
}

/// Point color adjustment definition across the bridge.
pub struct ApiPointColor {
    pub target_h: f32,
    pub target_s: f32,
    pub target_l: f32,
    pub range_h: f32,
    pub range_s: f32,
    pub range_l: f32,
    pub falloff: f32,
    pub shift_h: f32,
    pub shift_s: f32,
    pub shift_l: f32,
}

/// Camera calibration parameters across the bridge.
pub struct ApiCalibrationParams {
    pub shadow_tint: f32,
    pub red_hue: f32,
    pub red_sat: f32,
    pub green_hue: f32,
    pub green_sat: f32,
    pub blue_hue: f32,
    pub blue_sat: f32,
}

/// Applies a list of point color adjustments to an RGBA buffer.
pub fn apply_point_colors(
    mut rgba: Vec<u8>,
    width: u32,
    height: u32,
    points: Vec<ApiPointColor>,
) -> Vec<u8> {
    if points.is_empty() || crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return rgba;
    }
    let internal_points: Vec<color::PointColor> = points
        .into_iter()
        .map(|p| color::PointColor {
            target_h: p.target_h,
            target_s: p.target_s,
            target_l: p.target_l,
            range_h: p.range_h,
            range_s: p.range_s,
            range_l: p.range_l,
            falloff: p.falloff,
            shift_h: p.shift_h,
            shift_s: p.shift_s,
            shift_l: p.shift_l,
        })
        .collect();

    let total = (width as usize * height as usize * 4).min(rgba.len());
    for idx in (0..total).step_by(4) {
        let r = rgba[idx] as f32 / 255.0;
        let g = rgba[idx + 1] as f32 / 255.0;
        let b = rgba[idx + 2] as f32 / 255.0;

        let out = color::apply_point_colors([r, g, b], &internal_points);
        rgba[idx] = (out[0] * 255.0).round().clamp(0.0, 255.0) as u8;
        rgba[idx + 1] = (out[1] * 255.0).round().clamp(0.0, 255.0) as u8;
        rgba[idx + 2] = (out[2] * 255.0).round().clamp(0.0, 255.0) as u8;
    }
    rgba
}

/// Applies camera calibration primary shifts to an RGBA buffer.
pub fn apply_camera_calibration(
    mut rgba: Vec<u8>,
    width: u32,
    height: u32,
    calib: ApiCalibrationParams,
) -> Vec<u8> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return rgba;
    }
    let internal_calib = color::CalibrationParams {
        shadow_tint: calib.shadow_tint,
        red_hue: calib.red_hue,
        red_sat: calib.red_sat,
        green_hue: calib.green_hue,
        green_sat: calib.green_sat,
        blue_hue: calib.blue_hue,
        blue_sat: calib.blue_sat,
    };

    let total = (width as usize * height as usize * 4).min(rgba.len());
    for idx in (0..total).step_by(4) {
        let r = rgba[idx] as f32 / 255.0;
        let g = rgba[idx + 1] as f32 / 255.0;
        let b = rgba[idx + 2] as f32 / 255.0;

        let out = color::apply_calibration([r, g, b], &internal_calib);
        rgba[idx] = (out[0] * 255.0).round().clamp(0.0, 255.0) as u8;
        rgba[idx + 1] = (out[1] * 255.0).round().clamp(0.0, 255.0) as u8;
        rgba[idx + 2] = (out[2] * 255.0).round().clamp(0.0, 255.0) as u8;
    }
    rgba
}

/// Transfers the tonal and 3-way color grading look of `reference_rgba`
/// onto `target_rgba`, returning editable recipe adjustments.
pub fn match_reference_look(
    target_rgba: Vec<u8>,
    target_w: u32,
    target_h: u32,
    reference_rgba: Vec<u8>,
    ref_w: u32,
    ref_h: u32,
) -> Result<HashMap<String, f32>, String> {
    color::match_reference_look(
        &target_rgba,
        target_w as usize,
        target_h as usize,
        &reference_rgba,
        ref_w as usize,
        ref_h as usize,
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::export::encode_jpeg;

    fn make_gray_jpeg(gray: u8) -> Vec<u8> {
        let rgba = vec![gray; 16 * 16 * 4];
        encode_jpeg(&rgba, 16, 16, 80, &[]).unwrap()
    }

    #[test]
    fn auto_tone_neutral_gray_returns_neutral_adjustments() {
        // Uniform mid-gray image → minimal adjustments
        let jpeg = make_gray_jpeg(46u8); // ~18% gray
        let result = auto_tone(jpeg);
        assert!(result.is_some());
        let m = result.unwrap();
        // Exposure should be near 0 for 18% gray
        assert!((m["exposure"] - 0.0).abs() < 0.3);
    }

    #[test]
    fn auto_tone_dark_image_positive_exposure() {
        // Very dark image → positive exposure
        let jpeg = make_gray_jpeg(20u8);
        let result = auto_tone(jpeg);
        assert!(result.is_some());
        let m = result.unwrap();
        assert!(m["exposure"] > 0.0);
    }

    #[test]
    fn auto_tone_bright_image_negative_exposure() {
        // Very bright image → negative exposure
        let jpeg = make_gray_jpeg(240u8);
        let result = auto_tone(jpeg);
        assert!(result.is_some());
        let m = result.unwrap();
        assert!(m["exposure"] < 0.0);
    }

    #[test]
    fn auto_tone_empty_returns_none() {
        assert!(auto_tone(vec![]).is_none());
    }

    /// Face-aware auto-tone returns Some map with same keys as auto_tone.
    #[test]
    fn auto_tone_with_faces_returns_same_keys() {
        let jpeg = make_gray_jpeg(46u8);
        let faces = vec![FaceBox {
            cx: 0.5,
            cy: 0.5,
            rx: 0.2,
            ry: 0.2,
        }];
        let result = auto_tone_with_faces(jpeg, faces);
        assert!(result.is_some());
        let m = result.unwrap();
        assert!(m.contains_key("exposure"));
        assert!(m.contains_key("contrast"));
        assert!(m.contains_key("temperature"));
        assert!(m.contains_key("tint"));
    }

    /// Face-aware auto-tone with no faces falls back to regular auto_tone.
    #[test]
    fn auto_tone_with_faces_no_faces_matches_auto_tone() {
        let jpeg = make_gray_jpeg(46u8);
        let with_faces = auto_tone_with_faces(jpeg.clone(), vec![]);
        let without_faces = auto_tone(jpeg);
        assert_eq!(with_faces, without_faces);
    }

    /// Face-aware auto-tone weights face pixels more heavily in exposure.
    /// A dark face region should pull exposure up more than regular auto_tone.
    #[test]
    fn auto_tone_with_faces_weights_face_pixels() {
        // Create an image where the center (face area) is dark but edges are bright
        let (w, h) = (16, 16);
        let mut rgba = vec![240u8; w * h * 4]; // bright background
                                               // Dark center region (simulating a face in shadow)
        for y in 6..10 {
            for x in 6..10 {
                let idx = (y * w + x) * 4;
                rgba[idx] = 40;
                rgba[idx + 1] = 40;
                rgba[idx + 2] = 40;
                rgba[idx + 3] = 255;
            }
        }
        let jpeg = encode_jpeg(&rgba, w as u32, h as u32, 80, &[]).unwrap();

        let faces = vec![FaceBox {
            cx: 0.5,
            cy: 0.5,
            rx: 0.25,
            ry: 0.25,
        }];
        let result = auto_tone_with_faces(jpeg, faces);
        assert!(result.is_some());
        let m = result.unwrap();
        // Face-aware should give higher exposure (lift the dark face)
        // than regular auto_tone which would be dominated by bright background
        let regular = auto_tone(encode_jpeg(&rgba, w as u32, h as u32, 80, &[]).unwrap());
        assert!(regular.is_some());
        let rm = regular.unwrap();
        // Face-aware exposure should be >= regular (lifting dark face)
        assert!(
            m["exposure"] >= rm["exposure"],
            "face-aware exposure ({}) should be >= regular ({}) for dark face",
            m["exposure"],
            rm["exposure"]
        );
    }

    /// Invalid JPEG returns None.
    #[test]
    fn auto_tone_with_faces_invalid_jpeg_returns_none() {
        assert!(auto_tone_with_faces(vec![], vec![]).is_none());
    }

    #[test]
    fn try_to_hsl24_valid_length() {
        let input: Vec<f32> = (0..24).map(|i| i as f32 * 0.1).collect();
        let res = try_to_hsl24(&input);
        assert!(res.is_ok());
        let arr = res.unwrap();
        assert_eq!(arr.len(), 24);
        assert!((arr[0] - 0.0).abs() < 1e-5);
        assert!((arr[23] - 2.3).abs() < 1e-5);
    }

    #[test]
    fn try_to_hsl24_empty_returns_neutral() {
        let res = try_to_hsl24(&[]);
        assert!(res.is_ok());
        assert_eq!(res.unwrap(), [0.0f32; 24]);
    }

    #[test]
    fn try_to_hsl24_wrong_length_returns_err() {
        let short = vec![0.5f32; 10];
        assert!(try_to_hsl24(&short).is_err());

        let long = vec![0.5f32; 30];
        assert!(try_to_hsl24(&long).is_err());
    }

    #[test]
    fn grade_linear_rgba_preserves_highlight_headroom() {
        let linear = vec![0.5, 0.25, 0.1, 1.0];
        let params = ColorParams {
            exposure: 1.0,
            ..Default::default()
        };
        let curves = CurveParams {
            master: vec![],
            red: vec![],
            green: vec![],
            blue: vec![],
        };
        let out = grade_linear_rgba(linear, params, curves, vec![]);
        assert_eq!(out.len(), 4);
        assert!(
            out[0] > 0.5,
            "positive exposure should lift linear R: {}",
            out[0]
        );
        assert!((out[3] - 1.0).abs() < 1e-6);
    }

    #[test]
    fn linear_rgba_to_srgb_rgba8_maps_mid_grey_correctly() {
        let rgba8 = linear_rgba_to_srgb_rgba8(vec![0.0, 0.5, 1.0, 1.0]);
        assert_eq!(rgba8[0], 0);
        assert!(
            rgba8[1] > 180 && rgba8[1] < 195,
            "0.5 linear -> ~188 sRGB, got {}",
            rgba8[1]
        );
        assert_eq!(rgba8[2], 255);
        assert_eq!(rgba8[3], 255);
    }

    #[test]
    fn downscale_linear_rgba_halves_dimensions() {
        let src = vec![0.5f32; 4 * 4 * 4];
        let dst = downscale_linear_rgba(src, 4, 4, 2);
        assert_eq!((dst.width, dst.height), (2, 2));
        assert_eq!(dst.data.len(), 2 * 2 * 4);
        assert!((dst.data[0] - 0.5).abs() < 1e-5);
    }

    #[test]
    fn match_reference_look_identical_images_is_near_neutral() {
        let img = [128u8, 128, 128, 255].repeat(16);
        let res = match_reference_look(img.clone(), 4, 4, img, 4, 4).expect("match");
        assert!(res["exposure"].abs() < 0.05);
        assert!(res["contrast"].abs() < 0.05);
        assert!(res["temperature"].abs() < 0.05);
    }

    #[test]
    fn match_reference_look_warm_bright_reference_lifts_exposure_and_temp() {
        let target = [60u8, 70, 95, 255].repeat(16);
        let reference = [210u8, 180, 130, 255].repeat(16);
        let res = match_reference_look(target, 4, 4, reference, 4, 4).expect("match");
        assert!(
            res["exposure"] > 0.2,
            "expected positive exposure lift, got {}",
            res["exposure"]
        );
        assert!(
            res["temperature"] > 0.1,
            "expected warm temp shift, got {}",
            res["temperature"]
        );
    }

    #[test]
    fn match_reference_look_rejects_mismatched_buffers() {
        let err = match_reference_look(vec![0; 12], 4, 4, vec![0; 64], 4, 4);
        assert!(err.is_err());
    }

    #[test]
    fn apply_point_colors_moves_only_the_sampled_range() {
        let orange_and_blue = vec![240, 120, 30, 255, 30, 90, 240, 255];
        let pt = ApiPointColor {
            target_h: 0.07,
            target_s: 0.85,
            target_l: 0.53,
            range_h: 0.15,
            range_s: 0.4,
            range_l: 0.4,
            falloff: 0.5,
            shift_h: 0.25,
            shift_s: 0.0,
            shift_l: 0.0,
        };
        let out = apply_point_colors(orange_and_blue.clone(), 2, 1, vec![pt]);
        assert_ne!(&out[0..3], &orange_and_blue[0..3], "orange must shift");
        assert_eq!(
            &out[4..7],
            &orange_and_blue[4..7],
            "blue must stay unchanged"
        );
    }

    #[test]
    fn apply_camera_calibration_shifts_the_shadows() {
        let dark = vec![20, 20, 20, 255];
        let calib = ApiCalibrationParams {
            shadow_tint: 80.0,
            red_hue: 0.0,
            red_sat: 0.0,
            green_hue: 0.0,
            green_sat: 0.0,
            blue_hue: 0.0,
            blue_sat: 0.0,
        };
        let out = apply_camera_calibration(dark.clone(), 1, 1, calib);
        assert_ne!(out, dark);
    }
}
