//! JPEG encode + full-res export API across the `flutter_rust_bridge` boundary.
//!
//! [`encode_jpeg_rgba`] is the pure encode step (the legacy Dart path grades
//! via `grade_rgba` then calls this). [`export_full`] is the P4 replacement: it
//! runs the whole recipe — geometry → banded spatial → masks → grade → optional
//! downscale → JPEG encode — inside Rust in **one** call, so a 24–50 MP export
//! crosses the bridge once instead of five times and never needs several
//! full-size buffers in flight. A cancel token ([`export_cancel_new`] /
//! [`export_cancel_set`]) lets the UI abort a running export between bands.

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, LazyLock, Mutex, PoisonError};

use crate::api::color::{to_hsl24, ColorParams, CurveParams};
use crate::api::mask::MaskLayer;
use crate::api::retouch::{to_engine_patches, ApiRetouchPatch};
use crate::export;
use crate::export_pipeline::{self, ExportOutcome, ExportRecipe};
use crate::geometry::{self, GeometrySpec};
use crate::optics::OpticsParams;
use crate::spatial::SpatialParams;
use crate::ultrahdr;
use crate::watermark::{MuseumFrameTheme, WatermarkAnchor, WatermarkSpec};

/// Encodes an RGBA8 buffer as a JPEG (alpha dropped). [exif] (a full APP1
/// segment from the source, or empty) is injected to preserve metadata.
pub fn encode_jpeg_rgba(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    quality: u8,
    exif: Vec<u8>,
) -> Result<Vec<u8>, String> {
    crate::validate::validate_rgba(&rgba, width, height)?;
    export::encode_jpeg(&rgba, width, height, quality, &exif)
}

/// Exports raw camera CFA samples into a lossless DNG format with injected XMP sidecar (#79).
pub fn export_raw_dng(raw_bytes: Vec<u8>, xmp: String) -> Result<Vec<u8>, String> {
    crate::raw::export_dng(&raw_bytes, &xmp)
}

/// Exports RGBA8 pixels as an uncompressed 16-bit-per-channel TIFF (#79).
pub fn export_tiff16(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    xmp: String,
) -> Result<Vec<u8>, String> {
    crate::raw::export_tiff16(&rgba, width, height, &xmp)
}

/// Exports scene-linear RGB(A) float pixels as an uncompressed 16-bit-per-channel TIFF (#79).
/// Directly maps scene-linear float [0.0, 1.0] to [0, 65535] without 8-bit clipping.
pub fn export_tiff16_linear(
    linear: Vec<f32>,
    width: u32,
    height: u32,
    xmp: String,
) -> Result<Vec<u8>, String> {
    let pixel_count = (width as usize).saturating_mul(height as usize);
    if pixel_count > 0 && linear.len() == pixel_count * 4 {
        let mut rgb = Vec::with_capacity(pixel_count * 3);
        for px in linear.as_chunks::<4>().0 {
            rgb.push(px[0]);
            rgb.push(px[1]);
            rgb.push(px[2]);
        }
        return crate::raw::export_tiff16_linear(&rgb, width, height, &xmp);
    }
    Err(format!(
        "linear buffer length mismatch: expected {} bytes, got {}",
        pixel_count * 4,
        linear.len()
    ))
}

/// Decodes `bytes` (RAW or JPEG) in scene-linear float, applies the full
/// colour grade in scene-linear space, and exports a genuine 16-bit TIFF.
pub fn export_tiff16_linear_graded(
    bytes: Vec<u8>,
    is_raw: bool,
    params: crate::api::color::ColorParams,
    curves: crate::api::color::CurveParams,
    hsl: Vec<f32>,
    xmp: String,
) -> Result<Vec<u8>, String> {
    use rayon::prelude::*;
    let p = params.to_core();
    let set = curves.to_set();
    let hsl24 = crate::api::color::to_hsl24(&hsl);

    let (width, height, mut rgb_linear) = if is_raw {
        let raw_img = crate::api::raw::get_cached_or_decode_raw(&bytes)?;
        (
            raw_img.width as u32,
            raw_img.height as u32,
            raw_img.data.clone(),
        )
    } else {
        let lin = crate::decode::decode_linear(&bytes)?;
        let mut rgb = Vec::with_capacity(lin.width * lin.height * 3);
        for px in lin.data.as_chunks::<4>().0 {
            rgb.push(px[0]);
            rgb.push(px[1]);
            rgb.push(px[2]);
        }
        (lin.width as u32, lin.height as u32, rgb)
    };

    rgb_linear.par_chunks_exact_mut(3).for_each(|px| {
        let graded = crate::color::grade_pixel_linear(px[0], px[1], px[2], p, Some(&set), &hsl24);
        px[0] = graded[0];
        px[1] = graded[1];
        px[2] = graded[2];
    });

    crate::raw::export_tiff16_linear(&rgb_linear, width, height, &xmp)
}

/// Exports RGBA8 pixels as a lossless PNG (Phase 1 Pro baseline).
pub fn export_png(rgba: Vec<u8>, width: u32, height: u32) -> Result<Vec<u8>, String> {
    crate::export::encode_png(&rgba, width, height)
}

/// Exports RGBA8 pixels into an ISO-BMFF HEIC container (#175).
pub fn export_heic(rgba: Vec<u8>, width: u32, height: u32, quality: u8) -> Result<Vec<u8>, String> {
    crate::validate::validate_rgba(&rgba, width, height)?;
    crate::export::encode_heic(&rgba, width, height, quality)
}

/// Exports RGBA8 pixels into an ISO-BMFF AVIF container (#175).
pub fn export_avif(rgba: Vec<u8>, width: u32, height: u32, quality: u8) -> Result<Vec<u8>, String> {
    crate::validate::validate_rgba(&rgba, width, height)?;
    crate::export::encode_avif(&rgba, width, height, quality)
}

/// One bracketed exposure for HDR merge (#20).
pub struct HdrExposureSpec {
    pub rgba: Vec<u8>,
    pub width: u32,
    pub height: u32,
    /// Exposure value in stops relative to base (0.0). Negative = darker,
    /// positive = brighter.
    pub ev: f32,
}

/// Merges bracketed exposures into an Ultra HDR JPEG (#20).
///
/// Runs the full pipeline: merge exposures into linear HDR radiance,
/// tone-map to SDR, generate ISO 21496-1 gain map, and package as Ultra HDR JPEG.
pub fn export_hdr_merge(
    exposures: Vec<HdrExposureSpec>,
    quality: u8,
    gain_quality: u8,
    headroom_ev: f32,
    exif: Vec<u8>,
) -> Result<Vec<u8>, String> {
    if exposures.is_empty() {
        return Err("at least one exposure required".to_string());
    }

    // Convert Dart-facing specs to Phase 25 merge::hdr::HdrExposure structs
    let exps: Vec<crate::merge::hdr::HdrExposure> = exposures
        .iter()
        .map(|e| crate::merge::hdr::HdrExposure {
            rgba: e.rgba.clone(),
            width: e.width as usize,
            height: e.height as usize,
            ev: e.ev,
        })
        .collect();

    // Merge into linear HDR radiance with Phase 25 saturation-aware deghosting
    let radiance = crate::merge::hdr::merge_with_deghost(&exps)?;

    // Tone map to SDR
    let w = exposures[0].width as usize;
    let h = exposures[0].height as usize;
    let sdr = crate::merge::hdr::tone_map_to_sdr(&radiance, w, h);

    // Encode Ultra HDR JPEG with embedded gain map
    let metadata = ultrahdr::UltraHdrMetadata {
        gain_map_max: headroom_ev.max(0.1),
        ..ultrahdr::UltraHdrMetadata::default()
    };
    let jpeg = ultrahdr::encode_ultra_hdr_jpeg(
        &sdr,
        w,
        h,
        quality,
        gain_quality,
        &exif,
        &metadata,
        Some(&radiance),
    )?;

    Ok(jpeg)
}

/// Merges bracketed exposures into a linear 16-bit DNG using Phase 25 `merge::hdr`.
pub fn export_hdr_dng(exposures: Vec<HdrExposureSpec>) -> Result<Vec<u8>, String> {
    if exposures.is_empty() {
        return Err("at least one exposure required".to_string());
    }
    let exps: Vec<crate::merge::hdr::HdrExposure> = exposures
        .iter()
        .map(|e| crate::merge::hdr::HdrExposure {
            rgba: e.rgba.clone(),
            width: e.width as usize,
            height: e.height as usize,
            ev: e.ev,
        })
        .collect();
    let radiance = crate::merge::hdr::merge_with_deghost(&exps)?;
    let w = exposures[0].width as usize;
    let h = exposures[0].height as usize;
    crate::merge::hdr::write_linear_dng(&radiance, w, h, crate::merge::hdr::DngSamples::Sixteen)
}

/// Everything [`export_full`] bakes, in one bridge struct — geometry, spatial,
/// and the encode knobs. Grade/curves/HSL/layers arrive as their own args so
/// they reuse the existing bridge types.
pub struct ExportSpec {
    // geometry
    pub flip_h: bool,
    pub flip_v: bool,
    /// Quarter-turns clockwise.
    pub turns: u32,
    /// Straighten angle in degrees (0 = off).
    pub angle: f32,
    /// Normalized `[0,1]` crop in the transformed frame.
    pub crop_l: f32,
    pub crop_t: f32,
    pub crop_r: f32,
    pub crop_b: f32,
    pub perspective_x: f32,
    pub perspective_y: f32,
    pub skew_x: f32,
    pub skew_y: f32,
    pub vertical: f32,
    pub horizontal: f32,
    pub aspect: f32,
    pub scale: f32,
    pub offset_x: f32,
    pub offset_y: f32,
    // spatial
    pub shadows: f32,
    pub highlights: f32,
    pub clarity: f32,
    pub texture: f32,
    pub sharpen: f32,
    pub sharpen_radius: f32,
    pub sharpen_detail: f32,
    pub sharpen_masking: f32,
    pub denoise_luma: f32,
    pub denoise_chroma: f32,
    pub ai_denoise: f32,
    pub dehaze: f32,
    pub vignette: f32,
    pub vignette_midpoint: f32,
    pub vignette_feather: f32,
    pub vignette_roundness: f32,
    pub vignette_highlights: f32,
    pub grain: f32,
    pub grain_size: f32,
    pub grain_roughness: f32,
    pub film_halation: f32,
    pub film_halation_radius: f32,
    pub film_halation_threshold: f32,
    pub film_bloom: f32,
    pub film_bloom_radius: f32,
    pub film_bloom_threshold: f32,
    pub film_dust: f32,
    pub film_scratches: f32,
    pub shader_lab_preset: u32,
    pub shader_param1: f32,
    pub shader_param2: f32,
    pub shader_param3: f32,
    // output sharpening
    pub output_sharpen_media: u8,
    pub output_sharpen: f32,
    // optics
    pub remove_chromatic_aberration: bool,
    pub defringe_purple_amount: f32,
    pub defringe_purple_hue_min: f32,
    pub defringe_purple_hue_max: f32,
    pub defringe_green_amount: f32,
    pub defringe_green_hue_min: f32,
    pub defringe_green_hue_max: f32,
    pub profile_corrections: bool,
    pub profile_distortion: f32,
    pub profile_vignetting: f32,
    // depth-aware lens blur (applies after optics, before spatial — the same
    // stage position as the preview bake, so preview == export)
    pub blur_enabled: bool,
    /// Aperture blur amount `0..1`.
    pub blur_amount: f32,
    /// Focal depth plane in sharp focus `0..1`.
    pub blur_focal_point: f32,
    /// Depth-of-field range in sharp focus `0..1`.
    pub blur_focal_range: f32,
    /// Bokeh blade shape index (matches Dart `BokehShape.values`).
    pub blur_bokeh_shape: u8,
    /// Specular highlight boost `0..1`.
    pub blur_bokeh_boost: f32,
    /// When true, applies background-only blur (subject stays sharp).
    pub blur_background_blur: bool,
    /// Bokeh kernel sample count: 12 (interactive scrub), 36 (settle), 64 (export).
    pub blur_sample_count: u8,
    // encode
    pub quality: u8,
    /// Encoder format: "jpeg" | "png" | "tiff" | "psd" | "webp" | "avif" | "jxl" | ...
    /// Defaults to "jpeg". Non-JPEG formats skip EXIF/C2PA/ultra-HDR injection.
    pub format_name: String,
    /// Longest-side cap for the export (0 = full resolution).
    pub max_dim: u32,
    /// Band height for the banded stages (0 = a 256-row default).
    pub band_rows: u32,
    /// Opaque cancel token from [`export_cancel_new`] (0 = no cancellation).
    pub cancel_token: u64,
    /// Target color space: 0 = sRGB, 1 = Display-P3 (wide color gamut).
    pub color_space: u32,
    /// Ultra HDR (ISO 21496-1) gain map generation and packaging.
    pub ultra_hdr: bool,
    /// HDR headroom in EV stops (e.g. 2.0 = 400% brightness boost).
    pub hdr_headroom: f32,
    /// Optional user-imported 3D LUT atlas (RGBA8 trilinear cube atlas).
    pub lut_atlas: Vec<u8>,
    /// Dimension of the 3D LUT cube (e.g. 33 or 65; 0 = no imported LUT).
    pub lut_size: u32,
    /// Treatment index: 0 = color, 1 = black & white.
    pub treatment: u8,
    /// B&W mixer band weights (8 bands, `-1..1`).
    pub bw_mix: Vec<f32>,
    /// HDR headroom in EV stops used by the HDR edit tone mapper.
    pub hdr_max_ev: f32,
    /// HDR edit SDR brightness in stops.
    pub hdr_sdr_brightness: f32,
    /// HDR edit SDR contrast (`-1..1`).
    pub hdr_sdr_contrast: f32,
    /// HDR edit SDR highlights (`-1..1`).
    pub hdr_sdr_highlights: f32,
    /// HDR edit SDR shadows (`-1..1`).
    pub hdr_sdr_shadows: f32,
    /// HDR edit SDR whites (`-1..1`).
    pub hdr_sdr_whites: f32,
    /// HDR edit SDR clarity (`-1..1`).
    pub hdr_sdr_clarity: f32,
    /// Red-eye correction spots (normalized coordinates).
    pub redeye_spots: Vec<RedeyeSpot>,
}

/// A red-eye correction spot in normalized image coordinates.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RedeyeSpot {
    pub x: f32,
    pub y: f32,
    pub radius: f32,
    pub darken: f32,
}

/// The advanced grade (treatment, B&W mixer, HDR edit, red-eye) a recipe
/// carries into the export pipeline.
#[derive(Clone, Debug, PartialEq)]
pub struct AdvancedGrade {
    pub treatment: crate::advanced::Treatment,
    pub bw_mix: [f32; 8],
    pub hdr: crate::advanced::HdrEdit,
    pub redeye: Vec<crate::advanced::RedEyeSpot>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ExportDimensions {
    pub width: u32,
    pub height: u32,
}

#[derive(Clone, Debug)]
pub struct ExportPresetInfo {
    pub id: String,
    pub name: String,
    pub options_json: String,
}

/// Validates a JSON string of `ExportOptions` (rejects unknown keys / invalid ranges).
pub fn export_options_validate(options_json: String) -> Result<(), String> {
    let val: serde_json::Value =
        serde_json::from_str(&options_json).map_err(|e| format!("invalid JSON: {e}"))?;
    crate::export_options::ExportOptions::from_params(&val).map(|_| ())
}

/// Computes output dimensions for `(src_w, src_h)` given `ExportOptions` JSON without encoding.
pub fn export_size(
    src_w: u32,
    src_h: u32,
    options_json: String,
) -> Result<ExportDimensions, String> {
    let val: serde_json::Value =
        serde_json::from_str(&options_json).map_err(|e| format!("invalid JSON: {e}"))?;
    let opts = crate::export_options::ExportOptions::from_params(&val)?;
    let (w, h) = opts.resize.apply(src_w as f64, src_h as f64);
    Ok(ExportDimensions {
        width: w,
        height: h,
    })
}

/// Returns built-in export presets.
pub fn export_builtin_presets() -> Vec<ExportPresetInfo> {
    crate::export_options::ExportOptions::builtin_presets()
        .into_iter()
        .map(|p| ExportPresetInfo {
            id: p.id,
            name: p.name,
            options_json: serde_json::to_string(&p.options).unwrap_or_else(|_| "{}".to_string()),
        })
        .collect()
}

/// Encodes a pre-rendered RGBA8 buffer according to an `ExportOptions` JSON
/// contract: resize, output sharpening, metadata policy, and optional `limit_kb`
/// binary quality search for JPEG.
pub fn export_with_options(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    options_json: String,
    exif: Vec<u8>,
) -> Result<ExportBytes, String> {
    crate::validate::validate_rgba(&rgba, width, height)?;
    let val: serde_json::Value =
        serde_json::from_str(&options_json).map_err(|e| format!("invalid JSON: {e}"))?;
    let opts = crate::export_options::ExportOptions::from_params(&val)?;
    if !opts.format.is_rendered() {
        return Err(format!(
            "format '{:?}' requires the original source file",
            opts.format
        ));
    }
    let (tw, th) = opts.resize.apply(width as f64, height as f64);
    let (buf, rw, rh) = if (tw, th) != (width, height) && tw > 0 && th > 0 {
        let long_edge = tw.max(th) as usize;
        let (d, dw, dh) =
            crate::geometry::downscale(&rgba, width as usize, height as usize, long_edge);
        (d, dw as u32, dh as u32)
    } else {
        (rgba, width, height)
    };
    let finished = crate::export_pipeline::finish_export_frame(
        crate::export_pipeline::ExportFrame {
            rgba: buf,
            width: rw,
            height: rh,
        },
        opts.sharpen,
        opts.sharpen_amount,
        0,
        [0, 0, 0, 255],
    );
    let (buf, rw, rh) = (finished.rgba, finished.width, finished.height);
    let filtered_exif = opts.metadata.filter_exif(&exif);
    let bytes = if opts.format == crate::export_options::ExportFormat::Jpeg {
        if let Some(kb) = opts.limit_kb.filter(|&k| k > 0) {
            crate::export::encode_jpeg_with_limit(
                &buf,
                rw,
                rh,
                (kb as usize) * 1024,
                opts.quality,
                &filtered_exif,
            )?
        } else {
            crate::export::encode_jpeg(&buf, rw, rh, opts.quality, &filtered_exif)?
        }
    } else {
        opts.format.encode_rgba(&buf, rw, rh, opts.quality)?
    };
    Ok(ExportBytes {
        cancelled: false,
        bytes,
        mime: opts.format.mime_type().to_string(),
    })
}

/// Finishes and encodes an RGBA8 buffer in [format_name] (jpeg, png, tiff, psd, webp, avif, jxl, rendereddng).
#[allow(clippy::too_many_arguments)]
pub fn export_encode_format(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    format_name: String,
    quality: u8,
    sharpen_for: u8,
    sharpen_amount: u8,
    border_px: u32,
    border_rgba: Vec<u8>,
) -> Result<Vec<u8>, String> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return Err("invalid rgba dimensions".to_string());
    }
    let fmt = crate::export_options::ExportFormat::parse(&format_name)
        .ok_or_else(|| format!("unknown export format: {format_name}"))?;
    let sf = match sharpen_for {
        1 => crate::export_options::SharpenFor::Screen,
        2 => crate::export_options::SharpenFor::Matte,
        3 => crate::export_options::SharpenFor::Glossy,
        _ => crate::export_options::SharpenFor::None,
    };
    let sa = match sharpen_amount {
        0 => crate::export_options::SharpenAmount::Low,
        2 => crate::export_options::SharpenAmount::High,
        _ => crate::export_options::SharpenAmount::Standard,
    };
    let b_rgba = if border_rgba.len() >= 4 {
        [
            border_rgba[0],
            border_rgba[1],
            border_rgba[2],
            border_rgba[3],
        ]
    } else {
        [255, 255, 255, 255]
    };
    let finished = export_pipeline::finish_export_frame(
        export_pipeline::ExportFrame {
            rgba,
            width,
            height,
        },
        sf,
        sa,
        border_px,
        b_rgba,
    );
    fmt.encode_rgba(&finished.rgba, finished.width, finished.height, quality)
}

impl ExportSpec {
    /// Maps the flat blur fields onto the engine's [`crate::blur::LensBlurParams`].
    pub fn blur_params(&self) -> crate::blur::LensBlurParams {
        crate::blur::LensBlurParams::from_fields(
            self.blur_enabled,
            self.blur_amount,
            self.blur_focal_point,
            self.blur_focal_range,
            self.blur_bokeh_shape,
            self.blur_bokeh_boost,
            self.blur_background_blur,
            self.blur_sample_count.into(),
        )
    }

    /// Maps the flat optics fields onto the engine's [`OpticsParams`], with the
    /// profile scales forwarded verbatim (1.0 = authored-profile neutral).
    pub(crate) fn optics_params(&self) -> OpticsParams {
        OpticsParams {
            remove_chromatic_aberration: self.remove_chromatic_aberration,
            defringe_purple_amount: self.defringe_purple_amount,
            defringe_purple_hue_min: self.defringe_purple_hue_min,
            defringe_purple_hue_max: self.defringe_purple_hue_max,
            defringe_green_amount: self.defringe_green_amount,
            defringe_green_hue_min: self.defringe_green_hue_min,
            defringe_green_hue_max: self.defringe_green_hue_max,
            profile_corrections: self.profile_corrections,
            profile_distortion: self.profile_distortion,
            profile_vignetting: self.profile_vignetting,
        }
    }

    /// Maps the flat advanced fields onto the engine's treatment, B&W mixer,
    /// HDR edit, and red-eye spot types.
    pub fn advanced_grade(&self) -> AdvancedGrade {
        let mut bw_mix = [0.0f32; 8];
        for (i, slot) in bw_mix.iter_mut().enumerate() {
            *slot = self.bw_mix.get(i).copied().unwrap_or(0.0);
        }
        AdvancedGrade {
            treatment: if self.treatment == 1 {
                crate::advanced::Treatment::Bw
            } else {
                crate::advanced::Treatment::Color
            },
            bw_mix,
            hdr: crate::advanced::HdrEdit {
                max_ev: self.hdr_max_ev,
                sdr_brightness: self.hdr_sdr_brightness,
                sdr_contrast: self.hdr_sdr_contrast,
                sdr_highlights: self.hdr_sdr_highlights,
                sdr_shadows: self.hdr_sdr_shadows,
                sdr_whites: self.hdr_sdr_whites,
                sdr_clarity: self.hdr_sdr_clarity,
            },
            redeye: self
                .redeye_spots
                .iter()
                .map(|s| crate::advanced::RedEyeSpot {
                    x: s.x,
                    y: s.y,
                    radius: s.radius,
                    darken: s.darken,
                })
                .collect(),
        }
    }
}

/// The result of [`export_full`]: JPEG bytes, or a flag when the export was
/// cancelled before it finished encoding.
#[derive(Debug)]
pub struct ExportResult {
    /// True when a cancel token fired — [jpeg] is then empty.
    pub cancelled: bool,
    pub jpeg: Vec<u8>,
}

/// Format-parameterized export result returned by [`export_full_encoded`].
#[derive(Debug)]
pub struct ExportBytes {
    pub cancelled: bool,
    pub bytes: Vec<u8>,
    pub mime: String,
}

/// Specifications for watermark, signature, museum frame, tiled proof, and FOSS badge.
#[derive(Debug, Clone)]
pub struct ExportBrandingSpec {
    pub enable_museum_frame: bool,
    /// 0 = StudioWhite, 1 = MatteDark, 2 = WarmGallery
    pub frame_theme: u8,
    pub exif_line1: String,
    pub exif_line2: String,
    pub enable_signature: bool,
    pub signature_text: String,
    /// 0..8 corresponding to 9-point grid
    pub signature_anchor: u8,
    pub signature_opacity: f32,
    pub signature_size_pct: f32,
    pub signature_inset_pct: f32,
    pub signature_color: u32,
    pub signature_drop_shadow: bool,
    pub enable_logo: bool,
    pub logo_bytes: Vec<u8>,
    pub logo_anchor: u8,
    pub logo_opacity: f32,
    pub logo_scale_pct: f32,
    pub logo_inset_pct: f32,
    pub enable_tiled_watermark: bool,
    pub tiled_text: String,
    pub tiled_opacity: f32,
    pub tiled_size_pct: f32,
    pub tiled_spacing_pct: f32,
    pub enable_foss_badge: bool,
}

impl Default for ExportBrandingSpec {
    fn default() -> Self {
        Self {
            enable_museum_frame: false,
            frame_theme: 0,
            exif_line1: String::new(),
            exif_line2: String::new(),
            enable_signature: false,
            signature_text: String::new(),
            signature_anchor: 8,
            signature_opacity: 0.8,
            signature_size_pct: 2.5,
            signature_inset_pct: 3.0,
            signature_color: 0,
            signature_drop_shadow: true,
            enable_logo: false,
            logo_bytes: Vec::new(),
            logo_anchor: 8,
            logo_opacity: 0.8,
            logo_scale_pct: 10.0,
            logo_inset_pct: 3.0,
            enable_tiled_watermark: false,
            tiled_text: String::new(),
            tiled_opacity: 0.25,
            tiled_size_pct: 3.0,
            tiled_spacing_pct: 30.0,
            enable_foss_badge: false,
        }
    }
}

impl ExportBrandingSpec {
    pub fn to_core(&self) -> WatermarkSpec {
        let theme = match self.frame_theme {
            1 => MuseumFrameTheme::MatteDark,
            2 => MuseumFrameTheme::WarmGallery,
            _ => MuseumFrameTheme::StudioWhite,
        };
        let anchor_from_u8 = |val: u8| match val {
            0 => WatermarkAnchor::TopLeft,
            1 => WatermarkAnchor::TopCenter,
            2 => WatermarkAnchor::TopRight,
            3 => WatermarkAnchor::CenterLeft,
            4 => WatermarkAnchor::Center,
            5 => WatermarkAnchor::CenterRight,
            6 => WatermarkAnchor::BottomLeft,
            7 => WatermarkAnchor::BottomCenter,
            _ => WatermarkAnchor::BottomRight,
        };
        WatermarkSpec {
            enable_museum_frame: self.enable_museum_frame,
            frame_theme: theme,
            exif_line1: self.exif_line1.clone(),
            exif_line2: self.exif_line2.clone(),
            enable_signature: self.enable_signature,
            signature_text: self.signature_text.clone(),
            signature_anchor: anchor_from_u8(self.signature_anchor),
            signature_opacity: self.signature_opacity,
            signature_size_pct: self.signature_size_pct,
            signature_inset_pct: self.signature_inset_pct,
            signature_color: self.signature_color,
            signature_drop_shadow: self.signature_drop_shadow,
            enable_logo: self.enable_logo,
            logo_bytes: self.logo_bytes.clone(),
            logo_anchor: anchor_from_u8(self.logo_anchor),
            logo_opacity: self.logo_opacity,
            logo_scale_pct: self.logo_scale_pct,
            logo_inset_pct: self.logo_inset_pct,
            enable_tiled_watermark: self.enable_tiled_watermark,
            tiled_text: self.tiled_text.clone(),
            tiled_opacity: self.tiled_opacity,
            tiled_size_pct: self.tiled_size_pct,
            tiled_spacing_pct: self.tiled_spacing_pct,
            enable_foss_badge: self.enable_foss_badge,
        }
    }
}

/// Specifications for C2PA cryptographic provenance signing.
#[derive(Debug, Clone, Default)]
pub struct C2paExportSpec {
    pub enable_c2pa: bool,
    pub device_private_key: Vec<u8>,
    pub recipe_json: String,
    pub exif_summary: String,
}

/// Branded RGBA frame result for live mini-preview rendering.
#[derive(Debug)]
pub struct BrandedFrame {
    pub rgba: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

// --- cancel tokens ---------------------------------------------------------
//
// Same handle-store pattern as the preview module: Dart keeps an opaque `u64`
// and the `Arc<AtomicBool>` lives in Rust, so the export worker thread and the
// UI thread (which calls `export_cancel_set`) share it without a lock across
// pixel math — the flag is only ever polled between bands. Each token also
// carries a progress cell (permille 0–1000) the worker updates between bands
// and the UI polls via `export_progress_get` for a determinate bar.

const MAX_CANCEL_TOKENS: usize = 256;

struct CancelStore {
    /// Starts at 1: token 0 is reserved as the "no cancellation" sentinel.
    next: u64,
    tokens: HashMap<u64, (Arc<AtomicBool>, Arc<AtomicU32>)>,
}

static CANCELS: LazyLock<Mutex<CancelStore>> = LazyLock::new(|| {
    Mutex::new(CancelStore {
        next: 1,
        tokens: HashMap::new(),
    })
});

fn lock_cancels() -> std::sync::MutexGuard<'static, CancelStore> {
    CANCELS.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Creates a cancel token. Pass it to [`export_full`], call
/// [`export_cancel_set`] from the UI to abort, then [`export_cancel_drop`].
///
/// Limits in-flight tokens to [`MAX_CANCEL_TOKENS`] with oldest-first eviction
/// to prevent unbounded memory growth from forgotten or leaked tokens.
pub fn export_cancel_new() -> u64 {
    let mut store = lock_cancels();
    if store.tokens.len() >= MAX_CANCEL_TOKENS {
        if let Some(&oldest) = store.tokens.keys().min() {
            store.tokens.remove(&oldest);
        }
    }
    let id = store.next;
    store.next += 1;
    store.tokens.insert(
        id,
        (
            Arc::new(AtomicBool::new(false)),
            Arc::new(AtomicU32::new(0)),
        ),
    );
    id
}

/// Signals the export bound to [token] to abort at its next band boundary.
/// Safe on unknown tokens (a race with [`export_cancel_drop`] is benign).
pub fn export_cancel_set(token: u64) {
    let flag = { lock_cancels().tokens.get(&token).map(|(f, _)| f.clone()) };
    if let Some(f) = flag {
        f.store(true, Ordering::Release);
    }
}

/// Drops [token]. Double-drop and unknown tokens are ignored.
pub fn export_cancel_drop(token: u64) {
    lock_cancels().tokens.remove(&token);
}

/// Reads the progress cell bound to [token] in permille (0–1000). Token 0 and
/// unknown/dropped tokens report 0 — the UI treats that as "no data yet".
pub fn export_progress_get(token: u64) -> u32 {
    let cell = { lock_cancels().tokens.get(&token).map(|(_, p)| p.clone()) };
    match cell {
        Some(p) => p.load(Ordering::Acquire),
        None => 0,
    }
}

/// Resolves [token] to its shared cancel flag and progress cell (or `None`
/// for token 0 / unknown).
fn cancel_flag(token: u64) -> Option<(Arc<AtomicBool>, Arc<AtomicU32>)> {
    if token == 0 {
        return None;
    }
    lock_cancels().tokens.get(&token).cloned()
}

// --- full export -----------------------------------------------------------

/// Runs the whole export recipe in Rust in one call and returns the JPEG.
///
/// The geometry stage runs full-frame; spatial + masks + grade run one band at a
/// time (bounded memory, seamless — see `export_pipeline`). [spec.cancel_token]
/// is polled between bands, so a cancelled export returns
/// `ExportResult { cancelled: true, .. }` without finishing.
/// Renders a live mini-preview of the branding (museum frame, signature, logo, badge)
/// on an RGBA buffer.
pub fn render_branding_preview(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    branding: ExportBrandingSpec,
) -> Result<BrandedFrame, String> {
    let core_spec = branding.to_core();
    let (out_rgba, out_w, out_h) =
        crate::watermark::process_branding_pipeline(&rgba, width, height, &core_spec);
    Ok(BrandedFrame {
        rgba: out_rgba,
        width: out_w,
        height: out_h,
    })
}

/// Runs the complete export recipe in Rust, applies optional branding (Museum Frame,
/// Photographer Signature, FOSS Badge), encodes JPEG, and embeds C2PA Content Credentials.
#[allow(clippy::too_many_arguments)]
pub fn export_full_with_branding(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    spec: ExportSpec,
    layers: Vec<MaskLayer>,
    retouch_patches: Vec<ApiRetouchPatch>,
    params: ColorParams,
    curves: CurveParams,
    hsl: Vec<f32>,
    exif: Vec<u8>,
    branding: ExportBrandingSpec,
    c2pa: C2paExportSpec,
) -> Result<ExportResult, String> {
    crate::validate::validate_rgba(&rgba, width, height)?;
    export_full_with_branding_inner(
        &rgba,
        width,
        height,
        spec,
        layers,
        retouch_patches,
        params,
        curves,
        hsl,
        exif,
        branding,
        c2pa,
        None,
        None,
        None,
    )
}

/// Renders the full non-destructive edit pipeline once and encodes to [format]
/// (`png`, `tiff`, `tiff16`, `heic`, `avif`, `psd`, `webp`, `jxl`, `jpeg`, `rendereddng`).
/// Refuses `dng` and `original` because they require the original source file.
#[allow(clippy::too_many_arguments)]
pub fn export_full_encoded(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    mut spec: ExportSpec,
    layers: Vec<MaskLayer>,
    retouch_patches: Vec<ApiRetouchPatch>,
    params: ColorParams,
    curves: CurveParams,
    hsl: Vec<f32>,
    exif: Vec<u8>,
    branding: ExportBrandingSpec,
    c2pa: C2paExportSpec,
    format: String,
    quality: u8,
) -> Result<ExportBytes, String> {
    crate::validate::validate_rgba(&rgba, width, height)?;
    let fmt = crate::export_options::ExportFormat::parse(&format)
        .ok_or_else(|| format!("unknown export format: {format}"))?;
    if !fmt.is_rendered() {
        return Err(format!(
            "format '{format}' requires the original source file, not rendered RGBA pixels"
        ));
    }
    spec.format_name = format;
    spec.quality = quality;
    let res = export_full_with_branding_inner(
        &rgba,
        width,
        height,
        spec,
        layers,
        retouch_patches,
        params,
        curves,
        hsl,
        exif,
        branding,
        c2pa,
        None,
        None,
        None,
    )?;
    Ok(ExportBytes {
        cancelled: res.cancelled,
        bytes: res.jpeg,
        mime: fmt.mime_type().to_string(),
    })
}

/// Runs the complete export recipe using image memory already resident in Rust
/// under [handle], avoiding bridge serialization of multi-megapixel RGBA buffers (P1).
/// Also automatically reuses any cached depth map associated with the handle (P4).
#[allow(clippy::too_many_arguments)]
pub fn export_full_from_handle(
    handle: u64,
    spec: ExportSpec,
    layers: Vec<MaskLayer>,
    retouch_patches: Vec<ApiRetouchPatch>,
    params: ColorParams,
    curves: CurveParams,
    hsl: Vec<f32>,
    exif: Vec<u8>,
    branding: ExportBrandingSpec,
    c2pa: C2paExportSpec,
) -> Result<ExportResult, String> {
    let (source, width, height, cached_depth) = crate::preview::get_source_shared(handle)?;
    let depth_field = crate::preview::get_resident_depth_field(handle);
    let depth_map = if cached_depth.is_some() {
        cached_depth
    } else if depth_field.is_none() && !spec.blur_params().is_neutral() {
        crate::preview::ensure_depth_map(handle)
            .ok()
            .map(|d| d.data.to_vec())
    } else {
        None
    };
    let double_exposure = crate::preview::get_double_exposure(handle);
    export_full_with_branding_inner(
        &source,
        width,
        height,
        spec,
        layers,
        retouch_patches,
        params,
        curves,
        hsl,
        exif,
        branding,
        c2pa,
        depth_map,
        depth_field,
        double_exposure,
    )
}

#[allow(clippy::too_many_arguments)]
fn export_full_with_branding_inner(
    rgba: &[u8],
    width: u32,
    height: u32,
    spec: ExportSpec,
    layers: Vec<MaskLayer>,
    retouch_patches: Vec<ApiRetouchPatch>,
    params: ColorParams,
    curves: CurveParams,
    hsl: Vec<f32>,
    exif: Vec<u8>,
    branding: ExportBrandingSpec,
    c2pa: C2paExportSpec,
    precomputed_depth: Option<Vec<f32>>,
    depth_field: Option<std::sync::Arc<crate::depth::DepthField>>,
    double_exposure: Option<crate::preview::DoubleExposureState>,
) -> Result<ExportResult, String> {
    let (w, h) = (width as usize, height as usize);

    let advanced = spec.advanced_grade();
    let recipe = ExportRecipe {
        geometry: GeometrySpec {
            flip_h: spec.flip_h,
            flip_v: spec.flip_v,
            turns: spec.turns,
            angle: spec.angle,
            crop_l: spec.crop_l,
            crop_t: spec.crop_t,
            crop_r: spec.crop_r,
            crop_b: spec.crop_b,
            perspective_x: spec.perspective_x,
            perspective_y: spec.perspective_y,
            skew_x: spec.skew_x,
            skew_y: spec.skew_y,
            vertical: spec.vertical,
            horizontal: spec.horizontal,
            aspect: spec.aspect,
            scale: spec.scale,
            offset_x: spec.offset_x,
            offset_y: spec.offset_y,
        },
        optics: spec.optics_params(),
        retouch: to_engine_patches(&retouch_patches),
        blur: spec.blur_params(),
        precomputed_depth_map: precomputed_depth,
        depth_field,
        spatial: SpatialParams {
            shadows: spec.shadows,
            highlights: spec.highlights,
            clarity: spec.clarity,
            texture: spec.texture,
            sharpen: spec.sharpen,
            sharpen_radius: spec.sharpen_radius,
            sharpen_detail: spec.sharpen_detail,
            sharpen_masking: spec.sharpen_masking,
            denoise_luma: spec.denoise_luma,
            denoise_chroma: spec.denoise_chroma,
            ai_denoise: spec.ai_denoise,
            dehaze: spec.dehaze,
            vignette: spec.vignette,
            vignette_midpoint: spec.vignette_midpoint,
            vignette_feather: spec.vignette_feather,
            vignette_roundness: spec.vignette_roundness,
            vignette_highlights: spec.vignette_highlights,
            grain: spec.grain,
            grain_size: spec.grain_size,
            grain_roughness: spec.grain_roughness,
            film_halation: spec.film_halation,
            film_halation_radius: spec.film_halation_radius,
            film_halation_threshold: spec.film_halation_threshold,
            film_bloom: spec.film_bloom,
            film_bloom_radius: spec.film_bloom_radius,
            film_bloom_threshold: spec.film_bloom_threshold,
            film_dust: spec.film_dust,
            film_scratches: spec.film_scratches,
            shader_lab_preset: spec.shader_lab_preset,
            shader_param1: spec.shader_param1,
            shader_param2: spec.shader_param2,
            shader_param3: spec.shader_param3,
            output_sharpen_media: spec.output_sharpen_media,
            output_sharpen: spec.output_sharpen,
        },
        layers: layers.iter().map(MaskLayer::to_core).collect(),
        grade: params.to_core(),
        curves: curves.to_set(),
        hsl: to_hsl24(&hsl),
        lut_atlas: spec.lut_atlas.clone(),
        lut_size: spec.lut_size,
        treatment: advanced.treatment,
        bw_mix: advanced.bw_mix,
        hdr: advanced.hdr,
        redeye: advanced.redeye,
    };

    let token_parts = cancel_flag(spec.cancel_token);
    let cancel = token_parts.as_ref().map(|(f, _)| f.clone());
    let progress = token_parts.as_ref().map(|(_, p)| p.clone());
    let band_rows = if spec.band_rows == 0 {
        // For huge images (>50 MP), reduce band size to 128 rows to bound resident memory and prevent mobile OOM (F2).
        if w * h > 50_000_000 {
            128
        } else {
            256
        }
    } else {
        spec.band_rows as usize
    };

    let outcome = export_pipeline::run_export_tiled(
        &recipe,
        rgba,
        w,
        h,
        band_rows,
        cancel.as_deref(),
        progress.as_deref(),
    )?;

    let mut frame = match outcome {
        ExportOutcome::Cancelled => {
            return Ok(ExportResult {
                cancelled: true,
                jpeg: Vec::new(),
            })
        }
        ExportOutcome::Done(f) => f,
    };

    if let Some(de) = double_exposure {
        crate::double_exposure::blend_transformed_overlay(
            &mut frame.rgba,
            frame.width,
            frame.height,
            &de.overlay_rgba,
            de.overlay_w,
            de.overlay_h,
            de.opacity,
            crate::double_exposure::BlendMode::from_index(de.blend_mode),
            de.scale,
            de.offset_x,
            de.offset_y,
        )?;
    }

    // Optional longest-side downscale (matches the legacy Dart `exportJpeg`).
    let (rgba, out_w, out_h) = if spec.max_dim > 0 {
        let (d, dw, dh) = geometry::downscale(
            &frame.rgba,
            frame.width as usize,
            frame.height as usize,
            spec.max_dim as usize,
        );
        (d, dw as u32, dh as u32)
    } else {
        (frame.rgba, frame.width, frame.height)
    };

    // Process custom branding & watermarking (Museum Frame, Signature, FOSS Badge)
    let core_branding = branding.to_core();
    let (mut branded_rgba, final_w, final_h) =
        crate::watermark::process_branding_pipeline(&rgba, out_w, out_h, &core_branding);

    let is_p3 = spec.color_space == 1;
    if is_p3 {
        branded_rgba = crate::icc::srgb_to_p3(&branded_rgba, final_w as usize, final_h as usize);
    }

    let fmt = crate::export_options::ExportFormat::parse(&spec.format_name)
        .ok_or_else(|| format!("unknown export format: {}", spec.format_name))?;

    let encoded: Vec<u8> = if fmt == crate::export_options::ExportFormat::Jpeg {
        let mut jpeg = if spec.ultra_hdr {
            let meta = crate::ultrahdr::UltraHdrMetadata {
                gain_map_max: if spec.hdr_headroom > 0.0 {
                    spec.hdr_headroom
                } else {
                    2.0
                },
                ..Default::default()
            };
            crate::ultrahdr::encode_ultra_hdr_jpeg(
                &branded_rgba,
                final_w as usize,
                final_h as usize,
                spec.quality,
                85,
                &exif,
                &meta,
                None,
            )?
        } else {
            export::encode_jpeg(&branded_rgba, final_w, final_h, spec.quality, &exif)?
        };

        if is_p3 {
            let p3_seg = crate::icc::make_p3_app2_segment();
            jpeg = crate::exif::inject_app1(jpeg, &p3_seg);
        }

        // If C2PA is requested, sign claims and inject JUMBF APP11
        if c2pa.enable_c2pa {
            let (mut priv_key, key_id) = if !c2pa.device_private_key.is_empty() {
                crate::c2pa::generate_device_key(&c2pa.device_private_key)
            } else if let Some(ks_seed) = crate::c2pa::get_key_from_keystore(&c2pa.exif_summary) {
                (ks_seed.to_vec(), c2pa.exif_summary.clone())
            } else {
                (Vec::new(), String::new())
            };

            if !priv_key.is_empty() {
                let pixel_hash_hex = crate::sha256::sha256_hex(&branded_rgba);
                let recipe_hash = crate::sha256::sha256_hex(c2pa.recipe_json.as_bytes());
                let pk_hex = crate::c2pa::public_key_hex_from_seed(&priv_key);

                let actions = ["c2pa.opened", "c2pa.color_adjustments"];
                let claim = crate::c2pa::build_c2pa_claim(
                    &pixel_hash_hex,
                    None,
                    &actions,
                    &c2pa.exif_summary,
                    &recipe_hash,
                    &key_id,
                    &pk_hex,
                );
                let sig_hex = crate::c2pa::sign_c2pa_claim(&claim, &priv_key);
                let manifest =
                    crate::c2pa::create_c2pa_manifest(&claim, &sig_hex, &key_id, &pk_hex);
                jpeg = crate::c2pa::inject_c2pa_app11(jpeg, &manifest);

                // Zeroize private key material immediately after signing pass
                priv_key.fill(0);
                std::sync::atomic::compiler_fence(std::sync::atomic::Ordering::SeqCst);
            }

            // Scrub bridge-passed private key buffer in-place
            let mut dev_key = c2pa.device_private_key;
            dev_key.fill(0);
            std::sync::atomic::compiler_fence(std::sync::atomic::Ordering::SeqCst);
        }

        jpeg
    } else {
        // Non-JPEG formats skip EXIF / ultra-HDR / C2PA injection; they carry
        // only the branded, graded RGBA pixels encoded in the chosen format.
        fmt.encode_rgba(&branded_rgba, final_w, final_h, spec.quality)?
    };

    // Encode is the last stage; report a finished export as 1000 permille.
    if let Some(p) = progress {
        p.store(1000, Ordering::Release);
    }
    Ok(ExportResult {
        cancelled: false,
        jpeg: encoded,
    })
}

/// Runs the whole export recipe in Rust in one call and returns the JPEG.
///
/// The geometry stage runs full-frame; spatial + masks + grade run one band at a
/// time (bounded memory, seamless — see `export_pipeline`). [spec.cancel_token]
/// is polled between bands, so a cancelled export returns
/// `ExportResult { cancelled: true, .. }` without finishing.
#[allow(clippy::too_many_arguments)]
pub fn export_full(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    spec: ExportSpec,
    layers: Vec<MaskLayer>,
    retouch_patches: Vec<ApiRetouchPatch>,
    params: ColorParams,
    curves: CurveParams,
    hsl: Vec<f32>,
    exif: Vec<u8>,
) -> Result<ExportResult, String> {
    export_full_with_branding(
        rgba,
        width,
        height,
        spec,
        layers,
        retouch_patches,
        params,
        curves,
        hsl,
        exif,
        ExportBrandingSpec::default(),
        C2paExportSpec::default(),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::api::color::ColorParams;
    use crate::decode;

    fn solid(width: u32, height: u32, r: u8, g: u8, b: u8) -> Vec<u8> {
        let mut v = Vec::with_capacity(width as usize * height as usize * 4);
        for _ in 0..width * height {
            v.extend_from_slice(&[r, g, b, 255]);
        }
        v
    }

    fn spec() -> ExportSpec {
        ExportSpec {
            format_name: "jpeg".to_string(),
            flip_h: false,
            flip_v: false,
            turns: 0,
            angle: 0.0,
            crop_l: 0.0,
            crop_t: 0.0,
            crop_r: 1.0,
            crop_b: 1.0,
            perspective_x: 0.0,
            perspective_y: 0.0,
            skew_x: 0.0,
            skew_y: 0.0,
            vertical: 0.0,
            horizontal: 0.0,
            aspect: 0.0,
            scale: 1.0,
            offset_x: 0.0,
            offset_y: 0.0,
            shadows: 0.0,
            highlights: 0.0,
            clarity: 0.0,
            texture: 0.0,
            sharpen: 0.0,
            sharpen_radius: 1.0,
            sharpen_detail: 0.25,
            sharpen_masking: 0.0,
            denoise_luma: 0.0,
            denoise_chroma: 0.0,
            ai_denoise: 0.0,
            dehaze: 0.0,
            vignette: 0.0,
            vignette_midpoint: 0.5,
            vignette_feather: 0.5,
            vignette_roundness: 0.0,
            vignette_highlights: 0.0,
            grain: 0.0,
            grain_size: 0.25,
            grain_roughness: 0.5,
            film_halation: 0.0,
            film_halation_radius: 0.5,
            film_halation_threshold: 0.8,
            film_bloom: 0.0,
            film_bloom_radius: 0.5,
            film_bloom_threshold: 0.75,
            film_dust: 0.0,
            film_scratches: 0.0,
            shader_lab_preset: 0,
            shader_param1: 0.0,
            shader_param2: 0.0,
            shader_param3: 0.0,
            output_sharpen_media: 0,
            output_sharpen: 0.0,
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
            blur_enabled: false,
            blur_amount: 0.0,
            blur_focal_point: 0.5,
            blur_focal_range: 0.2,
            blur_bokeh_shape: 0,
            blur_bokeh_boost: 0.0,
            blur_background_blur: false,
            blur_sample_count: 12,
            quality: 90,
            max_dim: 0,
            band_rows: 16,
            cancel_token: 0,
            color_space: 0,
            ultra_hdr: false,
            hdr_headroom: 2.0,
            lut_atlas: Vec::new(),
            lut_size: 0,
            treatment: 0,
            bw_mix: Vec::new(),
            hdr_max_ev: 0.0,
            hdr_sdr_brightness: 0.0,
            hdr_sdr_contrast: 0.0,
            hdr_sdr_highlights: 0.0,
            hdr_sdr_shadows: 0.0,
            hdr_sdr_whites: 0.0,
            hdr_sdr_clarity: 0.0,
            redeye_spots: Vec::new(),
        }
    }

    /// The export bridge struct's blur fields must land in the engine
    /// params — the previous wiring hardcoded `LensBlurParams::default()`,
    /// so the blur slider never reached the exported JPEG.
    #[test]
    fn export_spec_blur_fields_map_to_engine_params() {
        let mut s = spec();
        assert!(s.blur_params().is_neutral(), "default blur must stay off");

        s.blur_enabled = true;
        s.blur_amount = 0.5;
        s.blur_focal_point = 0.3;
        s.blur_focal_range = 0.25;
        s.blur_bokeh_shape = 2; // hexagon
        s.blur_bokeh_boost = 0.4;
        let p = s.blur_params();
        assert_eq!(
            p,
            crate::blur::LensBlurParams {
                enabled: true,
                amount: 0.5,
                focal_point: 0.3,
                focal_range: 0.25,
                bokeh_shape: crate::blur::BokehShape::Hexagon,
                bokeh_boost: 0.4,
                background_blur: false,
                sample_count: 12,
            }
        );
    }

    /// The export bridge struct's profile fields must land in the engine
    /// params — the previous wiring hardcoded the gate off and neutral scales.
    #[test]
    fn export_spec_profile_fields_map_to_engine_params() {
        let mut s = spec();
        assert_eq!(
            s.optics_params(),
            OpticsParams::default(),
            "default profile must stay off"
        );

        s.profile_corrections = true;
        s.profile_distortion = 1.4;
        s.profile_vignetting = 0.6;
        assert_eq!(
            s.optics_params(),
            OpticsParams {
                profile_corrections: true,
                profile_distortion: 1.4,
                profile_vignetting: 0.6,
                ..Default::default()
            },
            "profile fields must forward verbatim (1.0 = authored-profile neutral)"
        );
    }

    /// The advanced grade fields must reach the export recipe — the previous
    /// wiring hardcoded color treatment, a zero B&W mixer, a neutral HDR edit,
    /// and no red-eye spots.
    #[test]
    fn export_spec_advanced_fields_map_to_grade() {
        let s = spec();
        let grade = s.advanced_grade();
        assert_eq!(grade.treatment, crate::advanced::Treatment::Color);
        assert_eq!(grade.bw_mix, [0.0; 8]);
        assert_eq!(grade.hdr, crate::advanced::HdrEdit::default());
        assert!(grade.redeye.is_empty());

        let mut s = spec();
        s.treatment = 1;
        s.bw_mix = vec![0.1, -0.2, 0.3, 0.0, 0.0, 0.0, 0.0, 0.0];
        s.hdr_max_ev = 1.5;
        s.hdr_sdr_brightness = 0.25;
        s.hdr_sdr_highlights = -0.5;
        s.redeye_spots = vec![RedeyeSpot {
            x: 0.5,
            y: 0.5,
            radius: 0.02,
            darken: 0.8,
        }];
        let grade = s.advanced_grade();
        assert_eq!(grade.treatment, crate::advanced::Treatment::Bw);
        assert_eq!(grade.bw_mix[1], -0.2);
        assert_eq!(grade.hdr.max_ev, 1.5);
        assert_eq!(grade.hdr.sdr_brightness, 0.25);
        assert_eq!(grade.hdr.sdr_highlights, -0.5);
        assert_eq!(grade.redeye.len(), 1);
        assert_eq!(grade.redeye[0].x, 0.5);
        assert_eq!(grade.redeye[0].darken, 0.8);
    }

    /// The B&W treatment must reach the exported pixels: a saturated source
    /// comes out neutral when the recipe asks for the B&W treatment.
    #[test]
    fn bw_treatment_reaches_the_exported_pixels() {
        let src = solid(32, 24, 200, 100, 50);
        let mut s = spec();
        s.treatment = 1;
        let out = export_full(
            src,
            32,
            24,
            s,
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
        )
        .unwrap();
        let img = decode::decode_rgba(&out.jpeg).unwrap();
        let px = img.rgba;
        let r = px[0] as i32;
        let g = px[1] as i32;
        let b = px[2] as i32;
        assert!(
            (r - g).abs() <= 12 && (g - b).abs() <= 12,
            "B&W export must be neutral, got rgb({r}, {g}, {b})"
        );
    }

    fn neutral_curves() -> CurveParams {
        CurveParams {
            master: vec![],
            red: vec![],
            green: vec![],
            blue: vec![],
        }
    }

    #[test]
    fn export_full_produces_a_decodable_jpeg() {
        let src = solid(32, 24, 200, 100, 50);
        let out = export_full(
            src,
            32,
            24,
            spec(),
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
        )
        .unwrap();
        assert!(!out.cancelled);
        assert_eq!(decode::dimensions(&out.jpeg).unwrap(), (32, 24));
    }

    /// A clone patch must reach the exported pixels: the dark target region
    /// takes the bright source colour, the untouched baseline does not.
    #[test]
    fn retouch_patches_reach_the_exported_pixels() {
        let (w, h) = (48u32, 32u32);
        let mut src = solid(w, h, 40, 40, 40);
        for y in 10..=22 {
            for x in 6..=18 {
                let i = ((y * w + x) * 4) as usize;
                src[i] = 0;
                src[i + 1] = 200;
                src[i + 2] = 0;
            }
        }
        let patch = ApiRetouchPatch {
            target_x: 36.0 / (w - 1) as f32,
            target_y: 16.0 / (h - 1) as f32,
            source_x: 12.0 / (w - 1) as f32,
            source_y: 16.0 / (h - 1) as f32,
            radius: 6.0 / 32.0,
            feather: 0.0,
            opacity: 1.0,
            is_clone: true,
            mode_index: 1,
            points: Vec::new(),
        };

        let run = |patches: Vec<ApiRetouchPatch>| {
            export_full(
                src.clone(),
                w,
                h,
                spec(),
                Vec::new(),
                patches,
                ColorParams::default(),
                neutral_curves(),
                vec![0.0; 24],
                Vec::new(),
            )
            .unwrap()
        };
        let patched = decode::decode_rgba(&run(vec![patch]).jpeg).unwrap();
        let baseline = decode::decode_rgba(&run(Vec::new()).jpeg).unwrap();

        fn mean_green(img: &decode::DecodedImage, cx: usize, cy: usize) -> f32 {
            let (mut sum, mut n) = (0u32, 0u32);
            for y in cy - 4..=cy + 4 {
                for x in cx - 4..=cx + 4 {
                    sum += img.rgba[(y * img.width + x) * 4 + 1] as u32;
                    n += 1;
                }
            }
            sum as f32 / n as f32
        }

        let patched_g = mean_green(&patched, 36, 16);
        let baseline_g = mean_green(&baseline, 36, 16);
        assert!(
            patched_g > 150.0,
            "the target region must carry the cloned source colour: {patched_g}"
        );
        assert!(
            baseline_g < 80.0,
            "without patches the target region stays dark: {baseline_g}"
        );
    }

    #[test]
    fn export_full_honours_max_dim() {
        let src = solid(64, 48, 10, 20, 30);
        let mut s = spec();
        s.max_dim = 16;
        let out = export_full(
            src,
            64,
            48,
            s,
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
        )
        .unwrap();
        let (w, h) = decode::dimensions(&out.jpeg).unwrap();
        assert_eq!(w.max(h), 16, "longest side capped: {w}x{h}");
    }

    #[test]
    fn a_pre_set_token_cancels_the_export() {
        let token = export_cancel_new();
        export_cancel_set(token);
        let src = solid(32, 32, 100, 100, 100);
        let mut s = spec();
        s.cancel_token = token;
        let out = export_full(
            src,
            32,
            32,
            s,
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
        )
        .unwrap();
        assert!(out.cancelled, "a set token must abort the export");
        assert!(out.jpeg.is_empty());
        export_cancel_drop(token);
    }

    #[test]
    fn a_zero_token_never_cancels() {
        assert!(cancel_flag(0).is_none());
        let token = export_cancel_new();
        assert!(cancel_flag(token).is_some());
        export_cancel_drop(token);
        assert!(
            cancel_flag(token).is_none(),
            "dropped token resolves to None"
        );
    }

    #[test]
    fn cancel_store_bounds_growth_via_oldest_eviction() {
        let first = export_cancel_new();
        assert!(cancel_flag(first).is_some());

        // Allocate up to MAX_CANCEL_TOKENS + 10 to trigger eviction
        let mut tokens = vec![first];
        for _ in 0..MAX_CANCEL_TOKENS + 10 {
            tokens.push(export_cancel_new());
        }

        // The earliest token must have been evicted to respect memory budget
        assert!(
            cancel_flag(first).is_none(),
            "oldest token must be evicted when capacity is reached"
        );

        // Clean up remaining tokens
        for t in tokens {
            export_cancel_drop(t);
        }
    }

    #[test]
    fn progress_starts_at_zero_and_reaches_full_after_export() {
        let token = export_cancel_new();
        assert_eq!(export_progress_get(token), 0);
        let mut s = spec();
        s.cancel_token = token;
        // Tall enough for several bands (band_rows 16 over 128 rows).
        let out = export_full(
            solid(32, 128, 200, 100, 50),
            32,
            128,
            s,
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
        )
        .unwrap();
        assert!(!out.cancelled);
        assert_eq!(
            export_progress_get(token),
            1000,
            "a finished export reports 1000 permille"
        );
        export_cancel_drop(token);
    }

    #[test]
    fn progress_is_zero_for_unknown_or_dropped_tokens() {
        assert_eq!(export_progress_get(0), 0);
        let token = export_cancel_new();
        export_cancel_drop(token);
        assert_eq!(
            export_progress_get(token),
            0,
            "a dropped token resolves to no progress"
        );
    }

    #[test]
    fn mismatched_buffer_is_an_error() {
        let err = export_full(
            solid(4, 4, 0, 0, 0)[..8].to_vec(),
            4,
            4,
            spec(),
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
        )
        .unwrap_err();
        assert!(err.contains("expected"), "got: {err}");
    }

    #[test]
    fn export_full_with_display_p3_embeds_icc_profile() {
        let mut s = spec();
        s.color_space = 1; // Display-P3
        let res = export_full(
            solid(8, 8, 200, 100, 50),
            8,
            8,
            s,
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
        )
        .unwrap();

        assert!(!res.cancelled);
        assert_eq!(
            crate::icc::detect_colorspace(&res.jpeg),
            crate::icc::CS_DISPLAY_P3
        );
    }

    #[test]
    fn export_full_with_ultra_hdr_embeds_gain_map_and_xmp() {
        let mut s = spec();
        s.ultra_hdr = true;
        s.hdr_headroom = 2.5;
        let res = export_full(
            solid(16, 16, 220, 180, 120),
            16,
            16,
            s,
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
        )
        .unwrap();

        assert!(!res.cancelled);
        let (gain_map, meta) = crate::ultrahdr::extract_gain_map(&res.jpeg)
            .expect("must contain secondary gain map and XMP metadata");
        assert!(!gain_map.is_empty());
        assert!((meta.gain_map_max - 2.5).abs() < 1e-4);
    }

    #[test]
    fn export_full_from_handle_matches_export_full() {
        let rgba = solid(16, 16, 200, 100, 50);
        let handle = crate::preview::open(rgba.clone(), 16, 16);
        let s = spec();
        let direct_res = export_full(
            rgba,
            16,
            16,
            s,
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
        )
        .unwrap();

        let handle_res = export_full_from_handle(
            handle,
            spec(),
            Vec::new(),
            Vec::new(),
            ColorParams::default(),
            neutral_curves(),
            vec![0.0; 24],
            Vec::new(),
            ExportBrandingSpec::default(),
            C2paExportSpec::default(),
        )
        .unwrap();

        assert!(!direct_res.cancelled);
        assert!(!handle_res.cancelled);
        assert_eq!(direct_res.jpeg, handle_res.jpeg);
        crate::preview::close(handle);
    }

    #[test]
    fn export_tiff16_linear_accepts_rgba_f32() {
        let rgba_linear = vec![0.25, 0.5, 0.75, 1.0, 0.1, 0.2, 0.3, 1.0];
        let tiff = export_tiff16_linear(rgba_linear, 2, 1, String::new()).unwrap();
        assert_eq!(&tiff[0..4], b"II*\x00");
    }
}
