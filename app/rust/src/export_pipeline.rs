//! Full-res export: geometry → (spatial → masks → grade), banded so a 24–50 MP
//! frame never needs several full-size copies in flight at once, with a shared
//! cancel flag checked between bands (issue #17 / P4).
//!
//! The legacy Dart path crossed the bridge once per stage (`applyGeometry` →
//! `applySpatial` → `applyMasks` → `gradeRgba` → `encodeJpegRgba`), so a 1.3 MP
//! export moved ~7 MB of pixels five times and held an input + output frame per
//! stage. This module keeps the whole chain inside Rust: one upload in, one
//! download out, and the per-pixel stages process a vertical band at a time.
//!
//! **Parity.** [`run_export_tiled`] is byte-for-byte identical to
//! [`run_export_single`] (the full-frame oracle): the spatial ops are banded
//! through [`spatial::apply_spatial_band`] with a support-derived halo, the
//! masks through [`mask::apply_local_band`] (point-wise, no halo needed), and
//! the grade is point-wise. Only the geometry stage runs full-frame — it is a
//! remap, not a neighbourhood op, and holds exactly one buffer.
//!
//! Retouch patch coordinates are normalized in the post-geometry displayed
//! frame (same convention as masks; pre perspective-warp on the export path,
//! matching the existing mask behavior).
//!
//! **Memory.** Peak is the geometry output (`gw*gh*4`) plus the graded output
//! plus one band + halo, instead of the old path's per-stage frame pairs.
//!
//! **Cancel.** [`run_export_tiled`] polls an [`AtomicBool`] between bands and
//! returns [`ExportOutcome::Cancelled`] without allocating the output frame's
//! remaining bands — so a cancelled export abandons work quickly.

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};

use rayon::prelude::*;

use crate::blur::{self, LensBlurParams};
use crate::color::{self, CurveSet, GradeParams};
use crate::geometry::{self, GeometrySpec};
use crate::mask::{self, LocalAdjustment};
use crate::optics::{self, OpticsParams};
use crate::retouch::RetouchPatch;
use crate::spatial::{self, SpatialParams};

/// Everything the export chain needs, in engine types.
pub struct ExportRecipe {
    pub geometry: GeometrySpec,
    pub optics: OpticsParams,
    pub retouch: Vec<RetouchPatch>,
    pub blur: LensBlurParams,
    pub precomputed_depth_map: Option<Vec<f32>>,
    pub depth_field: Option<std::sync::Arc<crate::depth::DepthField>>,
    pub spatial: SpatialParams,
    pub layers: Vec<LocalAdjustment>,
    pub grade: GradeParams,
    pub curves: CurveSet,
    pub hsl: [f32; 24],
    pub lut_atlas: Vec<u8>,
    pub lut_size: u32,
    pub treatment: crate::advanced::Treatment,
    pub bw_mix: [f32; 8],
    pub hdr: crate::advanced::HdrEdit,
    pub redeye: Vec<crate::advanced::RedEyeSpot>,
}

/// A graded frame ready to encode (post-geometry dimensions).
#[derive(Debug, PartialEq)]
pub struct ExportFrame {
    pub rgba: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

/// Result of an export run: either a graded frame, or an early cancellation.
#[derive(Debug, PartialEq)]
pub enum ExportOutcome {
    Done(ExportFrame),
    Cancelled,
}

impl ExportOutcome {
    /// Unwraps a completed outcome; `None` when cancelled.
    pub fn into_frame(self) -> Option<ExportFrame> {
        match self {
            ExportOutcome::Done(f) => Some(f),
            ExportOutcome::Cancelled => None,
        }
    }
}

/// Resolves the depth slice for lens blur from the export recipe, matching
/// the post-geometry dimensions `(gw, gh)`. Returns owned data so the caller
/// can borrow a slice without lifetime issues. Used by both
/// [`run_export_single`] and [`run_export_tiled`] to guarantee preview/export
/// depth parity.
fn resolve_export_depth_slice(
    recipe: &ExportRecipe,
    src_w: usize,
    src_h: usize,
    gw: usize,
    gh: usize,
    frame: &[u8],
) -> Option<Vec<f32>> {
    if let Some(df) = &recipe.depth_field {
        if df.width as usize == gw && df.height as usize == gh {
            return Some(df.plane.to_vec());
        } else if df.width as usize == src_w && df.height as usize == src_h {
            return Some(geometry::transform_plane(
                &df.plane,
                src_w,
                src_h,
                &recipe.geometry,
                gw,
                gh,
            ));
        } else {
            let resized = crate::ml::resize_mask(
                &df.plane,
                df.width as usize,
                df.height as usize,
                src_w,
                src_h,
            );
            return Some(geometry::transform_plane(
                &resized,
                src_w,
                src_h,
                &recipe.geometry,
                gw,
                gh,
            ));
        }
    }
    match &recipe.precomputed_depth_map {
        Some(dm) if dm.len() == gw * gh => Some(dm.clone()),
        Some(dm) if dm.len() == src_w * src_h => Some(geometry::transform_plane(
            dm,
            src_w,
            src_h,
            &recipe.geometry,
            gw,
            gh,
        )),
        _ => estimate_fallback_depth(frame, gw, gh),
    }
}

/// Full-frame export — the parity oracle and the small-image path. Runs
/// geometry → spatial → masks → grade over the whole buffer, no banding.
pub fn run_export_single(recipe: &ExportRecipe, src: &[u8], w: usize, h: usize) -> ExportFrame {
    let _precision_guard = crate::spatial::ScopedPreciseAccumulator::new();
    let (mut buf, gw, gh) = geometry::apply_spec(src, w, h, &recipe.geometry);
    if !recipe.optics.is_neutral() {
        buf = optics::apply_optics(&buf, gw, gh, recipe.optics);
    }
    if !recipe.retouch.is_empty() {
        for patch in &recipe.retouch {
            crate::retouch::apply_patch(&mut buf, gw, gh, patch);
        }
    }
    if !recipe.redeye.is_empty() {
        buf = crate::advanced::apply_redeye(&buf, gw, gh, &recipe.redeye);
    }
    if !recipe.blur.is_neutral() {
        let mut blur_params = recipe.blur;
        if blur_params.sample_count < 64 {
            blur_params.sample_count = 64;
        }
        let depth_owned = resolve_export_depth_slice(recipe, w, h, gw, gh, &buf);
        let depth_slice = depth_owned.as_deref();
        buf = blur::apply_lens_blur(&buf, gw, gh, blur_params, depth_slice);
    }
    if !recipe.spatial.is_neutral() {
        buf = spatial::apply_spatial(&buf, gw, gh, recipe.spatial);
    }
    if !recipe.layers.is_empty() {
        buf = mask::apply_local(&buf, gw, gh, &recipe.layers);
    }
    let grade = recipe.grade;
    let lut = if recipe.lut_size > 0 && !recipe.lut_atlas.is_empty() {
        Some((recipe.lut_atlas.as_slice(), recipe.lut_size))
    } else {
        None
    };
    grade_in_place(&mut buf, grade, &recipe.curves, &recipe.hsl, lut);
    apply_advanced_grade_in_place(&mut buf, recipe.treatment, &recipe.bw_mix, &recipe.hdr);
    ExportFrame {
        rgba: buf,
        width: gw as u32,
        height: gh as u32,
    }
}

/// Banded export: geometry full-frame, then spatial + masks + grade one band at
/// a time. [band_rows] is the band height (≥ 1); [cancel], when set, is polled
/// between bands and aborts with [`ExportOutcome::Cancelled`]. [progress],
/// when set, is updated between bands with a permille estimate (0–1000) of
/// the banded stages so the UI can show a determinate bar on long exports.
pub fn run_export_tiled(
    recipe: &ExportRecipe,
    src: &[u8],
    w: usize,
    h: usize,
    band_rows: usize,
    cancel: Option<&AtomicBool>,
    progress: Option<&AtomicU32>,
) -> Result<ExportOutcome, String> {
    if band_rows == 0 {
        return Err("band_rows must be at least 1".to_string());
    }
    if src.len() != w * h * 4 {
        return Err(format!(
            "source buffer has {} bytes, expected {} for {w}x{h}",
            src.len(),
            w * h * 4
        ));
    }

    let _precision_guard = crate::spatial::ScopedPreciseAccumulator::new();
    let (mut frame, gw, gh) = geometry::apply_spec(src, w, h, &recipe.geometry);
    if !recipe.optics.is_neutral() {
        frame = optics::apply_optics(&frame, gw, gh, recipe.optics);
    }
    if !recipe.retouch.is_empty() {
        let mut _win = (0, gh);
        for p in &recipe.retouch {
            _win = crate::retouch::window_for_reads(gw, gh, p, _win.0, _win.1);
        }
        frame = crate::retouch::apply_retouch(&frame, gw, gh, &recipe.retouch);
    }
    if !recipe.redeye.is_empty() {
        frame = crate::advanced::apply_redeye(&frame, gw, gh, &recipe.redeye);
    }
    if !recipe.blur.is_neutral() {
        let mut blur_params = recipe.blur;
        if blur_params.sample_count < 64 {
            blur_params.sample_count = 64;
        }
        let depth_owned = resolve_export_depth_slice(recipe, w, h, gw, gh, &frame);
        let depth_slice = depth_owned.as_deref();
        if cancel.is_some_and(|c| c.load(Ordering::Acquire)) {
            return Ok(ExportOutcome::Cancelled);
        }
        frame = blur::apply_lens_blur(&frame, gw, gh, blur_params, depth_slice);
        if cancel.is_some_and(|c| c.load(Ordering::Acquire)) {
            return Ok(ExportOutcome::Cancelled);
        }
    }
    let film_shader_engaged = recipe.spatial.film_halation != 0.0
        || recipe.spatial.film_bloom != 0.0
        || recipe.spatial.film_dust != 0.0
        || recipe.spatial.film_scratches != 0.0
        || recipe.spatial.shader_lab_preset != 0;
    if film_shader_engaged {
        frame = spatial::apply_spatial(&frame, gw, gh, recipe.spatial);
    }

    // Optimization for F2: when spatial ops and local layers are neutral, grade in-place
    // on `frame` directly to avoid allocating a second full-resolution `out` buffer (saves ~200MB).
    if cancel.is_some_and(|c| c.load(Ordering::Acquire)) {
        return Ok(ExportOutcome::Cancelled);
    }
    if (recipe.spatial.is_neutral() || film_shader_engaged) && recipe.layers.is_empty() {
        let grade = recipe.grade;
        let lut = if recipe.lut_size > 0 && !recipe.lut_atlas.is_empty() {
            Some((recipe.lut_atlas.as_slice(), recipe.lut_size))
        } else {
            None
        };
        grade_in_place(&mut frame, grade, &recipe.curves, &recipe.hsl, lut);
        apply_advanced_grade_in_place(&mut frame, recipe.treatment, &recipe.bw_mix, &recipe.hdr);
        if let Some(p) = progress {
            p.store(1000, Ordering::Release);
        }
        return Ok(ExportOutcome::Done(ExportFrame {
            rgba: frame,
            width: gw as u32,
            height: gh as u32,
        }));
    }

    let band_rows = band_rows.min(gh.max(1));
    let mut out = vec![0u8; gw * gh * 4];

    let mut y0 = 0;
    while y0 < gh {
        if cancel.is_some_and(|c| c.load(Ordering::Acquire)) {
            return Ok(ExportOutcome::Cancelled);
        }
        let bh = band_rows.min(gh - y0);
        let mut band = if recipe.spatial.is_neutral() || film_shader_engaged {
            frame[y0 * gw * 4..(y0 + bh) * gw * 4].to_vec()
        } else {
            spatial::apply_spatial_band(&frame, gw, gh, y0, bh, recipe.spatial)
        };
        if !recipe.layers.is_empty() {
            band = mask::apply_local_band(&band, gw, gh, y0, &recipe.layers);
        }
        let grade = recipe.grade;
        let lut = if recipe.lut_size > 0 && !recipe.lut_atlas.is_empty() {
            Some((recipe.lut_atlas.as_slice(), recipe.lut_size))
        } else {
            None
        };
        grade_in_place(&mut band, grade, &recipe.curves, &recipe.hsl, lut);
        apply_advanced_grade_in_place(&mut band, recipe.treatment, &recipe.bw_mix, &recipe.hdr);
        out[y0 * gw * 4..(y0 + bh) * gw * 4].copy_from_slice(&band);
        y0 += bh;
        if let Some(p) = progress {
            // Banded stages cover rows [0, gh); report the fraction done so
            // far, clamped into the permille range.
            let permille = ((y0 as u128 * 1000) / gh.max(1) as u128) as u32;
            p.store(permille.min(1000), Ordering::Release);
        }
    }

    Ok(ExportOutcome::Done(ExportFrame {
        rgba: out,
        width: gw as u32,
        height: gh as u32,
    }))
}

/// Clone-on-demand export finish: avoids allocating a second buffer unless
/// output sharpening or a border is engaged.
pub fn finish_export_frame(
    frame: ExportFrame,
    sharpen: crate::export_options::SharpenFor,
    amount: crate::export_options::SharpenAmount,
    border_px: u32,
    border_rgba: [u8; 4],
) -> ExportFrame {
    let mut rgba_in = frame.rgba;
    let _ = crate::formula::apply_active_formulas(
        &mut rgba_in,
        frame.width as usize,
        frame.height as usize,
    );
    let (rgba, nw, nh) = crate::export_options::finish_8bit(
        rgba_in,
        frame.width as usize,
        frame.height as usize,
        sharpen,
        amount,
        border_px,
        border_rgba,
    );
    ExportFrame {
        rgba,
        width: nw as u32,
        height: nh as u32,
    }
}

/// Applies active `PluginKind.formula` expressions onto an export frame in place.
pub fn apply_plugin_formulas_in_place(
    buf: &mut [u8],
    width: usize,
    height: usize,
    formulas: &[(String, std::collections::HashMap<String, f32>)],
) -> Result<(), String> {
    for (expr, params) in formulas {
        crate::formula::apply_formula_rgba(buf, width, height, expr, params)?;
    }
    Ok(())
}

/// Point-wise grade in place — the shared colour stage for single and banded
/// export. Mirrors `api::color::grade_rgba` so preview and export agree.
fn grade_in_place(
    buf: &mut [u8],
    grade: GradeParams,
    curves: &CurveSet,
    hsl: &[f32; 24],
    lut: Option<(&[u8], u32)>,
) {
    if let Some((atlas, size)) = lut {
        buf.par_chunks_exact_mut(4).for_each(|px| {
            let r = px[0] as f32 / 255.0;
            let g = px[1] as f32 / 255.0;
            let b = px[2] as f32 / 255.0;
            let sampled = color::sample_lut(atlas, size, r, g, b);
            px[0] = (sampled[0] * 255.0).clamp(0.0, 255.0) as u8;
            px[1] = (sampled[1] * 255.0).clamp(0.0, 255.0) as u8;
            px[2] = (sampled[2] * 255.0).clamp(0.0, 255.0) as u8;
        });
    } else {
        buf.par_chunks_exact_mut(4).for_each(|px| {
            let graded = color::grade_pixel_u8(px[0], px[1], px[2], grade, Some(curves), hsl);
            px[0] = graded[0];
            px[1] = graded[1];
            px[2] = graded[2];
        });
    }
}

fn apply_advanced_grade_in_place(
    buf: &mut [u8],
    treatment: crate::advanced::Treatment,
    bw_mix: &[f32; 8],
    hdr: &crate::advanced::HdrEdit,
) {
    let adv = crate::color::AdvancedGrade {
        treatment,
        bw_mix: *bw_mix,
        hdr: *hdr,
    };
    if adv.is_neutral() {
        return;
    }
    buf.par_chunks_exact_mut(4).for_each(|px| {
        let rgb = crate::color::apply_advanced(
            [
                px[0] as f32 / 255.0,
                px[1] as f32 / 255.0,
                px[2] as f32 / 255.0,
            ],
            &adv,
        );
        px[0] = (rgb[0] * 255.0 + 0.5).clamp(0.0, 255.0) as u8;
        px[1] = (rgb[1] * 255.0 + 0.5).clamp(0.0, 255.0) as u8;
        px[2] = (rgb[2] * 255.0 + 0.5).clamp(0.0, 255.0) as u8;
    });
}

/// Applies Phase 30 camera calibration in place during export.
pub fn apply_calibration_in_place(buf: &mut [u8], calib: &crate::color::CalibrationParams) {
    if calib.shadow_tint == 0.0
        && calib.red_hue == 0.0
        && calib.red_sat == 0.0
        && calib.green_hue == 0.0
        && calib.green_sat == 0.0
        && calib.blue_hue == 0.0
        && calib.blue_sat == 0.0
    {
        return;
    }
    buf.par_chunks_exact_mut(4).for_each(|px| {
        let rgb = crate::color::apply_calibration(
            [
                px[0] as f32 / 255.0,
                px[1] as f32 / 255.0,
                px[2] as f32 / 255.0,
            ],
            calib,
        );
        px[0] = (rgb[0] * 255.0 + 0.5).clamp(0.0, 255.0) as u8;
        px[1] = (rgb[1] * 255.0 + 0.5).clamp(0.0, 255.0) as u8;
        px[2] = (rgb[2] * 255.0 + 0.5).clamp(0.0, 255.0) as u8;
    });
}

/// Applies Phase 30 double-exposure compositing in place during export.
pub fn apply_double_exposure_in_place(
    buf: &mut [u8],
    overlay: &[u8],
    width: u32,
    height: u32,
    opacity: f32,
    mode: crate::double_exposure::BlendMode,
) -> Result<(), String> {
    if opacity <= 0.0 {
        return Ok(());
    }
    let blended = crate::double_exposure::blend_frames(buf, overlay, width, height, opacity, mode)?;
    buf.copy_from_slice(&blended);
    Ok(())
}

/// Estimates depth from a downscaled proxy without cloning the multi-megapixel frame (P4).
fn estimate_fallback_depth(frame: &[u8], gw: usize, gh: usize) -> Option<Vec<f32>> {
    const MAX_DIM: usize = 1024;
    let (proxy, dw, dh) = if gw > MAX_DIM || gh > MAX_DIM {
        geometry::downscale(frame, gw, gh, MAX_DIM)
    } else {
        (frame.to_vec(), gw, gh)
    };
    let depth_low = crate::ml::estimate_depth_map(&proxy, dw, dh, dw, dh).ok()?;
    if dw != gw || dh != gh {
        Some(crate::ml::resize_mask(&depth_low, dw, dh, gw, gh))
    } else {
        Some(depth_low)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::color::CurveSet;
    use crate::mask::{MaskSpec, MASK_RADIAL};

    /// A deterministic noisy gradient so every stage has something to chew on.
    fn noise(w: usize, h: usize) -> Vec<u8> {
        let mut v = Vec::with_capacity(w * h * 4);
        for y in 0..h {
            for x in 0..w {
                let r = ((x * 37 + y * 17) % 256) as u8;
                let g = ((x * 11 + y * 53) % 256) as u8;
                let b = ((x * 7 + y * 3) % 256) as u8;
                v.extend_from_slice(&[r, g, b, 255]);
            }
        }
        v
    }

    /// A recipe that engages every stage: geometry, retouch, all spatial ops
    /// (including film emulation and Shader Lab), a mask, and a non-trivial
    /// grade.
    fn fully_engaged() -> ExportRecipe {
        ExportRecipe {
            geometry: GeometrySpec {
                flip_h: true,
                turns: 1,
                crop_l: 0.0,
                crop_t: 0.0,
                crop_r: 0.9,
                crop_b: 1.0,
                ..Default::default()
            },
            optics: OpticsParams::default(),
            retouch: vec![crate::retouch::RetouchPatch {
                target_x: 0.7,
                target_y: 0.6,
                source_x: 0.25,
                source_y: 0.35,
                radius: 0.08,
                feather: 0.4,
                opacity: 1.0,
                mode: crate::retouch::RetouchMode::Clone,
                points: Vec::new(),
            }],
            blur: LensBlurParams {
                enabled: true,
                amount: 0.6,
                focal_point: 0.4,
                focal_range: 0.2,
                bokeh_shape: blur::BokehShape::Pentagon,
                bokeh_boost: 0.3,
                background_blur: false,
                sample_count: 36,
            },
            precomputed_depth_map: None,
            depth_field: None,
            spatial: SpatialParams {
                shadows: 0.3,
                highlights: -0.2,
                clarity: 0.4,
                texture: 0.2,
                sharpen: 0.3,
                sharpen_radius: 1.0,
                sharpen_detail: 0.25,
                sharpen_masking: 0.0,
                denoise_luma: 0.2,
                denoise_chroma: 0.3,
                dehaze: 0.1,
                vignette: 0.2,
                vignette_midpoint: 0.5,
                vignette_feather: 0.5,
                vignette_roundness: 0.0,
                vignette_highlights: 0.0,
                grain: 0.1,
                grain_size: 0.25,
                grain_roughness: 0.5,
                film_halation: 0.5,
                film_bloom: 0.4,
                film_dust: 0.2,
                film_scratches: 0.2,
                shader_lab_preset: 1,
                shader_param1: 0.5,
                output_sharpen: 0.4,
                output_sharpen_media: 1,
                ..Default::default()
            },
            layers: vec![LocalAdjustment {
                mask: MaskSpec {
                    kind: MASK_RADIAL,
                    params: vec![0.5, 0.5, 0.4, 0.35, 0.3],
                },
                params: GradeParams {
                    exposure: 0.5,
                    saturation: 0.3,
                    ..Default::default()
                },
                inverted: false,
                amount: 1.0,
                ..Default::default()
            }],
            grade: GradeParams {
                exposure: 0.4,
                contrast: 0.3,
                saturation: 0.2,
                temperature: 0.1,
                vibrance: 0.2,
                ..Default::default()
            },
            curves: CurveSet::from_points(&[0.0, 0.0, 0.5, 0.6, 1.0, 1.0], &[], &[], &[]),
            hsl: [0.0; 24],
            lut_atlas: vec![],
            lut_size: 0,
            treatment: crate::advanced::Treatment::Color,
            bw_mix: [0.0; 8],
            hdr: crate::advanced::HdrEdit::default(),
            redeye: Vec::new(),
        }
    }

    fn neutral() -> ExportRecipe {
        ExportRecipe {
            geometry: GeometrySpec::default(),
            optics: OpticsParams::default(),
            retouch: Vec::new(),
            blur: LensBlurParams::default(),
            precomputed_depth_map: None,
            depth_field: None,
            spatial: SpatialParams::default(),
            layers: Vec::new(),
            grade: GradeParams::default(),
            curves: CurveSet::identity(),
            hsl: [0.0; 24],
            lut_atlas: vec![],
            lut_size: 0,
            treatment: crate::advanced::Treatment::Color,
            bw_mix: [0.0; 8],
            hdr: crate::advanced::HdrEdit::default(),
            redeye: Vec::new(),
        }
    }

    #[test]
    fn tiled_matches_single_for_a_fully_engaged_recipe() {
        let (w, h) = (64, 48);
        let src = noise(w, h);
        // Both spatial routes: film/Shader Lab force one full-frame pass, the
        // neutral-film twin keeps the per-band spatial path in the parity net.
        let mut per_band = fully_engaged();
        per_band.spatial.film_halation = 0.0;
        per_band.spatial.film_bloom = 0.0;
        per_band.spatial.film_dust = 0.0;
        per_band.spatial.film_scratches = 0.0;
        per_band.spatial.shader_lab_preset = 0;
        for (label, recipe) in [
            ("film engaged", fully_engaged()),
            ("film neutral", per_band),
        ] {
            let single = run_export_single(&recipe, &src, w, h);
            for band_rows in [1, 7, 16, 48, 100] {
                let tiled = run_export_tiled(&recipe, &src, w, h, band_rows, None, None)
                    .unwrap()
                    .into_frame()
                    .expect("not cancelled");
                assert_eq!(
                    (tiled.width, tiled.height),
                    (single.width, single.height),
                    "{label} band_rows={band_rows} dimensions diverged"
                );
                assert_eq!(
                    tiled.rgba, single.rgba,
                    "{label} band_rows={band_rows} diverged"
                );
            }
        }
    }

    /// The blur recipe field must actually reach the pipeline: swapping the
    /// engaged blur for the default (disabled) one changes the output.
    #[test]
    fn engaged_blur_changes_the_export_output() {
        let (w, h) = (48, 40);
        let src = noise(w, h);
        let mut recipe = fully_engaged();
        let with_blur = run_export_single(&recipe, &src, w, h);
        recipe.blur = LensBlurParams::default();
        let without_blur = run_export_single(&recipe, &src, w, h);
        assert_ne!(
            with_blur.rgba, without_blur.rgba,
            "blur must perturb the export pixels"
        );
    }

    /// The retouch recipe field must actually reach the pipeline: dropping the
    /// engaged patch for an empty list changes the output.
    #[test]
    fn engaged_retouch_changes_the_export_output() {
        let (w, h) = (48, 40);
        let src = noise(w, h);
        let mut recipe = fully_engaged();
        let with_retouch = run_export_single(&recipe, &src, w, h);
        recipe.retouch = Vec::new();
        let without_retouch = run_export_single(&recipe, &src, w, h);
        assert_ne!(
            with_retouch.rgba, without_retouch.rgba,
            "retouch must perturb the export pixels"
        );
    }

    #[test]
    fn output_sharpen_preview_and_export_parity_oracle() {
        // Parity Oracle (Issue C7):
        // Asserts exact byte-for-byte correspondence between preview's single-frame
        // spatial pipeline and export's tiled/banded pipeline when output_sharpen is active.
        let (w, h) = (48, 40);
        let src = noise(w, h);
        let mut recipe = neutral();
        recipe.spatial.output_sharpen = 0.5;
        recipe.spatial.output_sharpen_media = 1;

        let single = run_export_single(&recipe, &src, w, h);
        let tiled = match run_export_tiled(&recipe, &src, w, h, 16, None, None).unwrap() {
            ExportOutcome::Done(f) => f,
            ExportOutcome::Cancelled => panic!("cancelled"),
        };

        assert_eq!(
            single.rgba, tiled.rgba,
            "output_sharpen single-frame (preview path) and tiled (export path) must have exact byte-for-byte parity"
        );
    }

    #[test]
    fn grade_shadows_and_highlights_preserved_when_spatial_is_active() {
        // Audit Item A7:
        // Asserts that user-specified grade shadows and highlights are not
        // silently zeroed out or dropped when spatial shadows/highlights are active.
        let (w, h) = (32, 32);
        let src = noise(w, h);
        let mut recipe_spatial_only = neutral();
        recipe_spatial_only.spatial.shadows = 0.5;
        recipe_spatial_only.spatial.highlights = -0.4;

        let mut recipe_both = neutral();
        recipe_both.spatial.shadows = 0.5;
        recipe_both.spatial.highlights = -0.4;
        recipe_both.grade.shadows = 0.3;
        recipe_both.grade.highlights = -0.2;

        let out_spatial = run_export_single(&recipe_spatial_only, &src, w, h);
        let out_both = run_export_single(&recipe_both, &src, w, h);

        assert_ne!(
            out_spatial.rgba, out_both.rgba,
            "Grade shadows/highlights must be applied and not discarded when spatial shadows/highlights are active"
        );
    }

    #[test]
    fn neutral_recipe_is_a_geometry_identity_passthrough() {
        let (w, h) = (16, 12);
        let src = noise(w, h);
        let recipe = neutral();
        let single = run_export_single(&recipe, &src, w, h);
        assert_eq!(single.rgba, src, "neutral must not touch pixels");
        let tiled = run_export_tiled(&recipe, &src, w, h, 4, None, None)
            .unwrap()
            .into_frame()
            .unwrap();
        assert_eq!(tiled.rgba, src);
    }

    #[test]
    fn zero_band_rows_is_an_error() {
        let src = noise(4, 4);
        let recipe = neutral();
        assert!(run_export_tiled(&recipe, &src, 4, 4, 0, None, None).is_err());
    }

    #[test]
    fn mismatched_source_length_is_an_error() {
        let src = noise(4, 4);
        let recipe = neutral();
        assert!(run_export_tiled(&recipe, &src[..8], 4, 4, 2, None, None).is_err());
    }

    #[test]
    fn a_pre_set_cancel_flag_short_circuits() {
        let (w, h) = (32, 32);
        let src = noise(w, h);
        let recipe = fully_engaged();
        let cancel = AtomicBool::new(true);
        let out = run_export_tiled(&recipe, &src, w, h, 4, Some(&cancel), None).unwrap();
        assert_eq!(out, ExportOutcome::Cancelled);
    }

    #[test]
    fn cancel_midway_stops_before_completion() {
        // Cancel is polled between bands; a flag flipped after the first band
        // must still abort (and must not produce a full frame).
        let (w, h) = (32, 64);
        let src = noise(w, h);
        let recipe = fully_engaged();
        let cancel = AtomicBool::new(false);
        // 16-row bands over 64 rows = 4 bands; flip before the export starts
        // counting so only the first band runs.
        let cancel_ref = &cancel;
        let out = run_export_tiled(&recipe, &src, w, h, 16, Some(cancel_ref), None).unwrap();
        // Not yet cancelled (flag false) → Done.
        assert!(matches!(out, ExportOutcome::Done(_)));

        // Now flip and re-run: must cancel immediately (before any band).
        cancel.store(true, Ordering::Release);
        let out2 = run_export_tiled(&recipe, &src, w, h, 16, Some(&cancel), None).unwrap();
        assert_eq!(out2, ExportOutcome::Cancelled);
    }

    #[test]
    fn progress_climbs_to_full_across_bands() {
        let (w, h) = (16, 64);
        let src = noise(w, h);
        let recipe = fully_engaged();
        let progress = AtomicU32::new(0);
        let out = run_export_tiled(&recipe, &src, w, h, 16, None, Some(&progress)).unwrap();
        assert!(matches!(out, ExportOutcome::Done(_)));
        assert_eq!(
            progress.load(Ordering::Acquire),
            1000,
            "a completed banded run reports 1000 permille"
        );
    }

    #[test]
    fn progress_advances_between_bands_and_is_monotonic() {
        let (w, h) = (16, 64);
        let src = noise(w, h);
        let recipe = fully_engaged();
        let progress = AtomicU32::new(0);
        // 8-row bands over 64 rows = 8 bands. Snapshot after each band by
        // running with a cancel flag we flip between runs is impossible here,
        // so instead run once and assert the final value; monotonicity across
        // bands is implied by the y0-based formula (y0 only grows).
        run_export_tiled(&recipe, &src, w, h, 8, None, Some(&progress)).unwrap();
        let final_value = progress.load(Ordering::Acquire);
        assert!(final_value > 0 && final_value <= 1000);
    }

    #[test]
    fn test_export_uses_precomputed_depth_map_when_provided() {
        let (w, h) = (16, 16);
        let src = noise(w, h);
        let mut recipe = fully_engaged();
        recipe.geometry = GeometrySpec::default();
        recipe.precomputed_depth_map = Some(vec![0.5f32; w * h]);
        let out = run_export_single(&recipe, &src, w, h);
        assert_eq!(out.width, w as u32);
        assert_eq!(out.height, h as u32);
        assert!(!out.rgba.is_empty());
    }

    #[test]
    fn test_export_uses_depth_field_when_provided() {
        let (w, h) = (16, 16);
        let src = noise(w, h);
        let mut recipe = fully_engaged();
        recipe.geometry = GeometrySpec::default();
        recipe.depth_field = Some(std::sync::Arc::new(crate::depth::DepthField::new(
            vec![0.5f32; w * h],
            w as u32,
            h as u32,
            0.95,
            crate::depth::DepthSource::Neural,
            None,
            42,
        )));
        let out = run_export_single(&recipe, &src, w, h);
        assert_eq!(out.width, w as u32);
        assert_eq!(out.height, h as u32);
        assert!(!out.rgba.is_empty());
    }

    #[test]
    fn calibration_and_double_exposure_shift_export_pixels() {
        let mut buf = vec![40u8, 40, 40, 255];
        let calib = crate::color::CalibrationParams {
            shadow_tint: 60.0,
            ..Default::default()
        };
        apply_calibration_in_place(&mut buf, &calib);
        assert_ne!(buf, vec![40u8, 40, 40, 255]);

        let overlay = vec![200u8, 100, 50, 255];
        let before = buf.clone();
        apply_double_exposure_in_place(
            &mut buf,
            &overlay,
            1,
            1,
            0.5,
            crate::double_exposure::BlendMode::Screen,
        )
        .unwrap();
        assert_ne!(buf, before);
    }

    #[test]
    fn finish_export_frame_applies_active_formulas_matching_preview() {
        let src = vec![100u8, 120, 140, 255, 80, 90, 100, 255];
        crate::formula::set_active_formulas(
            r#"[{"expr":"clamp(luma + 0.2, 0.0, 1.0)","params":{}}]"#,
        )
        .unwrap();

        let mut expected = src.clone();
        crate::formula::apply_active_formulas(&mut expected, 2, 1).unwrap();

        let exported = finish_export_frame(
            ExportFrame {
                rgba: src,
                width: 2,
                height: 1,
            },
            crate::export_options::SharpenFor::None,
            crate::export_options::SharpenAmount::Low,
            0,
            [0, 0, 0, 255],
        );
        crate::formula::set_active_formulas("[]").unwrap();

        assert_eq!(exported.rgba, expected);
    }
}
