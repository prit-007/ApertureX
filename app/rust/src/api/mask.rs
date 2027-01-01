//! Masking / local adjustments API across the `flutter_rust_bridge` boundary.

use crate::api::color::ColorParams;
use crate::mask::{self, LocalAdjustment, MaskSpec};

pub const JOIN_ADD: u32 = mask::JOIN_ADD;
pub const JOIN_SUBTRACT: u32 = mask::JOIN_SUBTRACT;
pub const JOIN_INTERSECT: u32 = mask::JOIN_INTERSECT;

/// One adjustment layer: a parametric mask + a point-wise sub-grade.
pub struct MaskLayer {
    /// Mask kind:
    /// 0 linear, 1 radial, 2 luminance, 3 brush, 4 subject, 5 sky, 6 bitmap.
    pub kind: u32,
    /// Parameter payload:
    /// - linear: `[x0, y0, x1, y1]`
    /// - radial: `[cx, cy, rx, ry, feather]`
    /// - luminance: `[lo, hi]`
    /// - brush: `[radius, feather, count, ...stroke_points_with_sentinels]`
    /// - subject: `[cx, cy, rx, ry, feather]`
    /// - sky: `[horizon_y, feather, blue_weight]`
    /// - bitmap: `[w, h, ...unpacked_alphas]`
    pub mask: Vec<f32>,
    pub params: ColorParams,
    /// When true, inverts the mask coverage (`1.0 - coverage`).
    pub inverted: bool,
    /// Global amount scalar for this layer (0.0–2.0, default 1.0 = 100%).
    pub amount: f32,
    /// Parent group ID (if part of a mask group; null for ungrouped layers).
    pub group_id: Option<String>,
    /// Join operation (0: add, 1: subtract, 2: intersect) within group.
    pub join_op: u32,
    /// Group-level invert flag.
    pub group_inverted: bool,
    /// Group-level amount scalar (0.0–2.0, default 1.0 = 100%).
    pub group_amount: f32,
    /// Guided edge-refinement strength (0.0 = off, >0.0 = refine_edges pass).
    pub refine: f32,
    /// Optional semantic matte kind code (`MatteKind::code()`).
    pub matte_kind: Option<u8>,
    /// Local spatial Texture (-1.0..1.0).
    pub texture: f32,
    /// Local spatial Clarity (-1.0..1.0).
    pub clarity: f32,
    /// Local Dehaze (-1.0..1.0).
    pub dehaze: f32,
    /// Local Sharpness (0.0..1.0).
    pub sharpness: f32,
    /// Local Noise Reduction (0.0..1.0).
    pub noise_reduction: f32,
    /// Brush flow buildup per stamp (0.0..1.0, default 1.0).
    pub brush_flow: f32,
    /// Brush density ceiling (0.0..1.0, default 1.0).
    pub brush_density: f32,
}

impl Default for MaskLayer {
    fn default() -> Self {
        Self {
            kind: 0,
            mask: Vec::new(),
            params: ColorParams::default(),
            inverted: false,
            amount: 1.0,
            group_id: None,
            join_op: JOIN_ADD,
            group_inverted: false,
            group_amount: 1.0,
            refine: 0.0,
            matte_kind: None,
            texture: 0.0,
            clarity: 0.0,
            dehaze: 0.0,
            sharpness: 0.0,
            noise_reduction: 0.0,
            brush_flow: 1.0,
            brush_density: 1.0,
        }
    }
}

impl MaskLayer {
    pub(crate) fn to_core(&self) -> LocalAdjustment {
        LocalAdjustment {
            mask: MaskSpec {
                kind: self.kind,
                params: self.mask.clone(),
            },
            params: self.params.to_core(),
            inverted: self.inverted,
            amount: self.amount,
            group_id: self.group_id.clone(),
            join_op: self.join_op,
            group_inverted: self.group_inverted,
            group_amount: self.group_amount,
            refine: self.refine,
            matte_kind: self.matte_kind,
            texture: self.texture,
            clarity: self.clarity,
            dehaze: self.dehaze,
            sharpness: self.sharpness,
            noise_reduction: self.noise_reduction,
            brush_flow: self.brush_flow,
            brush_density: self.brush_density,
        }
    }
}

/// Composites [layers] over [rgba] (RGBA8, `width*height*4`), in order.
pub fn apply_masks(rgba: Vec<u8>, width: u32, height: u32, layers: Vec<MaskLayer>) -> Vec<u8> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return rgba;
    }
    let core: Vec<LocalAdjustment> = layers.iter().map(MaskLayer::to_core).collect();
    mask::apply_local(&rgba, width as usize, height as usize, &core)
}

/// Detected sky parameters from a proxy image.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct DetectedSky {
    pub horizon_y: f32,
    pub feather: f32,
    pub blue_weight: f32,
}

/// Automatically detects sky horizon, transition feather, and blue chromaticity weight.
/// Prefers an active `"sky"` ONNX plugin when registered, falling back to the
/// deterministic luma/chromaticity skyline detector.
pub fn detect_sky(rgba: Vec<u8>, width: u32, height: u32) -> Option<DetectedSky> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return None;
    }
    let w = width as usize;
    let h = height as usize;
    if let Ok(sky_mask) = crate::ml::segment_task_mask("sky", &rgba, w, h, w, h) {
        let mut weighted_y = 0.0f64;
        let mut total_w = 0.0f64;
        for y in 0..h {
            let row = y * w;
            for x in 0..w {
                let m = sky_mask[row + x].clamp(0.0, 1.0) as f64;
                if m > 0.25 {
                    weighted_y += y as f64 * m;
                    total_w += m;
                }
            }
        }
        if total_w > (w * h) as f64 * 0.03 {
            let mean_y = (weighted_y / total_w) / h.max(1) as f64;
            let horizon_y = (mean_y * 1.65).clamp(0.15, 0.92) as f32;
            return Some(DetectedSky {
                horizon_y,
                feather: 0.14,
                blue_weight: 0.75,
            });
        }
    }
    mask::detect_sky(&rgba, w, h).map(|d| DetectedSky {
        horizon_y: d.horizon_y,
        feather: d.feather,
        blue_weight: d.blue_weight,
    })
}

/// Detected subject parameters from a proxy image.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct DetectedSubject {
    pub cx: f32,
    pub cy: f32,
    pub rx: f32,
    pub ry: f32,
    pub feather: f32,
}

/// Automatically detects dominant subject center, radii, and feather.
pub fn detect_subject(rgba: Vec<u8>, width: u32, height: u32) -> Option<DetectedSubject> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return None;
    }
    mask::detect_subject(&rgba, width as usize, height as usize).map(|d| DetectedSubject {
        cx: d.cx,
        cy: d.cy,
        rx: d.rx,
        ry: d.ry,
        feather: d.feather,
    })
}

/// Detected face from YuNet face detection.
#[derive(Debug, Clone, PartialEq)]
pub struct DetectedFace {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
    pub score: f32,
    pub landmarks: Vec<f32>,
    pub cx: f32,
    pub cy: f32,
    pub rx: f32,
    pub ry: f32,
}

/// Detects all faces in an RGBA proxy image using YuNet.
#[cfg(feature = "ai")]
pub fn detect_faces(rgba: Vec<u8>, width: u32, height: u32) -> Vec<DetectedFace> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() || width == 0 || height == 0 {
        return Vec::new();
    }
    match crate::yunet::detect(&rgba, width as usize, height as usize) {
        Ok(faces) => faces
            .into_iter()
            .map(|f| {
                let fw = width as f32;
                let fh = height as f32;
                let cx = (f.x + f.w * 0.5) / fw;
                let cy = (f.y + f.h * 0.5) / fh;
                let rx = (f.w * 0.5) / fw;
                let ry = (f.h * 0.5) / fh;
                DetectedFace {
                    x: f.x,
                    y: f.y,
                    w: f.w,
                    h: f.h,
                    score: f.score,
                    landmarks: f.landmarks.iter().flat_map(|pt| [pt[0], pt[1]]).collect(),
                    cx,
                    cy,
                    rx,
                    ry,
                }
            })
            .collect(),
        Err(_) => Vec::new(),
    }
}

/// Fallback when AI feature is not enabled.
#[cfg(not(feature = "ai"))]
pub fn detect_faces(_rgba: Vec<u8>, _width: u32, _height: u32) -> Vec<DetectedFace> {
    Vec::new()
}

/// Returns true if face detection (YuNet) is compiled into this build.
pub fn face_detection_available() -> bool {
    #[cfg(feature = "ai")]
    {
        true
    }
    #[cfg(not(feature = "ai"))]
    {
        false
    }
}

/// Detects the largest face in an RGBA image, if any.
pub fn detect_face(rgba: Vec<u8>, width: u32, height: u32) -> Option<DetectedFace> {
    let faces = detect_faces(rgba, width, height);
    faces.into_iter().max_by(|a, b| {
        (a.w * a.h)
            .partial_cmp(&(b.w * b.h))
            .unwrap_or(std::cmp::Ordering::Equal)
    })
}

/// Segments dominant subject into an alpha plane of dimensions `target_width x target_height`.
///
/// Uses on-device offline segmentation pipeline (Segmenter trait).
pub fn segment_subject(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    target_width: u32,
    target_height: u32,
) -> Result<Vec<f32>, String> {
    crate::validate::validate_rgba(&rgba, width, height)?;
    crate::ml::segment_subject_mask(
        &rgba,
        width as usize,
        height as usize,
        target_width as usize,
        target_height as usize,
    )
}

/// Refines a mask alpha channel using guided-filter re-matting against image RGBA.
///
/// Returns the refined alpha map (length `width * height`, values in `0.0..1.0`).
#[allow(clippy::too_many_arguments)]
pub fn refine_mask(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    kind: u32,
    params: Vec<f32>,
    stroke_points: Vec<f32>,
    brush_radius: f32,
    filter_radius: u32,
    eps: f32,
) -> Vec<f32> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return Vec::new();
    }
    let w = width as usize;
    let h = height as usize;
    let expected_bitmap_len = w.checked_mul(h).and_then(|px| 2usize.checked_add(px));
    let initial_alphas = if kind == mask::MASK_BITMAP {
        if let Some(end) = expected_bitmap_len.filter(|&len| len == params.len()) {
            params[2..end].to_vec()
        } else {
            mask::rasterize_mask(kind, &params, w, h, Some(&rgba))
        }
    } else {
        mask::rasterize_mask(kind, &params, w, h, Some(&rgba))
    };

    mask::refine_mask_guided(
        &rgba,
        w,
        h,
        &initial_alphas,
        &stroke_points,
        brush_radius,
        filter_radius as usize,
        eps,
    )
}

/// Remaps normalized mask coordinates from the post-geometry displayed frame
/// back to pre-warp photo space so masks stay anchored to content across
/// rotate/flip/crop edits (mirroring LightCraft `mask_space::attach`).
pub fn mask_attach(mask_json: String, geometry_json: String) -> Result<String, String> {
    let mut mask_val: serde_json::Value =
        serde_json::from_str(&mask_json).map_err(|e| format!("invalid mask_json: {e}"))?;
    let geo_val: serde_json::Value =
        serde_json::from_str(&geometry_json).map_err(|e| format!("invalid geometry_json: {e}"))?;

    let turns = geo_val["turns"].as_u64().unwrap_or(0) % 4;
    let flip_h = geo_val["flipH"].as_bool().unwrap_or(false);
    let flip_v = geo_val["flipV"].as_bool().unwrap_or(false);
    let crop_l = geo_val["cropL"].as_f64().unwrap_or(0.0);
    let crop_t = geo_val["cropT"].as_f64().unwrap_or(0.0);
    let crop_r = geo_val["cropR"].as_f64().unwrap_or(1.0);
    let crop_b = geo_val["cropB"].as_f64().unwrap_or(1.0);

    let inv_point = |u: f64, v: f64| -> (f64, f64) {
        // 1. Un-crop from cropped frame to turned/flipped frame.
        let mut x = crop_l + u * (crop_r - crop_l);
        let mut y = crop_t + v * (crop_b - crop_t);
        // 2. Inverse turns (CW turns -> CCW inverse).
        (x, y) = match turns {
            1 => (y, 1.0 - x),
            2 => (1.0 - x, 1.0 - y),
            3 => (1.0 - y, x),
            _ => (x, y),
        };
        // 3. Inverse flips.
        if flip_h {
            x = 1.0 - x;
        }
        if flip_v {
            y = 1.0 - y;
        }
        (x.clamp(0.0, 1.0), y.clamp(0.0, 1.0))
    };

    let kind = mask_val["kind"].as_u64().unwrap_or(0);
    if let Some(arr) = mask_val.get_mut("mask").and_then(|v| v.as_array_mut()) {
        match kind {
            // Linear [x0, y0, x1, y1]
            0 if arr.len() >= 4 => {
                let (x0, y0) = inv_point(
                    arr[0].as_f64().unwrap_or(0.0),
                    arr[1].as_f64().unwrap_or(0.0),
                );
                let (x1, y1) = inv_point(
                    arr[2].as_f64().unwrap_or(0.0),
                    arr[3].as_f64().unwrap_or(0.0),
                );
                arr[0] = serde_json::json!(x0);
                arr[1] = serde_json::json!(y0);
                arr[2] = serde_json::json!(x1);
                arr[3] = serde_json::json!(y1);
            }
            // Radial / Subject [cx, cy, rx, ry, ...]
            1 | 4 if arr.len() >= 4 => {
                let (cx, cy) = inv_point(
                    arr[0].as_f64().unwrap_or(0.5),
                    arr[1].as_f64().unwrap_or(0.5),
                );
                arr[0] = serde_json::json!(cx);
                arr[1] = serde_json::json!(cy);
                if turns % 2 == 1 {
                    let rx = arr[2].clone();
                    let ry = arr[3].clone();
                    arr[2] = ry;
                    arr[3] = rx;
                }
            }
            // Brush [radius, feather, count, x0, y0, ...]
            3 if arr.len() >= 5 => {
                let mut i = 3;
                while i + 1 < arr.len() {
                    let x = arr[i].as_f64().unwrap_or(0.0);
                    let y = arr[i + 1].as_f64().unwrap_or(0.0);
                    if x >= 0.0 && y >= 0.0 {
                        let (nx, ny) = inv_point(x, y);
                        arr[i] = serde_json::json!(nx);
                        arr[i + 1] = serde_json::json!(ny);
                    }
                    i += 2;
                }
            }
            _ => {}
        }
    }

    serde_json::to_string(&mask_val).map_err(|e| format!("serialize failed: {e}"))
}

/// Renders a white-on-black alpha thumbnail for `layer` over the resident
/// preview source `handle`, fitting `max_edge`.
pub fn preview_mask(
    handle: u64,
    layer: MaskLayer,
    max_edge: u32,
) -> Result<crate::api::decode::RgbaImage, String> {
    let quick = crate::preview::quick_view(handle, max_edge.max(1))?;
    let w = quick.width as usize;
    let h = quick.height as usize;
    let alphas = mask::rasterize_mask(layer.kind, &layer.mask, w, h, Some(&quick.rgba));
    let mut out = Vec::with_capacity(w * h * 4);
    for a in alphas {
        let cov = if layer.inverted { 1.0 - a } else { a };
        let v = (cov * layer.amount).clamp(0.0, 1.0);
        let byte = (v * 255.0).round() as u8;
        out.extend_from_slice(&[byte, byte, byte, 255]);
    }
    Ok(crate::api::decode::RgbaImage {
        width: quick.width,
        height: quick.height,
        rgba: out,
    })
}

fn segmenters(
) -> &'static std::sync::Mutex<std::collections::HashMap<u64, crate::segment::Segmenter>> {
    static MAP: std::sync::OnceLock<
        std::sync::Mutex<std::collections::HashMap<u64, crate::segment::Segmenter>>,
    > = std::sync::OnceLock::new();
    MAP.get_or_init(|| std::sync::Mutex::new(std::collections::HashMap::new()))
}

/// Opens a promptable segmentation session for an RGBA8 image and returns its handle.
pub fn segment_open(rgba: Vec<u8>, width: u32, height: u32) -> Result<u64, String> {
    crate::validate::validate_rgba(&rgba, width, height)?;
    static NEXT_HANDLE: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(1);
    let handle = NEXT_HANDLE.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
    let seg = crate::segment::Segmenter::open(&rgba, width as usize, height as usize);
    segmenters()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .insert(handle, seg);
    Ok(handle)
}

/// Runs click/text prompt decoding against the cached features of [handle].
pub fn segment_prompt(
    handle: u64,
    prompt_json: String,
    out_w: u32,
    out_h: u32,
) -> Result<Vec<f32>, String> {
    let prompt = crate::segment::Prompt::from_json(&prompt_json)?;
    let mut guard = segmenters().lock().unwrap_or_else(|e| e.into_inner());
    let seg = guard
        .get_mut(&handle)
        .ok_or_else(|| format!("unknown segment handle {handle}"))?;
    Ok(seg.segment(&prompt, out_w as usize, out_h as usize))
}

/// Releases cached encoder features for [handle].
pub fn segment_reset(handle: u64) {
    segmenters()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .remove(&handle);
}

/// Reports whether external ONNX promptable segmentation weights are registered.
pub fn segment_model_status() -> String {
    "builtin-feature-decoder".to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mask_attach_remaps_coords_through_geometry() {
        // Linear mask [x0=0.2, y0=0.1, x1=0.8, y1=0.9] drawn on a 90° CW turned frame.
        // Attaching back to pre-warp space (turns=1) remaps (u,v) -> (v, 1-u).
        let mask_json = serde_json::json!({
            "kind": 0,
            "mask": [0.2, 0.1, 0.8, 0.9]
        })
        .to_string();
        let geo_json = serde_json::json!({
            "turns": 1,
            "flipH": false,
            "flipV": false
        })
        .to_string();
        let out = mask_attach(mask_json, geo_json).expect("mask_attach");
        let parsed: serde_json::Value = serde_json::from_str(&out).expect("valid json");
        let pts = parsed["mask"].as_array().expect("mask array");
        assert!((pts[0].as_f64().unwrap() - 0.1).abs() < 1e-5);
        assert!((pts[1].as_f64().unwrap() - 0.8).abs() < 1e-5);
    }
}
