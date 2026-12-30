//! Machine Learning (ML) inference and segmentation architecture (ADR 0010, #87).
//!
//! Provides the `Segmenter` trait and preprocessing/postprocessing pipelines
//! for on-device intelligent masking (Select Subject / Sky / Depth).
//!
//! Complies with F-Droid offline guidelines: zero runtime downloads, zero telemetry,
//! pure on-device execution.

/// Common trait for on-device segmentation backends (e.g. U²-NetP, MobileSAM,
/// Saliency, or ncnn/ORT engines).
pub trait Segmenter: Send + Sync {
    /// Segments salient subject from [rgba] buffer (`src_w * src_h * 4`).
    /// Returns 2D alpha plane [0.0, 1.0] of length (`target_w * target_h`).
    fn segment(
        &self,
        rgba: &[u8],
        src_w: usize,
        src_h: usize,
        target_w: usize,
        target_h: usize,
    ) -> Result<Vec<f32>, String>;
}

/// Unletterboxes, soft-knee lifts (so lower-confidence clothing/limbs are
/// preserved alongside the face), and edge-refines a square segmentation mask
/// against [rgba] at `(target_w, target_h)`.
#[allow(clippy::too_many_arguments)]
pub fn refine_letterboxed_mask(
    raw: &[f32],
    out_side: usize,
    canvas_side: usize,
    scaled_w: usize,
    scaled_h: usize,
    pad_x: usize,
    pad_y: usize,
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
) -> Result<Vec<f32>, String> {
    if raw.is_empty() || out_side == 0 || out_side * out_side != raw.len() {
        return Err(format!(
            "Unexpected segmentation model output shape: {} values",
            raw.len()
        ));
    }

    // 1. Unletterbox active region in `out_side x out_side` coordinates.
    let scale_out = out_side as f32 / canvas_side.max(1) as f32;
    let ox0 = ((pad_x as f32 * scale_out).floor() as usize).min(out_side.saturating_sub(1));
    let oy0 = ((pad_y as f32 * scale_out).floor() as usize).min(out_side.saturating_sub(1));
    let ow = ((scaled_w as f32 * scale_out).round() as usize).clamp(1, out_side - ox0);
    let oh = ((scaled_h as f32 * scale_out).round() as usize).clamp(1, out_side - oy0);

    let mut cropped = Vec::with_capacity(ow * oh);
    let mut min_v = f32::INFINITY;
    let mut max_v = f32::NEG_INFINITY;
    for y in 0..oh {
        let row = (oy0 + y) * out_side;
        for x in 0..ow {
            let v = raw[row + ox0 + x];
            if v < min_v {
                min_v = v;
            }
            if v > max_v {
                max_v = v;
            }
            cropped.push(v);
        }
    }

    // 2. Normalize + pro soft-knee lift so lower-salience clothing (shirt,
    //    pants) isn't suppressed when a bright face dominates `max_v`.
    let range = max_v - min_v;
    let lifted: Vec<f32> = cropped
        .into_iter()
        .map(|v| {
            let norm = if range > 1e-6 {
                ((v - min_v) / range).clamp(0.0, 1.0)
            } else {
                v.clamp(0.0, 1.0)
            };
            // Gamma lift (0.68) + smoothstep knee [0.10..0.78]
            let g = norm.powf(0.68);
            let t = ((g - 0.10) / (0.78 - 0.10)).clamp(0.0, 1.0);
            t * t * (3.0 - 2.0 * t)
        })
        .collect();

    // 3. Edge-aware guided upsample when target matches source guide dimensions.
    if target_w == src_w && target_h == src_h && rgba.len() >= src_w * src_h * 4 {
        Ok(guided_upsample_depth(
            &lifted, ow, oh, rgba, target_w, target_h, 4, 0.002,
        ))
    } else {
        Ok(resize_mask(&lifted, ow, oh, target_w, target_h))
    }
}

#[cfg(feature = "ai")]
fn try_plugin_segmentation(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
    model_path: &str,
) -> Result<Vec<f32>, String> {
    let lock = get_or_load_plugin_session(model_path)?;
    const SEG_IN: usize = 320;
    const MEAN: [f32; 3] = [0.485, 0.456, 0.406];
    const STD: [f32; 3] = [0.229, 0.224, 0.225];
    let (input, scaled_w, scaled_h, pad_x, pad_y) =
        preprocess_image_chw_letterbox(rgba, src_w, src_h, SEG_IN, SEG_IN, &MEAN, &STD);
    let raw = {
        let mut session = lock
            .lock()
            .map_err(|_| "Segmentation plugin session lock poisoned".to_string())?;
        crate::ort_runtime::run_session(&mut session, &input, &[1, 3, SEG_IN, SEG_IN])?
    };
    let out_side = (raw.len() as f64).sqrt().round() as usize;
    refine_letterboxed_mask(
        &raw, out_side, SEG_IN, scaled_w, scaled_h, pad_x, pad_y, rgba, src_w, src_h, target_w,
        target_h,
    )
}

/// Segments the dominant subject, preferring the bundled U²-NetP model when
/// the optional `ai` feature is enabled and falling back to the deterministic
/// saliency segmenter if inference is unavailable.
pub fn segment_subject_mask(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
) -> Result<Vec<f32>, String> {
    #[cfg(feature = "ai")]
    {
        if let Some(active) = get_active_model("segmentation") {
            match try_plugin_segmentation(rgba, src_w, src_h, target_w, target_h, &active) {
                Ok(mask) => return Ok(mask),
                Err(err) => crate::api::logging::record_engine_error(
                    "Active plugin segmentation failed; falling back to U²-NetP",
                    &err,
                ),
            }
        }
        match crate::u2netp::U2NetpSegmenter.segment(rgba, src_w, src_h, target_w, target_h) {
            Ok(mask) => return Ok(mask),
            Err(err) => crate::api::logging::record_engine_error(
                "U²-NetP inference failed; using saliency",
                &err,
            ),
        }
    }
    SaliencySegmenter {}.segment(rgba, src_w, src_h, target_w, target_h)
}

/// Runs an active segmentation-class AI plugin (`"segmentation"`, `"hair"`, or
/// `"sky"`) using the cached ONNX session. For `"segmentation"`, falls back to
/// [segment_subject_mask] when no custom plugin is active.
pub fn segment_task_mask(
    task: &str,
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
) -> Result<Vec<f32>, String> {
    let key = task.trim().to_lowercase();
    if key == "segmentation" || key == "subject" {
        return segment_subject_mask(rgba, src_w, src_h, target_w, target_h);
    }
    if key != "hair" && key != "sky" {
        return Err(format!("Unsupported segmentation plugin task: '{task}'"));
    }
    #[cfg(feature = "ai")]
    {
        if let Some(active) = get_active_model(&key) {
            return try_plugin_segmentation(rgba, src_w, src_h, target_w, target_h, &active);
        }
        Err(format!(
            "No active ONNX plugin model registered for '{key}'"
        ))
    }
    #[cfg(not(feature = "ai"))]
    {
        let _ = (rgba, src_w, src_h, target_w, target_h);
        if get_active_model(&key).is_none() {
            Err(format!(
                "No active ONNX plugin model registered for '{key}'"
            ))
        } else {
            Err(format!(
                "ONNX inference requires building with the 'ai' feature for '{key}'"
            ))
        }
    }
}

/// Bilinearly samples RGBA pixel at continuous normalized coordinates `(u, v)`.
#[inline]
fn sample_bilinear_rgba(rgba: &[u8], w: usize, h: usize, u: f32, v: f32) -> [f32; 3] {
    let x = (u * (w as f32 - 1.0)).clamp(0.0, w as f32 - 1.0);
    let y = (v * (h as f32 - 1.0)).clamp(0.0, h as f32 - 1.0);

    let x0 = x.floor() as usize;
    let y0 = y.floor() as usize;
    let x1 = (x0 + 1).min(w - 1);
    let y1 = (y0 + 1).min(h - 1);

    let fx = x - x0 as f32;
    let fy = y - y0 as f32;

    let p00 = (y0 * w + x0) * 4;
    let p10 = (y0 * w + x1) * 4;
    let p01 = (y1 * w + x0) * 4;
    let p11 = (y1 * w + x1) * 4;

    let mut out = [0.0f32; 3];
    for c in 0..3 {
        let c00 = rgba[p00 + c] as f32 / 255.0;
        let c10 = rgba[p10 + c] as f32 / 255.0;
        let c01 = rgba[p01 + c] as f32 / 255.0;
        let c11 = rgba[p11 + c] as f32 / 255.0;

        let top = c00 + fx * (c10 - c00);
        let bot = c01 + fx * (c11 - c01);
        out[c] = top + fy * (bot - top);
    }
    out
}

/// Preprocesses proxy RGBA image into a normalized planar CHW tensor (e.g. 3 x 320 x 320).
///
/// Steps:
/// 1. Bilinear resize from `(src_w, src_h)` to `(target_w, target_h)`.
/// 2. Normalization: `(channel_value - mean) / std`.
/// 3. Planar output layout: `[Channel 0 (R), Channel 1 (G), Channel 2 (B)]`.
pub fn preprocess_image_chw(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
    mean: &[f32; 3],
    std: &[f32; 3],
) -> Vec<f32> {
    if src_w == 0
        || src_h == 0
        || target_w == 0
        || target_h == 0
        || target_w > 2048
        || target_h > 2048
    {
        return Vec::new();
    }
    if crate::validate::validate_rgba(rgba, src_w as u32, src_h as u32).is_err() {
        return Vec::new();
    }

    let plane_size = match target_w.checked_mul(target_h) {
        Some(s) => s,
        None => return Vec::new(),
    };
    let tensor_size = match plane_size.checked_mul(3) {
        Some(s) => s,
        None => return Vec::new(),
    };
    let mut tensor = vec![0.0f32; tensor_size];

    let inv_w = if target_w > 1 {
        1.0 / (target_w - 1) as f32
    } else {
        0.0
    };
    let inv_h = if target_h > 1 {
        1.0 / (target_h - 1) as f32
    } else {
        0.0
    };

    for y in 0..target_h {
        let v = y as f32 * inv_h;
        let row_offset = y * target_w;
        for x in 0..target_w {
            let u = x as f32 * inv_w;
            let rgb = sample_bilinear_rgba(rgba, src_w, src_h, u, v);
            let idx = row_offset + x;

            tensor[idx] = (rgb[0] - mean[0]) / std[0];
            tensor[plane_size + idx] = (rgb[1] - mean[1]) / std[1];
            tensor[2 * plane_size + idx] = (rgb[2] - mean[2]) / std[2];
        }
    }

    tensor
}

/// Preprocesses proxy RGBA image into a normalized planar CHW tensor with aspect-preserving letterboxing.
/// Returns `(tensor, scaled_w, scaled_h, pad_x, pad_y)`.
/// Unused letterbox padding is filled with `0.0f32` (corresponding to the ImageNet normalization mean).
pub fn preprocess_image_chw_letterbox(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    canvas_w: usize,
    canvas_h: usize,
    mean: &[f32; 3],
    std: &[f32; 3],
) -> (Vec<f32>, usize, usize, usize, usize) {
    if src_w == 0
        || src_h == 0
        || canvas_w == 0
        || canvas_h == 0
        || canvas_w > 2048
        || canvas_h > 2048
    {
        return (Vec::new(), 0, 0, 0, 0);
    }
    if crate::validate::validate_rgba(rgba, src_w as u32, src_h as u32).is_err() {
        return (Vec::new(), 0, 0, 0, 0);
    }

    let scale = (canvas_w as f32 / src_w as f32).min(canvas_h as f32 / src_h as f32);
    let scaled_w = ((src_w as f32 * scale).round() as usize).clamp(1, canvas_w);
    let scaled_h = ((src_h as f32 * scale).round() as usize).clamp(1, canvas_h);
    let pad_x = (canvas_w - scaled_w) / 2;
    let pad_y = (canvas_h - scaled_h) / 2;

    let plane_size = match canvas_w.checked_mul(canvas_h) {
        Some(s) => s,
        None => return (Vec::new(), 0, 0, 0, 0),
    };
    let tensor_size = match plane_size.checked_mul(3) {
        Some(s) => s,
        None => return (Vec::new(), 0, 0, 0, 0),
    };

    // Filling with 0.0 corresponds to normalized ImageNet mean ((mean - mean) / std = 0.0)
    let mut tensor = vec![0.0f32; tensor_size];

    let inv_w = if scaled_w > 1 {
        1.0 / (scaled_w - 1) as f32
    } else {
        0.0
    };
    let inv_h = if scaled_h > 1 {
        1.0 / (scaled_h - 1) as f32
    } else {
        0.0
    };

    for y in 0..scaled_h {
        let v = y as f32 * inv_h;
        let canvas_y = pad_y + y;
        let row_offset = canvas_y * canvas_w;
        for x in 0..scaled_w {
            let u = x as f32 * inv_w;
            let canvas_x = pad_x + x;
            let rgb = sample_bilinear_rgba(rgba, src_w, src_h, u, v);
            let idx = row_offset + canvas_x;

            tensor[idx] = (rgb[0] - mean[0]) / std[0];
            tensor[plane_size + idx] = (rgb[1] - mean[1]) / std[1];
            tensor[2 * plane_size + idx] = (rgb[2] - mean[2]) / std[2];
        }
    }

    (tensor, scaled_w, scaled_h, pad_x, pad_y)
}

/// Horizontally flips a planar CHW tensor.
pub fn flip_horizontal_chw(tensor: &[f32], channels: usize, w: usize, h: usize) -> Vec<f32> {
    let mut out = vec![0.0f32; tensor.len()];
    let plane_size = w * h;
    for c in 0..channels {
        let ch_offset = c * plane_size;
        for y in 0..h {
            let row_offset = ch_offset + y * w;
            for x in 0..w {
                out[row_offset + (w - 1 - x)] = tensor[row_offset + x];
            }
        }
    }
    out
}

/// Horizontally unflips a single HW plane.
pub fn unflip_horizontal_hw(plane: &[f32], w: usize, h: usize) -> Vec<f32> {
    let mut out = vec![0.0f32; plane.len()];
    for y in 0..h {
        let row_offset = y * w;
        for x in 0..w {
            out[row_offset + (w - 1 - x)] = plane[row_offset + x];
        }
    }
    out
}

/// Resizes a single-channel 2D float mask `[0.0, 1.0]` using bilinear interpolation.
pub fn resize_mask(
    mask: &[f32],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
) -> Vec<f32> {
    if src_w == 0 || src_h == 0 || target_w == 0 || target_h == 0 || mask.len() < src_w * src_h {
        return Vec::new();
    }
    if src_w == target_w && src_h == target_h {
        return mask[..src_w * src_h].to_vec();
    }

    let mut out = vec![0.0f32; target_w * target_h];
    let inv_w = if target_w > 1 {
        1.0 / (target_w - 1) as f32
    } else {
        0.0
    };
    let inv_h = if target_h > 1 {
        1.0 / (target_h - 1) as f32
    } else {
        0.0
    };

    for y in 0..target_h {
        let v = (y as f32 * inv_h) * (src_h as f32 - 1.0);
        let y0 = (v.floor() as usize).min(src_h - 1);
        let y1 = (y0 + 1).min(src_h - 1);
        let fy = v - y0 as f32;

        let row_idx = y * target_w;
        for x in 0..target_w {
            let u = (x as f32 * inv_w) * (src_w as f32 - 1.0);
            let x0 = (u.floor() as usize).min(src_w - 1);
            let x1 = (x0 + 1).min(src_w - 1);
            let fx = u - x0 as f32;

            let c00 = mask[y0 * src_w + x0];
            let c10 = mask[y0 * src_w + x1];
            let c01 = mask[y1 * src_w + x0];
            let c11 = mask[y1 * src_w + x1];

            let top = c00 + fx * (c10 - c00);
            let bot = c01 + fx * (c11 - c01);
            out[row_idx + x] = (top + fy * (bot - top)).clamp(0.0, 1.0);
        }
    }

    out
}

/// Edge-preserving depth upsampling using a guided filter with luminance guidance.
/// Snaps low-resolution depth boundaries to high-resolution object edges,
/// eliminating halos and blur bleeding artifacts.
#[allow(clippy::too_many_arguments)]
pub fn guided_upsample_depth(
    low_res_depth: &[f32],
    low_w: usize,
    low_h: usize,
    target_rgba: &[u8],
    target_w: usize,
    target_h: usize,
    radius: usize,
    eps: f32,
) -> Vec<f32> {
    let bil_depth = resize_mask(low_res_depth, low_w, low_h, target_w, target_h);
    if target_rgba.len() < target_w * target_h * 4 || radius == 0 {
        return bil_depth;
    }
    let mut luma_guide = Vec::with_capacity(target_w * target_h);
    for i in 0..target_w * target_h {
        let r = target_rgba[i * 4] as f32;
        let g = target_rgba[i * 4 + 1] as f32;
        let b = target_rgba[i * 4 + 2] as f32;
        luma_guide.push(0.2126 * r + 0.7152 * g + 0.0722 * b);
    }
    let filtered = crate::spatial::guided_filter_channel(
        &luma_guide,
        &bil_depth,
        target_w,
        target_h,
        radius,
        eps,
    );
    filtered.into_iter().map(|d| d.clamp(0.0, 1.0)).collect()
}

/// Saliency-based subject segmenter.
///
/// An in-tree, 100% offline-clean, deterministic salient object segmenter.
/// Uses boundary background color estimation, color contrast, and center-weighted priors
/// to produce high-quality subject alpha masks.
#[derive(Debug, Clone, Copy, Default)]
pub struct SaliencySegmenter {}

impl Segmenter for SaliencySegmenter {
    fn segment(
        &self,
        rgba: &[u8],
        src_w: usize,
        src_h: usize,
        target_w: usize,
        target_h: usize,
    ) -> Result<Vec<f32>, String> {
        if src_w < 4
            || src_h < 4
            || target_w == 0
            || target_h == 0
            || target_w > 16384
            || target_h > 16384
        {
            return Err(
                "Invalid segmentation dimensions (min src 4x4, max target 16384x16384)".into(),
            );
        }
        crate::validate::validate_rgba(rgba, src_w as u32, src_h as u32)?;

        // 1. Compute background prior from frame boundaries
        let mut bg_r = 0.0f32;
        let mut bg_g = 0.0f32;
        let mut bg_b = 0.0f32;
        let mut border_count = 0usize;

        for x in 0..src_w {
            let top_idx = x * 4;
            bg_r += rgba[top_idx] as f32 / 255.0;
            bg_g += rgba[top_idx + 1] as f32 / 255.0;
            bg_b += rgba[top_idx + 2] as f32 / 255.0;

            let bot_idx = ((src_h - 1) * src_w + x) * 4;
            bg_r += rgba[bot_idx] as f32 / 255.0;
            bg_g += rgba[bot_idx + 1] as f32 / 255.0;
            bg_b += rgba[bot_idx + 2] as f32 / 255.0;
            border_count += 2;
        }

        for y in 1..src_h - 1 {
            let left_idx = y * src_w * 4;
            bg_r += rgba[left_idx] as f32 / 255.0;
            bg_g += rgba[left_idx + 1] as f32 / 255.0;
            bg_b += rgba[left_idx + 2] as f32 / 255.0;

            let right_idx = (y * src_w + (src_w - 1)) * 4;
            bg_r += rgba[right_idx] as f32 / 255.0;
            bg_g += rgba[right_idx + 1] as f32 / 255.0;
            bg_b += rgba[right_idx + 2] as f32 / 255.0;
            border_count += 2;
        }

        if border_count > 0 {
            bg_r /= border_count as f32;
            bg_g /= border_count as f32;
            bg_b /= border_count as f32;
        }

        // 2. Generate target_w x target_h saliency mask
        let mut mask = vec![0.0f32; target_w * target_h];
        let inv_w = if target_w > 1 {
            1.0 / (target_w - 1) as f32
        } else {
            0.5
        };
        let inv_h = if target_h > 1 {
            1.0 / (target_h - 1) as f32
        } else {
            0.5
        };

        for y in 0..target_h {
            let v = y as f32 * inv_h;
            let dv = v - 0.5;
            let row_offset = y * target_w;
            for x in 0..target_w {
                let u = x as f32 * inv_w;
                let du = u - 0.5;

                let rgb = sample_bilinear_rgba(rgba, src_w, src_h, u, v);
                let dr = rgb[0] - bg_r;
                let dg = rgb[1] - bg_g;
                let db = rgb[2] - bg_b;
                let color_diff = (dr * dr + dg * dg + db * db).sqrt();

                // Center prior
                let center_falloff = (-2.5 * (du * du + dv * dv)).exp();

                // Saliency score mapped via sigmoid-like soft threshold
                let score = color_diff * center_falloff;
                let alpha = (1.0 / (1.0 + (-12.0 * (score - 0.25)).exp())).clamp(0.0, 1.0);
                mask[row_offset + x] = alpha;
            }
        }

        Ok(mask)
    }
}

/// Computes Intersection-over-Union (IoU) between two masks thresholded at `threshold`.
pub fn compute_iou(mask_a: &[f32], mask_b: &[f32], threshold: f32) -> f32 {
    if mask_a.is_empty() || mask_a.len() != mask_b.len() {
        return 0.0;
    }

    let mut intersection = 0usize;
    let mut union = 0usize;

    for i in 0..mask_a.len() {
        let a = mask_a[i] >= threshold;
        let b = mask_b[i] >= threshold;
        if a && b {
            intersection += 1;
        }
        if a || b {
            union += 1;
        }
    }

    if union == 0 {
        1.0
    } else {
        intersection as f32 / union as f32
    }
}

use std::collections::HashMap;
use std::sync::{LazyLock, Mutex};

static ACTIVE_MODELS: LazyLock<Mutex<HashMap<String, String>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

#[cfg(feature = "ai")]
struct CachedPluginSession {
    file_len: u64,
    modified_secs: u64,
    session: std::sync::Arc<std::sync::Mutex<ort::session::Session>>,
}

#[cfg(feature = "ai")]
static PLUGIN_SESSIONS: LazyLock<Mutex<HashMap<String, CachedPluginSession>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

#[cfg(feature = "ai")]
fn file_fingerprint(path: &str) -> Result<(u64, u64), String> {
    let meta = std::fs::metadata(path).map_err(|e| format!("Failed to stat '{path}': {e}"))?;
    if !meta.is_file() {
        return Err(format!("Model path '{path}' is not a regular file"));
    }
    let modified_secs = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(std::time::UNIX_EPOCH).ok())
        .map(|d| d.as_secs())
        .unwrap_or(0);
    Ok((meta.len(), modified_secs))
}

/// Returns a cached ONNX session for a plugin model path, reloading if the file changed.
#[cfg(feature = "ai")]
pub(crate) fn get_or_load_plugin_session(
    path: &str,
) -> Result<std::sync::Arc<std::sync::Mutex<ort::session::Session>>, String> {
    let (file_len, modified_secs) = file_fingerprint(path)?;
    if let Ok(guard) = PLUGIN_SESSIONS.lock() {
        if let Some(entry) = guard.get(path) {
            if entry.file_len == file_len && entry.modified_secs == modified_secs {
                return Ok(std::sync::Arc::clone(&entry.session));
            }
        }
    }
    let bytes = std::fs::read(path).map_err(|e| format!("Failed to read model '{path}': {e}"))?;
    let session = std::sync::Arc::new(std::sync::Mutex::new(crate::ort_runtime::create_session(
        &bytes,
    )?));
    if let Ok(mut guard) = PLUGIN_SESSIONS.lock() {
        guard.insert(
            path.to_string(),
            CachedPluginSession {
                file_len,
                modified_secs,
                session: std::sync::Arc::clone(&session),
            },
        );
    }
    Ok(session)
}

/// Sets the active model path for a task kind (e.g. "depth", "segmentation", "face").
pub fn set_active_model(task: &str, path: &str) -> bool {
    let task_key = task.to_lowercase();
    if path.is_empty() || path == "default" || path == "builtin" {
        let removed = if let Ok(mut map) = ACTIVE_MODELS.lock() {
            map.remove(&task_key)
        } else {
            return false;
        };
        #[cfg(feature = "ai")]
        if let Some(old_path) = removed {
            if let Ok(mut cache) = PLUGIN_SESSIONS.lock() {
                cache.remove(&old_path);
            }
        }
        let _ = removed;
        return true;
    }
    let p = std::path::Path::new(path);
    if !p.is_file() {
        return false;
    }
    let previous = if let Ok(mut map) = ACTIVE_MODELS.lock() {
        map.insert(task_key, path.to_string())
    } else {
        return false;
    };
    #[cfg(feature = "ai")]
    if let Some(old_path) = previous {
        if old_path != path {
            if let Ok(mut cache) = PLUGIN_SESSIONS.lock() {
                cache.remove(&old_path);
            }
        }
    }
    let _ = previous;
    true
}

/// Retrieves the active model path for a task kind if configured.
pub fn get_active_model(task: &str) -> Option<String> {
    if let Ok(map) = ACTIVE_MODELS.lock() {
        map.get(&task.to_lowercase()).cloned()
    } else {
        None
    }
}

/// Searches standard paths for a bundled monocular depth model.
pub fn find_bundled_depth_model() -> Option<String> {
    if let Ok(env_path) = std::env::var("APERTUREX_DEPTH_MODEL") {
        if std::path::Path::new(&env_path).is_file() {
            return Some(env_path);
        }
    }
    let candidates = [
        "assets/models/depth_anything_v2_vits.onnx",
        "../assets/models/depth_anything_v2_vits.onnx",
        "app/rust/assets/models/depth_anything_v2_vits.onnx",
        "assets/models/depth_model.onnx",
    ];
    for candidate in &candidates {
        if std::path::Path::new(candidate).is_file() {
            return Some((*candidate).to_string());
        }
    }
    None
}

/// Searches standard paths for a bundled neural denoiser model (e.g. NAFNet, SCUNet).
pub fn find_bundled_denoise_model() -> Option<String> {
    if let Ok(env_path) = std::env::var("APERTUREX_DENOISE_MODEL") {
        if std::path::Path::new(&env_path).is_file() {
            return Some(env_path);
        }
    }
    let candidates = [
        "assets/models/nafnet_denoise.onnx",
        "../assets/models/nafnet_denoise.onnx",
        "app/rust/assets/models/nafnet_denoise.onnx",
        "assets/models/scunet_denoise.onnx",
    ];
    for candidate in &candidates {
        if std::path::Path::new(candidate).is_file() {
            return Some((*candidate).to_string());
        }
    }
    None
}

/// Executes neural network sensor denoise using active ONNX runtime model if available.
pub fn try_neural_denoise(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    amount: f32,
) -> Result<Vec<u8>, String> {
    if amount <= 0.0 || src_w == 0 || src_h == 0 || rgba.len() < src_w * src_h * 4 {
        return Ok(rgba.to_vec());
    }
    #[cfg(feature = "ai")]
    {
        let model_path = get_active_model("denoise").or_else(find_bundled_denoise_model);
        if let Some(path) = model_path {
            if !std::path::Path::new(&path).is_file() {
                return Err(format!("Neural denoise model not found at '{path}'"));
            }
            let bytes = std::fs::read(&path)
                .map_err(|e| format!("Failed to read denoise model '{path}': {e}"))?;
            let mut session = crate::ort_runtime::create_session(&bytes)?;

            const TILE_SIZE: usize = 512;
            const OVERLAP: usize = 32;
            let step = TILE_SIZE.saturating_sub(OVERLAP).max(1);

            let mut output_rgba = rgba.to_vec();
            let mut weight_accum = vec![0.0f32; src_w * src_h];
            let mut accum_r = vec![0.0f32; src_w * src_h];
            let mut accum_g = vec![0.0f32; src_w * src_h];
            let mut accum_b = vec![0.0f32; src_w * src_h];

            let y_steps = if src_h <= TILE_SIZE {
                1
            } else {
                ((src_h - 1) / step) + 1
            };
            let x_steps = if src_w <= TILE_SIZE {
                1
            } else {
                ((src_w - 1) / step) + 1
            };

            for yi in 0..y_steps {
                let y0 = (yi * step).min(src_h.saturating_sub(TILE_SIZE));
                let tile_h = TILE_SIZE.min(src_h.saturating_sub(y0));
                for xi in 0..x_steps {
                    let x0 = (xi * step).min(src_w.saturating_sub(TILE_SIZE));
                    let tile_w = TILE_SIZE.min(src_w.saturating_sub(x0));

                    let mut tile_in = vec![0.0f32; 3 * TILE_SIZE * TILE_SIZE];
                    for ty in 0..tile_h {
                        for tx in 0..tile_w {
                            let src_idx = ((y0 + ty) * src_w + (x0 + tx)) * 4;
                            let in_idx = ty * TILE_SIZE + tx;
                            tile_in[in_idx] = rgba[src_idx] as f32 / 255.0;
                            tile_in[TILE_SIZE * TILE_SIZE + in_idx] =
                                rgba[src_idx + 1] as f32 / 255.0;
                            tile_in[2 * TILE_SIZE * TILE_SIZE + in_idx] =
                                rgba[src_idx + 2] as f32 / 255.0;
                        }
                    }

                    if let Ok(tile_out) = crate::ort_runtime::run_session(
                        &mut session,
                        &tile_in,
                        &[1, 3, TILE_SIZE, TILE_SIZE],
                    ) {
                        if tile_out.len() >= 3 * TILE_SIZE * TILE_SIZE {
                            for ty in 0..tile_h {
                                for tx in 0..tile_w {
                                    let global_idx = (y0 + ty) * src_w + (x0 + tx);
                                    let out_idx = ty * TILE_SIZE + tx;

                                    let wx = ((tx as f32 / tile_w.max(1) as f32)
                                        * std::f32::consts::PI)
                                        .sin();
                                    let wy = ((ty as f32 / tile_h.max(1) as f32)
                                        * std::f32::consts::PI)
                                        .sin();
                                    let w = (wx * wy).max(0.01);

                                    let r = tile_out[out_idx].clamp(0.0, 1.0) * 255.0;
                                    let g = tile_out[TILE_SIZE * TILE_SIZE + out_idx]
                                        .clamp(0.0, 1.0)
                                        * 255.0;
                                    let b = tile_out[2 * TILE_SIZE * TILE_SIZE + out_idx]
                                        .clamp(0.0, 1.0)
                                        * 255.0;

                                    accum_r[global_idx] += r * w;
                                    accum_g[global_idx] += g * w;
                                    accum_b[global_idx] += b * w;
                                    weight_accum[global_idx] += w;
                                }
                            }
                        }
                    }
                }
            }

            let blend = amount.clamp(0.0, 1.0);
            for i in 0..(src_w * src_h) {
                let w = weight_accum[i];
                if w > 1e-5 {
                    let r_denoised = accum_r[i] / w;
                    let g_denoised = accum_g[i] / w;
                    let b_denoised = accum_b[i] / w;

                    let off = i * 4;
                    let r_orig = rgba[off] as f32;
                    let g_orig = rgba[off + 1] as f32;
                    let b_orig = rgba[off + 2] as f32;

                    output_rgba[off] = (r_orig * (1.0 - blend) + r_denoised * blend)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                    output_rgba[off + 1] = (g_orig * (1.0 - blend) + g_denoised * blend)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                    output_rgba[off + 2] = (b_orig * (1.0 - blend) + b_denoised * blend)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                }
            }
            return Ok(output_rgba);
        }
    }
    Err("No neural denoise model available".into())
}

/// Executes neural super-resolution using the active `"upscale"` ONNX plugin
/// (e.g. Real-ESRGAN Compact), returning `(upscaled_rgba, out_w, out_h)`.
pub fn try_neural_upscale(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    scale: u32,
) -> Result<(Vec<u8>, usize, usize), String> {
    if src_w == 0 || src_h == 0 || rgba.len() < src_w * src_h * 4 {
        return Err("Invalid RGBA buffer for upscale".into());
    }
    let scale = scale.clamp(1, 4) as usize;
    #[cfg(feature = "ai")]
    {
        if let Some(path) = get_active_model("upscale") {
            if !std::path::Path::new(&path).is_file() {
                return Err(format!("Neural upscale model not found at '{path}'"));
            }
            let bytes = std::fs::read(&path)
                .map_err(|e| format!("Failed to read upscale model '{path}': {e}"))?;
            let mut session = crate::ort_runtime::create_session(&bytes)?;

            let chw = preprocess_image_chw(
                rgba,
                src_w,
                src_h,
                src_w,
                src_h,
                &[0.0, 0.0, 0.0],
                &[1.0, 1.0, 1.0],
            );
            let input_name = session
                .inputs()
                .first()
                .map(|i| i.name().to_string())
                .unwrap_or_else(|| "input".to_string());
            let input_tensor =
                ort::value::Tensor::from_array(([1, 3, src_h, src_w], chw.into_boxed_slice()))
                    .map_err(|e| e.to_string())?;
            let outputs = session
                .run(ort::inputs![input_name.as_str() => input_tensor])
                .map_err(|e| e.to_string())?;
            let (_, val) = outputs
                .iter()
                .next()
                .ok_or("No output tensor from upscale model")?;
            let (shape, data) = val.try_extract_tensor::<f32>().map_err(|e| e.to_string())?;
            let out_h = shape
                .get(2)
                .copied()
                .unwrap_or((src_h * scale) as i64)
                .max(1) as usize;
            let out_w = shape
                .get(3)
                .copied()
                .unwrap_or((src_w * scale) as i64)
                .max(1) as usize;
            let plane = out_w * out_h;
            if data.len() < plane * 3 {
                return Err(format!(
                    "Upscale output tensor too small: got {}, expected {}",
                    data.len(),
                    plane * 3
                ));
            }
            let mut out = vec![255u8; plane * 4];
            for i in 0..plane {
                out[i * 4] = (data[i].clamp(0.0, 1.0) * 255.0).round() as u8;
                out[i * 4 + 1] = (data[plane + i].clamp(0.0, 1.0) * 255.0).round() as u8;
                out[i * 4 + 2] = (data[plane * 2 + i].clamp(0.0, 1.0) * 255.0).round() as u8;
            }
            return Ok((out, out_w, out_h));
        }
    }
    let _ = scale;
    Err("No active neural upscale model".into())
}

/// Executes neural object-removal inpainting using the active `"inpaint"` ONNX
/// plugin (e.g. LaMa Fourier Inpainting). Falls back via `Err` if none active.
pub fn try_neural_inpaint(
    rgba: &[u8],
    mask: &[u8],
    src_w: usize,
    src_h: usize,
) -> Result<Vec<u8>, String> {
    if src_w == 0 || src_h == 0 || rgba.len() < src_w * src_h * 4 || mask.len() < src_w * src_h {
        return Err("Invalid RGBA or mask buffer for neural inpaint".into());
    }
    #[cfg(feature = "ai")]
    {
        if let Some(path) = get_active_model("inpaint") {
            if !std::path::Path::new(&path).is_file() {
                return Err(format!("Neural inpaint model not found at '{path}'"));
            }
            let bytes = std::fs::read(&path)
                .map_err(|e| format!("Failed to read inpaint model '{path}': {e}"))?;
            let mut session = crate::ort_runtime::create_session(&bytes)?;

            let img_chw = preprocess_image_chw(
                rgba,
                src_w,
                src_h,
                src_w,
                src_h,
                &[0.0, 0.0, 0.0],
                &[1.0, 1.0, 1.0],
            );
            let mask_f32: Vec<f32> = mask[..src_w * src_h]
                .iter()
                .map(|&m| if m > 127 { 1.0 } else { 0.0 })
                .collect();

            let input_names: Vec<String> = session
                .inputs()
                .iter()
                .map(|i| i.name().to_string())
                .collect();

            let data = if input_names.len() >= 2 {
                let t_img = ort::value::Tensor::from_array((
                    [1, 3, src_h, src_w],
                    img_chw.into_boxed_slice(),
                ))
                .map_err(|e| e.to_string())?;
                let t_mask = ort::value::Tensor::from_array((
                    [1, 1, src_h, src_w],
                    mask_f32.into_boxed_slice(),
                ))
                .map_err(|e| e.to_string())?;
                let outputs = session
                    .run(ort::inputs![
                        input_names[0].as_str() => t_img,
                        input_names[1].as_str() => t_mask
                    ])
                    .map_err(|e| e.to_string())?;
                let (_, val) = outputs
                    .iter()
                    .next()
                    .ok_or("No output tensor from inpaint model")?;
                let (_, tensor_data) =
                    val.try_extract_tensor::<f32>().map_err(|e| e.to_string())?;
                tensor_data.to_vec()
            } else {
                let mut rgbd = img_chw;
                rgbd.extend_from_slice(&mask_f32);
                let in_name = input_names.first().map(String::as_str).unwrap_or("input");
                let t_in =
                    ort::value::Tensor::from_array(([1, 4, src_h, src_w], rgbd.into_boxed_slice()))
                        .map_err(|e| e.to_string())?;
                let outputs = session
                    .run(ort::inputs![in_name => t_in])
                    .map_err(|e| e.to_string())?;
                let (_, val) = outputs
                    .iter()
                    .next()
                    .ok_or("No output tensor from inpaint model")?;
                let (_, tensor_data) =
                    val.try_extract_tensor::<f32>().map_err(|e| e.to_string())?;
                tensor_data.to_vec()
            };

            let plane = src_w * src_h;
            if data.len() < plane * 3 {
                return Err("Inpaint output tensor smaller than expected image plane".into());
            }
            let max_val = data.iter().copied().fold(0.0f32, f32::max);
            let scale = if max_val > 2.0 { 1.0 } else { 255.0 };
            let mut out = rgba.to_vec();
            for i in 0..plane {
                if mask[i] > 0 {
                    out[i * 4] = (data[i] * scale).round().clamp(0.0, 255.0) as u8;
                    out[i * 4 + 1] = (data[plane + i] * scale).round().clamp(0.0, 255.0) as u8;
                    out[i * 4 + 2] = (data[plane * 2 + i] * scale).round().clamp(0.0, 255.0) as u8;
                }
            }
            return Ok(out);
        }
    }
    Err("No active neural inpaint model".into())
}

#[cfg(feature = "ai")]
const BUNDLED_DEPTH_MODEL: &[u8] = include_bytes!("../assets/models/depth_anything_v2_vits.onnx");

#[cfg(feature = "ai")]
static BUNDLED_DEPTH_SESSION: std::sync::OnceLock<
    Result<std::sync::Mutex<ort::session::Session>, String>,
> = std::sync::OnceLock::new();

#[cfg(feature = "ai")]
fn try_neural_depth_inference(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
    plugin_model_path: Option<&str>,
) -> Result<Vec<f32>, String> {
    const DEPTH_IN_W: usize = 518;
    const DEPTH_IN_H: usize = 518;
    const MEAN: [f32; 3] = [0.485, 0.456, 0.406];
    const STD: [f32; 3] = [0.229, 0.224, 0.225];

    let (input_tensor, scaled_w, scaled_h, pad_x, pad_y) =
        preprocess_image_chw_letterbox(rgba, src_w, src_h, DEPTH_IN_W, DEPTH_IN_H, &MEAN, &STD);
    if input_tensor.len() != 3 * DEPTH_IN_W * DEPTH_IN_H || scaled_w == 0 || scaled_h == 0 {
        return Err("Depth model tensor preprocessing failed".into());
    }

    let (mut raw_output, cached_plugin_lock) = if let Some(p) = plugin_model_path {
        let lock = get_or_load_plugin_session(p)?;
        let out = {
            let mut session = lock
                .lock()
                .map_err(|_| "Plugin depth session lock poisoned".to_string())?;
            crate::ort_runtime::run_session(
                &mut session,
                &input_tensor,
                &[1, 3, DEPTH_IN_W, DEPTH_IN_H],
            )?
        };
        (out, Some(lock))
    } else if let Some(active) = get_active_model("depth") {
        let lock = get_or_load_plugin_session(&active)?;
        let out = {
            let mut session = lock
                .lock()
                .map_err(|_| "Active depth session lock poisoned".to_string())?;
            crate::ort_runtime::run_session(
                &mut session,
                &input_tensor,
                &[1, 3, DEPTH_IN_W, DEPTH_IN_H],
            )?
        };
        (out, Some(lock))
    } else {
        // Use cached bundled Depth Anything V2 session
        let lock = BUNDLED_DEPTH_SESSION
            .get_or_init(|| {
                crate::ort_runtime::create_session(BUNDLED_DEPTH_MODEL).map(std::sync::Mutex::new)
            })
            .as_ref()
            .map_err(Clone::clone)?;
        let mut session = lock
            .lock()
            .map_err(|_| "Bundled depth session lock poisoned".to_string())?;
        let out = crate::ort_runtime::run_session(
            &mut session,
            &input_tensor,
            &[1, 3, DEPTH_IN_W, DEPTH_IN_H],
        )?;
        (out, None)
    };

    // Accept the standard DEPTH_IN_W x DEPTH_IN_H plane or any square depth map
    // returned by community plugins (e.g. 256x256, 384x384, 518x518).
    let out_side = (raw_output.len() as f64).sqrt().round() as usize;
    if raw_output.is_empty() || out_side * out_side != raw_output.len() {
        return Err(format!(
            "Depth model output shape mismatch: got {} values, expected square plane (e.g. {}x{})",
            raw_output.len(),
            DEPTH_IN_W,
            DEPTH_IN_H
        ));
    }

    // Flip test-time augmentation (TTA) for high-precision inference (target_w >= 1024):
    // Invert horizontal disparity, run second forward pass, unflip, and average.
    // Suppresses asymmetrical model biases and stabilizes subject boundary transitions.
    if target_w >= 1024 {
        let flipped_tensor = flip_horizontal_chw(&input_tensor, 3, DEPTH_IN_W, DEPTH_IN_H);
        let flipped_raw = if let Some(lock) = cached_plugin_lock {
            if let Ok(mut session) = lock.lock() {
                crate::ort_runtime::run_session(
                    &mut session,
                    &flipped_tensor,
                    &[1, 3, DEPTH_IN_W, DEPTH_IN_H],
                )
                .ok()
            } else {
                None
            }
        } else if let Some(lock) = BUNDLED_DEPTH_SESSION.get() {
            if let Ok(Ok(mut session)) = lock.as_ref().map(|l| l.lock()) {
                crate::ort_runtime::run_session(
                    &mut session,
                    &flipped_tensor,
                    &[1, 3, DEPTH_IN_W, DEPTH_IN_H],
                )
                .ok()
            } else {
                None
            }
        } else {
            None
        };

        if let Some(flipped) = flipped_raw {
            if flipped.len() == raw_output.len() {
                let unflipped = unflip_horizontal_hw(&flipped, out_side, out_side);
                for i in 0..raw_output.len() {
                    raw_output[i] = 0.5 * (raw_output[i] + unflipped[i]);
                }
            }
        }
    }

    // Extract active unpadded letterbox region (scaled when plugin outputs a different square size).
    let (crop_x, crop_y, crop_w, crop_h) = if out_side == DEPTH_IN_W {
        (pad_x, pad_y, scaled_w, scaled_h)
    } else {
        let sx = out_side as f32 / DEPTH_IN_W as f32;
        let sy = out_side as f32 / DEPTH_IN_H as f32;
        let cx = (pad_x as f32 * sx).round().min((out_side - 1) as f32) as usize;
        let cy = (pad_y as f32 * sy).round().min((out_side - 1) as f32) as usize;
        let cw = (scaled_w as f32 * sx).round().max(1.0) as usize;
        let ch = (scaled_h as f32 * sy).round().max(1.0) as usize;
        (cx, cy, cw.min(out_side - cx), ch.min(out_side - cy))
    };
    let mut active_raw = Vec::with_capacity(crop_w * crop_h);
    for y in 0..crop_h {
        let row_start = (crop_y + y) * out_side + crop_x;
        active_raw.extend_from_slice(&raw_output[row_start..row_start + crop_w]);
    }

    // Robust percentile normalization (2nd and 98th percentiles) to discard neural disparity outliers
    let mut finite_vals: Vec<f32> = active_raw
        .iter()
        .copied()
        .filter(|v| v.is_finite())
        .collect();
    let (p2, p98) = if finite_vals.len() >= 100 {
        let n = finite_vals.len();
        let idx_p2 = (n as f32 * 0.02) as usize;
        let idx_p98 = ((n as f32 * 0.98) as usize).min(n - 1);
        finite_vals.select_nth_unstable_by(idx_p2, |a, b| {
            a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Less)
        });
        let p2_val = finite_vals[idx_p2];
        finite_vals[idx_p2..].select_nth_unstable_by(idx_p98 - idx_p2, |a, b| {
            a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Less)
        });
        let p98_val = finite_vals[idx_p98];
        (p2_val, p98_val)
    } else {
        let mut min_val = f32::INFINITY;
        let mut max_val = f32::NEG_INFINITY;
        for &v in &finite_vals {
            if v < min_val {
                min_val = v;
            }
            if v > max_val {
                max_val = v;
            }
        }
        (min_val, max_val)
    };

    let span = (p98 - p2).max(1e-5);
    // Depth Anything V2 outputs relative inverse depth (disparity): larger
    // values correspond to closer foreground objects, smaller values to distant
    // background. Invert to ApertureX's convention (0.0 = near, 1.0 = far).
    let active_depth: Vec<f32> = active_raw
        .iter()
        .map(|&d| (1.0 - ((d.clamp(p2, p98) - p2) / span)).clamp(0.0, 1.0))
        .collect();

    // Use fast guided upsampling against the target-resolution RGB guide so
    // fine hair strands, cups, and gaps between people align with RGB edges
    // on both preview (<=1024) and full-resolution export.
    let upsampled =
        if target_w == src_w && target_h == src_h && rgba.len() >= target_w * target_h * 4 {
            guided_upsample_depth(
                &active_depth,
                crop_w,
                crop_h,
                rgba,
                target_w,
                target_h,
                4,
                1e-4,
            )
        } else if rgba.len() >= src_w * src_h * 4 && target_w <= 2048 && target_h <= 2048 {
            let guide = resize_rgba_bilinear(rgba, src_w, src_h, target_w, target_h);
            guided_upsample_depth(
                &active_depth,
                crop_w,
                crop_h,
                &guide,
                target_w,
                target_h,
                4,
                1e-4,
            )
        } else {
            resize_mask(&active_depth, crop_w, crop_h, target_w, target_h)
        };
    Ok(suppress_depth_outliers(&upsampled, target_w, target_h))
}

/// Suppresses isolated 1–2 px depth outliers (e.g. glossy sky reflections on
/// metallic surfaces) using a 3x3 median spike clamp while preserving real edges.
pub fn suppress_depth_outliers(depth: &[f32], w: usize, h: usize) -> Vec<f32> {
    if w < 3 || h < 3 || depth.len() != w * h {
        return depth.to_vec();
    }
    let mut out = depth.to_vec();
    for y in 1..(h - 1) {
        for x in 1..(w - 1) {
            let mut win = [0.0f32; 9];
            let mut k = 0usize;
            for dy in -1isize..=1 {
                for dx in -1isize..=1 {
                    let ni = (y as isize + dy) as usize * w + (x as isize + dx) as usize;
                    win[k] = depth[ni];
                    k += 1;
                }
            }
            win.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
            let med = win[4];
            let ci = y * w + x;
            // Only clamp true isolated spikes (e.g. 1–2 px glossy reflections) where
            // at least 6 of 9 window pixels cluster around `med`, leaving corners of
            // real objects/subjects untouched.
            let near_med_count = win.iter().filter(|&&v| (v - med).abs() < 0.08).count();
            if near_med_count >= 6 && (depth[ci] - med).abs() > 0.12 {
                out[ci] = med;
            }
        }
    }
    out
}

/// Softly fuses U²-NetP subject saliency into the depth map without creating
/// a hard cutoff cliff that shears off adjacent foreground objects.
pub fn smooth_u2netp_depth_fusion(depth: &mut [f32], subj: &[f32]) {
    if depth.len() != subj.len() {
        return;
    }
    let mut fg_depths: Vec<f32> = subj
        .iter()
        .zip(depth.iter())
        .filter(|(&a, _)| a > 0.65)
        .map(|(_, &d)| d)
        .collect();
    if fg_depths.len() < 16 {
        return;
    }
    let mid = fg_depths.len() / 2;
    fg_depths.select_nth_unstable_by(mid, |a, b| {
        a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal)
    });
    let fg_median = fg_depths[mid];
    for (d, &a) in depth.iter_mut().zip(subj.iter()) {
        let diff = (*d - fg_median).abs();
        if a > 0.25 && diff < 0.24 {
            let t = ((a - 0.25) / 0.60).clamp(0.0, 1.0);
            let s = t * t * (3.0 - 2.0 * t);
            let dist_w = (1.0 - (diff / 0.24).powi(2)).clamp(0.0, 1.0);
            let w = s * dist_w * 0.25;
            *d = (*d * (1.0 - w) + fg_median * w).clamp(0.0, 1.0);
        }
    }
}

/// Runs YuNet face detection on `rgba` and returns `(focal_point, focal_range)`
/// spanning all detected faces when >1 face is found; returns `None` for 0–1 faces.
pub fn compute_multi_face_focus(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    depth_map: &[f32],
    dw: usize,
    dh: usize,
    margin: f32,
) -> Option<(f32, f32)> {
    #[cfg(feature = "ai")]
    {
        if src_w >= 8 && src_h >= 8 {
            if let Ok(faces) = crate::yunet::detect(rgba, src_w, src_h) {
                if faces.len() > 1 {
                    let api_faces: Vec<crate::api::mask::DetectedFace> = faces
                        .iter()
                        .map(|f| {
                            let x = (f.x / src_w as f32).clamp(0.0, 1.0);
                            let y = (f.y / src_h as f32).clamp(0.0, 1.0);
                            let w = (f.w / src_w as f32).clamp(0.0, 1.0);
                            let h = (f.h / src_h as f32).clamp(0.0, 1.0);
                            crate::api::mask::DetectedFace {
                                x,
                                y,
                                w,
                                h,
                                score: f.score,
                                landmarks: vec![],
                                cx: (x + w * 0.5).clamp(0.0, 1.0),
                                cy: (y + h * 0.5).clamp(0.0, 1.0),
                                rx: (w * 0.55).clamp(0.02, 0.5),
                                ry: (h * 0.65).clamp(0.02, 0.5),
                            }
                        })
                        .collect();
                    return crate::blur::compute_group_focus_plane(
                        depth_map, dw, dh, &api_faces, margin,
                    );
                }
            }
        }
    }
    let _ = (rgba, src_w, src_h, depth_map, dw, dh, margin);
    None
}

pub fn resize_rgba_bilinear(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    dst_w: usize,
    dst_h: usize,
) -> Vec<u8> {
    let mut out = vec![0u8; dst_w * dst_h * 4];
    if src_w == 0 || src_h == 0 || dst_w == 0 || dst_h == 0 {
        return out;
    }
    let sx_scale = src_w as f32 / dst_w as f32;
    let sy_scale = src_h as f32 / dst_h as f32;
    for y in 0..dst_h {
        let fy = ((y as f32 + 0.5) * sy_scale - 0.5).clamp(0.0, (src_h - 1) as f32);
        let y0 = fy.floor() as usize;
        let y1 = (y0 + 1).min(src_h - 1);
        let ty = fy - y0 as f32;
        for x in 0..dst_w {
            let fx = ((x as f32 + 0.5) * sx_scale - 0.5).clamp(0.0, (src_w - 1) as f32);
            let x0 = fx.floor() as usize;
            let x1 = (x0 + 1).min(src_w - 1);
            let tx = fx - x0 as f32;
            let i00 = (y0 * src_w + x0) * 4;
            let i10 = (y0 * src_w + x1) * 4;
            let i01 = (y1 * src_w + x0) * 4;
            let i11 = (y1 * src_w + x1) * 4;
            let dst = (y * dst_w + x) * 4;
            for c in 0..4 {
                let v = (1.0 - tx) * (1.0 - ty) * rgba[i00 + c] as f32
                    + tx * (1.0 - ty) * rgba[i10 + c] as f32
                    + (1.0 - tx) * ty * rgba[i01 + c] as f32
                    + tx * ty * rgba[i11 + c] as f32;
                out[dst + c] = v.round().clamp(0.0, 255.0) as u8;
            }
        }
    }
    out
}

/// Computes a high-order continuous optical depth gradient with C2 smoothness,
/// subject focal plane estimation, radial lens curvature, and edge-preserving
/// subject/background layering. Used as the fallback when neural depth inference
/// is unavailable.
fn estimate_high_order_depth_gradient(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
) -> Result<Vec<f32>, String> {
    let subject_mask = segment_subject_mask(rgba, src_w, src_h, target_w, target_h)?;

    // Multi-scale subject strength: combine center prior with color-contrast saliency
    let mut sum_v = 0.0f32;
    let mut sum_alpha = 0.0f32;
    let inv_w = if target_w > 1 {
        1.0 / (target_w - 1) as f32
    } else {
        0.5
    };
    let inv_h = if target_h > 1 {
        1.0 / (target_h - 1) as f32
    } else {
        0.5
    };

    for y in 0..target_h {
        let v = y as f32 * inv_h;
        let row_offset = y * target_w;
        for x in 0..target_w {
            let alpha = subject_mask[row_offset + x];
            if alpha > 0.15 {
                sum_v += v * alpha;
                sum_alpha += alpha;
            }
        }
    }

    let centroid_v = if sum_alpha > 1e-3 {
        (sum_v / sum_alpha).clamp(0.0, 1.0)
    } else {
        0.5
    };

    // Cubic smoothstep optical perspective curve P(v):
    // Horizon near top (far, depth ~0.85), foreground near bottom (close, depth ~0.15)
    let p_curve = |v: f32| -> f32 {
        let t = 1.0 - v.clamp(0.0, 1.0);
        let s = t * t * (3.0 - 2.0 * t);
        0.15 + 0.70 * s
    };

    // Subject sits at its image-plane centroid depth, pulled slightly closer
    let subject_depth = (p_curve(centroid_v) * 0.60).clamp(0.18, 0.42);

    // Edge-aware depth: blur the subject mask slightly so subject boundaries
    // don't produce hard depth steps that cause blur halos.
    let blurred_mask = box_blur_mask(&subject_mask, target_w, target_h, 3);

    let mut depth = vec![0.0f32; target_w * target_h];

    for y in 0..target_h {
        let v = y as f32 * inv_h;
        let pv = p_curve(v);
        let dv = v - 0.5;
        let row_offset = y * target_w;
        for x in 0..target_w {
            let u = x as f32 * inv_w;
            let du = u - 0.5;

            // Optical radial field curvature (lens field tilt)
            let radial_curvature = 0.20 * (du * du + dv * dv);
            let background_depth = (pv + radial_curvature).clamp(0.15, 1.0);

            let subject_alpha = blurred_mask[row_offset + x];
            // Depth layering: subject plane is sharp; foreground/background fall off from it
            let layer_mix = if subject_alpha > 0.5 {
                // On subject: use subject depth with slight radial falloff
                subject_depth + 0.08 * radial_curvature
            } else if subject_alpha > 0.15 {
                // Transition zone: blend subject → background
                let t = (subject_alpha - 0.15) / 0.35;
                subject_depth * (1.0 - t) + background_depth * t
            } else {
                // Background: perspective gradient
                background_depth
            };
            depth[row_offset + x] = layer_mix.clamp(0.0, 1.0);
        }
    }

    Ok(depth)
}

/// 3x3 box blur for a float mask, used to soften subject-mask edges before
/// depth layering (reduces blur halos at subject boundaries).
fn box_blur_mask(mask: &[f32], w: usize, h: usize, radius: usize) -> Vec<f32> {
    if w == 0 || h == 0 || mask.len() < w * h {
        return mask.to_vec();
    }
    let mut out = vec![0.0f32; w * h];
    let r = radius as isize;
    for y in 0..h {
        for x in 0..w {
            let mut acc = 0.0f32;
            let mut count = 0usize;
            for dy in -r..=r {
                let ny = y as isize + dy;
                if ny < 0 || ny >= h as isize {
                    continue;
                }
                for dx in -r..=r {
                    let nx = x as isize + dx;
                    if nx < 0 || nx >= w as isize {
                        continue;
                    }
                    acc += mask[ny as usize * w + nx as usize];
                    count += 1;
                }
            }
            out[y * w + x] = if count > 0 { acc / count as f32 } else { 0.0 };
        }
    }
    out
}

/// Estimates an on-device monocular depth map from RGBA pixels.
///
/// Uses the active monocular neural depth model (e.g. Depth Anything V2) via ONNX Runtime
/// if available, or seamlessly falls back to the high-order optical depth gradient.
pub fn estimate_depth_map(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
) -> Result<Vec<f32>, String> {
    estimate_depth_map_with_plugin(rgba, src_w, src_h, target_w, target_h, None)
}

/// Estimates depth map with optional external plugin model path.
pub fn estimate_depth_map_with_plugin(
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
    plugin_model_path: Option<&str>,
) -> Result<Vec<f32>, String> {
    if src_w < 4
        || src_h < 4
        || target_w == 0
        || target_h == 0
        || target_w > 16384
        || target_h > 16384
    {
        return Err(
            "Invalid depth estimation dimensions (min src 4x4, max target 16384x16384)".into(),
        );
    }

    // Priority 1: Check embedded container depth metadata (JPEG GDepth, Apple disparity, ISO-BMFF)
    // before running compute-heavy neural inference.
    if let Some((depth_u8, dw, dh)) = crate::exif::extract_embedded_depth(rgba) {
        let f32_depth: Vec<f32> = depth_u8
            .iter()
            .map(|&b| 1.0 - (b as f32 / 255.0)) // GDepth 255 is nearest; normalize to lower = closer
            .collect();
        let resized = resize_mask(&f32_depth, dw, dh, target_w, target_h);
        return Ok(resized);
    }

    crate::validate::validate_rgba(rgba, src_w as u32, src_h as u32)?;

    #[cfg(feature = "ai")]
    if src_w >= 48 && src_h >= 48 {
        match try_neural_depth_inference(rgba, src_w, src_h, target_w, target_h, plugin_model_path)
        {
            Ok(mut depth) => {
                // Fuse YuNet face detections + U²-NetP subject saliency so people
                // and primary subjects form cohesive, halo-free focal planes.
                if src_w >= 8 && src_h >= 8 {
                    if let Ok(faces) = crate::yunet::detect(rgba, src_w, src_h) {
                        if !faces.is_empty() {
                            let api_faces: Vec<crate::api::mask::DetectedFace> = faces
                                .iter()
                                .map(|f| {
                                    let x = (f.x / src_w as f32).clamp(0.0, 1.0);
                                    let y = (f.y / src_h as f32).clamp(0.0, 1.0);
                                    let w = (f.w / src_w as f32).clamp(0.0, 1.0);
                                    let h = (f.h / src_h as f32).clamp(0.0, 1.0);
                                    crate::api::mask::DetectedFace {
                                        x,
                                        y,
                                        w,
                                        h,
                                        score: f.score,
                                        landmarks: vec![],
                                        cx: (x + w * 0.5).clamp(0.0, 1.0),
                                        cy: (y + h * 0.5).clamp(0.0, 1.0),
                                        rx: (w * 0.55).clamp(0.02, 0.5),
                                        ry: (h * 0.65).clamp(0.02, 0.5),
                                    }
                                })
                                .collect();
                            crate::blur::fuse_face_depth_plateau(
                                &mut depth, target_w, target_h, &api_faces,
                            );
                        }
                    }
                }
                if target_w <= 2048 && target_h <= 2048 {
                    if let Ok(subj) = crate::u2netp::U2NetpSegmenter
                        .segment(rgba, src_w, src_h, target_w, target_h)
                    {
                        if subj.len() == depth.len() {
                            smooth_u2netp_depth_fusion(&mut depth, &subj);
                        }
                    }
                }
                return Ok(depth);
            }
            Err(err) => {
                crate::api::logging::record_engine_error(
                    "Neural depth inference unavailable; falling back to optical depth gradient",
                    &err,
                );
            }
        }
    }

    #[cfg(not(feature = "ai"))]
    let _ = plugin_model_path;

    estimate_high_order_depth_gradient(rgba, src_w, src_h, target_w, target_h)
}

/// Estimates depth map prioritizing embedded GDepth/disparity container metadata
/// over neural inference and optical depth gradient.
pub fn estimate_depth_map_with_container(
    container_bytes: Option<&[u8]>,
    rgba: &[u8],
    src_w: usize,
    src_h: usize,
    target_w: usize,
    target_h: usize,
    plugin_model_path: Option<&str>,
) -> Result<Vec<f32>, String> {
    if let Some(bytes) = container_bytes {
        if let Some((depth_u8, dw, dh)) = crate::exif::extract_embedded_depth(bytes) {
            let f32_depth: Vec<f32> = depth_u8.iter().map(|&b| 1.0 - (b as f32 / 255.0)).collect();
            let resized = resize_mask(&f32_depth, dw, dh, target_w, target_h);
            return Ok(resized);
        }
    }

    estimate_depth_map_with_plugin(rgba, src_w, src_h, target_w, target_h, plugin_model_path)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_preprocess_image_tiny_tensor() {
        // 2x2 image:
        // (0,0): red (255, 0, 0)
        // (1,0): green (0, 255, 0)
        // (0,1): blue (0, 0, 255)
        // (1,1): white (255, 255, 255)
        let rgba = vec![
            255, 0, 0, 255, // (0,0)
            0, 255, 0, 255, // (1,0)
            0, 0, 255, 255, // (0,1)
            255, 255, 255, 255, // (1,1)
        ];

        let mean = [0.0, 0.0, 0.0];
        let std = [1.0, 1.0, 1.0];

        let tensor = preprocess_image_chw(&rgba, 2, 2, 2, 2, &mean, &std);
        assert_eq!(tensor.len(), 3 * 4);

        // Plane 0 (Red channel):
        // (0,0)=1.0, (1,0)=0.0, (0,1)=0.0, (1,1)=1.0
        assert!((tensor[0] - 1.0).abs() < 1e-4);
        assert!(tensor[1].abs() < 1e-4);
        assert!(tensor[2].abs() < 1e-4);
        assert!((tensor[3] - 1.0).abs() < 1e-4);

        // Plane 1 (Green channel):
        // (0,0)=0.0, (1,0)=1.0, (0,1)=0.0, (1,1)=1.0
        assert!(tensor[4].abs() < 1e-4);
        assert!((tensor[5] - 1.0).abs() < 1e-4);
        assert!(tensor[6].abs() < 1e-4);
        assert!((tensor[7] - 1.0).abs() < 1e-4);

        // Plane 2 (Blue channel):
        // (0,0)=0.0, (1,0)=0.0, (0,1)=1.0, (1,1)=1.0
        assert!(tensor[8].abs() < 1e-4);
        assert!(tensor[9].abs() < 1e-4);
        assert!((tensor[10] - 1.0).abs() < 1e-4);
        assert!((tensor[11] - 1.0).abs() < 1e-4);
    }

    #[test]
    fn test_resize_mask_bilinear() {
        let mask = vec![0.0, 1.0, 0.0, 1.0]; // 2x2
        let resized = resize_mask(&mask, 2, 2, 3, 3);
        assert_eq!(resized.len(), 9);

        // (0,0) is 0.0, (2,0) is 1.0, middle (1,0) should be 0.5
        assert!((resized[0] - 0.0).abs() < 1e-4);
        assert!((resized[1] - 0.5).abs() < 1e-4);
        assert!((resized[2] - 1.0).abs() < 1e-4);
    }

    #[test]
    fn test_saliency_segmenter_iou_golden() {
        let w = 40;
        let h = 40;
        let mut rgba = vec![30u8; w * h * 4]; // Dark background (30)

        // Draw bright salient subject in center (x: 12..28, y: 12..28)
        let mut ground_truth = vec![0.0f32; 32 * 32];
        for y in 0..h {
            for x in 0..w {
                if (12..28).contains(&x) && (12..28).contains(&y) {
                    let idx = (y * w + x) * 4;
                    rgba[idx] = 230;
                    rgba[idx + 1] = 220;
                    rgba[idx + 2] = 210;
                    rgba[idx + 3] = 255;
                }
            }
        }

        for y in 0..32 {
            let vy = (y as f32 + 0.5) / 32.0;
            for x in 0..32 {
                let ux = (x as f32 + 0.5) / 32.0;
                if (0.3..=0.7).contains(&ux) && (0.3..=0.7).contains(&vy) {
                    ground_truth[y * 32 + x] = 1.0;
                }
            }
        }

        let segmenter = SaliencySegmenter {};
        let mask = segmenter
            .segment(&rgba, w, h, 32, 32)
            .expect("segmentation succeeded");
        assert_eq!(mask.len(), 32 * 32);

        let iou = compute_iou(&mask, &ground_truth, 0.5);
        assert!(
            iou >= 0.70,
            "Golden IoU must exceed 0.70 threshold, got: {iou}"
        );
    }

    #[test]
    fn test_saliency_segmenter_background_inverted_iou_golden() {
        let w = 40;
        let h = 40;
        let mut rgba = vec![30u8; w * h * 4];

        for y in 12..28 {
            for x in 12..28 {
                let idx = (y * w + x) * 4;
                rgba[idx] = 230;
                rgba[idx + 1] = 220;
                rgba[idx + 2] = 210;
                rgba[idx + 3] = 255;
            }
        }

        let mut bg_ground_truth = vec![1.0f32; 32 * 32];
        for y in 0..32 {
            let vy = (y as f32 + 0.5) / 32.0;
            for x in 0..32 {
                let ux = (x as f32 + 0.5) / 32.0;
                if (0.3..=0.7).contains(&ux) && (0.3..=0.7).contains(&vy) {
                    bg_ground_truth[y * 32 + x] = 0.0;
                }
            }
        }

        let segmenter = SaliencySegmenter {};
        let mask = segmenter
            .segment(&rgba, w, h, 32, 32)
            .expect("segmentation succeeded");

        let inverted_mask: Vec<f32> = mask.iter().map(|&a| 1.0 - a).collect();
        let bg_iou = compute_iou(&inverted_mask, &bg_ground_truth, 0.5);
        assert!(
            bg_iou >= 0.70,
            "Background inverted IoU must exceed 0.70 threshold, got: {bg_iou}"
        );
    }

    #[test]
    fn test_segmenter_trait_object_dispatch() {
        let segmenter: Box<dyn Segmenter> = Box::new(SaliencySegmenter {});
        let rgba = vec![50u8; 16 * 16 * 4];
        let res = segmenter.segment(&rgba, 16, 16, 8, 8);
        assert!(res.is_ok());
        assert_eq!(res.unwrap().len(), 64);
    }

    #[test]
    fn test_estimate_depth_map_produces_calibrated_plane() {
        let w = 32;
        let h = 32;
        let mut rgba = vec![20u8; w * h * 4];

        // Central bright subject
        for y in 10..22 {
            for x in 10..22 {
                let idx = (y * w + x) * 4;
                rgba[idx] = 220;
                rgba[idx + 1] = 200;
                rgba[idx + 2] = 190;
                rgba[idx + 3] = 255;
            }
        }

        let depth = estimate_depth_map(&rgba, w, h, 16, 16).expect("depth estimation succeeded");
        assert_eq!(depth.len(), 16 * 16);

        // All depths in [0.0, 1.0]
        for &d in &depth {
            assert!((0.0..=1.0).contains(&d));
        }

        // Center subject depth should be closer (lower depth) than corner background
        let center_depth = depth[8 * 16 + 8];
        let corner_depth = depth[0];
        assert!(
            center_depth < corner_depth,
            "Center subject ({center_depth}) should be closer than distant corner ({corner_depth})"
        );
    }

    #[test]
    fn test_estimate_depth_map_accepts_target_greater_than_2048() {
        let rgba = vec![128u8; 16 * 16 * 4];
        let depth = estimate_depth_map(&rgba, 16, 16, 2400, 1600);
        assert!(
            depth.is_ok(),
            "Target dimension > 2048 should not be rejected: {:?}",
            depth.err()
        );
        assert_eq!(depth.unwrap().len(), 2400 * 1600);
    }

    #[test]
    fn test_guided_upsample_depth_preserves_edges() {
        let low_res = vec![0.1f32, 0.9f32]; // 2x1 low-res depth
        let (tw, th) = (16, 2);
        // RGBA guide with vertical edge: left half is dark (RGB 20), right half is bright (RGB 220)
        let mut target_rgba = vec![20u8; tw * th * 4];
        for y in 0..th {
            for x in 8..tw {
                let idx = (y * tw + x) * 4;
                target_rgba[idx] = 220;
                target_rgba[idx + 1] = 220;
                target_rgba[idx + 2] = 220;
            }
        }
        let upsampled = guided_upsample_depth(&low_res, 2, 1, &target_rgba, tw, th, 2, 0.01);
        assert_eq!(upsampled.len(), tw * th);
        assert!(
            upsampled[2] < 0.35,
            "Left of edge should be close to near depth: got {}",
            upsampled[2]
        );
        assert!(
            upsampled[14] > 0.65,
            "Right of edge should be close to far depth: got {}",
            upsampled[14]
        );
    }

    #[test]
    fn test_preprocess_image_letterbox_aspect_ratio_padding() {
        // 4x2 image (2:1 aspect ratio)
        let rgba = vec![255u8; 4 * 2 * 4];
        let mean = [0.0, 0.0, 0.0];
        let std = [1.0, 1.0, 1.0];

        // Canvas 6x6
        let (tensor, scaled_w, scaled_h, pad_x, pad_y) =
            preprocess_image_chw_letterbox(&rgba, 4, 2, 6, 6, &mean, &std);

        assert_eq!(scaled_w, 6);
        assert_eq!(scaled_h, 3);
        assert_eq!(pad_x, 0);
        assert_eq!(pad_y, 1);
        assert_eq!(tensor.len(), 3 * 6 * 6);

        // Plane 0:
        // Row 0 is pad_y=0, so it's letterbox padding -> should be 0.0
        for &val in tensor.iter().take(6) {
            assert_eq!(val, 0.0);
        }
        // Row 1..=3 is the active image -> should be 1.0 (255 / 255.0)
        for y in 1..=3 {
            for &val in &tensor[y * 6..y * 6 + 6] {
                assert!((val - 1.0).abs() < 1e-4);
            }
        }
        // Row 4..=5 is letterbox padding -> should be 0.0
        for y in 4..6 {
            for &val in &tensor[y * 6..y * 6 + 6] {
                assert_eq!(val, 0.0);
            }
        }
    }

    #[test]
    fn test_flip_horizontal_chw_and_unflip_roundtrip() {
        let (c, w, h) = (2, 3, 2);
        let mut tensor = vec![0.0f32; c * w * h];
        for (i, val) in tensor.iter_mut().enumerate() {
            *val = i as f32;
        }

        let flipped = flip_horizontal_chw(&tensor, c, w, h);
        assert_eq!(flipped.len(), tensor.len());
        // Row 0 of channel 0: original [0, 1, 2], flipped [2, 1, 0]
        assert_eq!(flipped[0], 2.0);
        assert_eq!(flipped[1], 1.0);
        assert_eq!(flipped[2], 0.0);

        // Unflip channel 0
        let unflipped = unflip_horizontal_hw(&flipped[..w * h], w, h);
        assert_eq!(unflipped, tensor[..w * h]);
    }

    #[test]
    fn test_estimate_depth_map_with_container_embedded_priority() {
        let dummy_rgba = vec![128u8; 8 * 8 * 4];
        // Without container: optical gradient
        let fallback = estimate_depth_map_with_container(None, &dummy_rgba, 8, 8, 4, 4, None)
            .expect("fallback depth");
        assert_eq!(fallback.len(), 16);

        // With mock container containing non-embedded bytes: falls back
        let non_depth_container = vec![0u8; 32];
        let fallback2 = estimate_depth_map_with_container(
            Some(&non_depth_container),
            &dummy_rgba,
            8,
            8,
            4,
            4,
            None,
        )
        .expect("fallback depth");
        assert_eq!(fallback2.len(), 16);
    }

    #[test]
    fn test_try_neural_denoise_fallback_and_bounds() {
        let dummy_rgba = vec![200u8; 16 * 16 * 4];
        // Zero amount is no-op
        let res_zero = try_neural_denoise(&dummy_rgba, 16, 16, 0.0).expect("zero amount");
        assert_eq!(res_zero, dummy_rgba);

        // When no neural model is registered, returns Err (allowing caller to use spatial fallback)
        let res_no_model = try_neural_denoise(&dummy_rgba, 16, 16, 0.5);
        assert!(res_no_model.is_err());
    }

    #[cfg(feature = "ai")]
    #[test]
    fn test_depth_anything_v2_near_is_lower_than_far() {
        // Outdoor scene with clear sky at top (far) and textured foreground at bottom-center (near).
        let (w, h) = (128usize, 128usize);
        let mut rgba = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let idx = (y * w + x) * 4;
                if y < 48 {
                    // Clear sky gradient (far)
                    rgba[idx] = 110;
                    rgba[idx + 1] = 165;
                    rgba[idx + 2] = 235;
                } else if y > 72 && x > 36 && x < 92 {
                    // High-contrast textured foreground subject (near)
                    let checker = (((x / 4) + (y / 4)) % 2) as u8;
                    rgba[idx] = if checker == 0 { 220 } else { 40 };
                    rgba[idx + 1] = if checker == 0 { 160 } else { 30 };
                    rgba[idx + 2] = if checker == 0 { 120 } else { 25 };
                } else {
                    // Midground ground plane
                    rgba[idx] = 75;
                    rgba[idx + 1] = 110;
                    rgba[idx + 2] = 65;
                }
                rgba[idx + 3] = 255;
            }
        }
        let depth = try_neural_depth_inference(&rgba, w, h, w, h, None)
            .expect("bundled Depth Anything V2 inference");
        let sky_avg: f32 = (10..30)
            .flat_map(|y| (40..88).map(move |x| (x, y)))
            .map(|(x, y)| depth[y * w + x])
            .sum::<f32>()
            / (20.0 * 48.0);
        let fg_avg: f32 = (80..112)
            .flat_map(|y| (44..84).map(move |x| (x, y)))
            .map(|(x, y)| depth[y * w + x])
            .sum::<f32>()
            / (32.0 * 40.0);
        assert!(
            fg_avg < sky_avg,
            "Expected near foreground ({fg_avg:.3}) < far sky ({sky_avg:.3}) per Depth Anything V2 disparity inversion"
        );
    }

    #[test]
    fn test_segment_task_mask_rejects_unknown_and_missing_plugin_tasks() {
        let rgba = vec![128u8; 8 * 8 * 4];
        assert!(segment_task_mask("unknown_task", &rgba, 8, 8, 8, 8).is_err());
        assert!(segment_task_mask("hair", &rgba, 8, 8, 8, 8).is_err());
        assert!(segment_task_mask("sky", &rgba, 8, 8, 8, 8).is_err());
    }

    #[test]
    fn test_upscale_and_inpaint_slots_validate_active_model_and_inputs() {
        let rgba = vec![128u8; 8 * 8 * 4];
        let mask = vec![255u8; 8 * 8];
        // When no model is active, both return clear Err (so retouch falls back cleanly)
        set_active_model("upscale", "");
        set_active_model("inpaint", "");
        assert!(try_neural_upscale(&rgba, 8, 8, 2).is_err());
        assert!(try_neural_inpaint(&rgba, &mask, 8, 8).is_err());
        // Invalid buffer dimensions rejected
        assert!(try_neural_upscale(&[], 8, 8, 2).is_err());
        assert!(try_neural_inpaint(&rgba, &[], 8, 8).is_err());
    }

    #[test]
    fn refine_letterboxed_mask_recovers_clothing_and_unletterboxes_portrait() {
        // Tall 10x20 portrait letterboxed into a 20x20 square (scaled_w=10, scaled_h=20, pad_x=5, pad_y=0)
        let mut raw = vec![0.0f32; 20 * 20];
        let mut rgba = vec![30u8; 10 * 20 * 4];
        for y in 0..20 {
            for x in 0..10 {
                let idx = (y * 10 + x) * 4;
                if (2..8).contains(&x) && (2..18).contains(&y) {
                    rgba[idx] = 190;
                    rgba[idx + 1] = 160;
                    rgba[idx + 2] = 140;
                    // Face (top) = 1.0, shirt/pants (lower) = 0.35
                    raw[y * 20 + (5 + x)] = if y < 7 { 1.0 } else { 0.35 };
                }
            }
        }
        let refined =
            refine_letterboxed_mask(&raw, 20, 20, 10, 20, 5, 0, &rgba, 10, 20, 10, 20).unwrap();
        assert_eq!(refined.len(), 200);
        let clothing_score = refined[14 * 10 + 5];
        let bg_score = refined[0];
        assert!(
            clothing_score > 0.50,
            "Lower-salience clothing (0.35 raw) must be lifted above 0.50: {clothing_score}"
        );
        assert!(bg_score < 0.15, "Background must stay near 0: {bg_score}");
    }

    #[test]
    fn suppress_depth_outliers_removes_reflective_spike() {
        let w = 7usize;
        let h = 7usize;
        let mut depth = vec![0.25f32; w * h];
        // Isolated glossy reflection spike in the middle of the tank plane
        depth[3 * w + 3] = 0.95;
        let cleaned = suppress_depth_outliers(&depth, w, h);
        assert!(
            (cleaned[3 * w + 3] - 0.25).abs() < 0.05,
            "isolated reflective spike should be clamped to ~0.25, got {}",
            cleaned[3 * w + 3]
        );
    }

    #[test]
    fn smooth_u2netp_depth_fusion_avoids_hard_cutoff_cliff() {
        let mut depth = vec![0.35f32; 32];
        let mut subj = vec![0.80f32; 32];
        // Two adjacent pixels straddling the old 0.55 cutoff with identical initial depth 0.35
        // while foreground median is 0.20.
        for i in 0..20 {
            depth[i] = 0.20;
            subj[i] = 0.90;
        }
        subj[20] = 0.56;
        subj[21] = 0.54;
        depth[20] = 0.35;
        depth[21] = 0.35;
        smooth_u2netp_depth_fusion(&mut depth, &subj);
        let cliff = (depth[20] - depth[21]).abs();
        assert!(
            cliff < 0.01,
            "depth transition across a=0.56/0.54 must be smooth, got cliff={cliff:.4} ({} vs {})",
            depth[20],
            depth[21]
        );
    }

    #[test]
    fn compute_multi_face_focus_returns_none_on_blank_frame() {
        let rgba = vec![128u8; 32 * 32 * 4];
        let depth = vec![0.4f32; 32 * 32];
        assert!(compute_multi_face_focus(&rgba, 32, 32, &depth, 32, 32, 0.12).is_none());
    }
}
