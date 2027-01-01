//! Retouch API wrappers across flutter_rust_bridge.

use crate::retouch::{self, RetouchMode, RetouchPatch};

/// Flutter-facing retouch patch parameter descriptor.
#[derive(Clone, Debug, PartialEq)]
pub struct ApiRetouchPatch {
    pub target_x: f32,
    pub target_y: f32,
    pub source_x: f32,
    pub source_y: f32,
    pub radius: f32,
    pub feather: f32,
    pub opacity: f32,
    pub is_clone: bool,
    pub mode_index: u32,
    /// Optional polyline stroke points as flat `[x0, y0, x1, y1, ...]` normalized `0..1`.
    pub points: Vec<f32>,
}

/// Maps bridge patches onto the engine's [`RetouchPatch`]s — the conversion
/// shared by `retouch_apply`, the preview bake and the export recipe.
pub(crate) fn to_engine_patches(patches: &[ApiRetouchPatch]) -> Vec<RetouchPatch> {
    patches
        .iter()
        .map(|p| {
            let mode = match p.mode_index {
                1 => RetouchMode::Clone,
                2 => RetouchMode::SkinSmooth,
                3 => RetouchMode::EyeBrighten,
                4 => RetouchMode::TeethWhiten,
                5 => RetouchMode::Remove,
                6 => RetouchMode::Fill,
                _ => {
                    if p.is_clone {
                        RetouchMode::Clone
                    } else {
                        RetouchMode::Heal
                    }
                }
            };
            let pts = p
                .points
                .as_chunks::<2>()
                .0
                .iter()
                .map(|c| (c[0], c[1]))
                .collect();
            RetouchPatch {
                target_x: p.target_x,
                target_y: p.target_y,
                source_x: p.source_x,
                source_y: p.source_y,
                radius: p.radius,
                feather: p.feather,
                opacity: p.opacity,
                mode,
                points: pts,
            }
        })
        .collect()
}

/// Applies a list of retouch patches onto the RGBA pixel buffer.
pub fn retouch_apply(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    patches: Vec<ApiRetouchPatch>,
) -> Vec<u8> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return rgba;
    }
    let internal_patches = to_engine_patches(&patches);

    retouch::apply_retouch(&rgba, width as usize, height as usize, &internal_patches)
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct AutoSourcePoint {
    pub x: f32,
    pub y: f32,
}

/// Finds the best clean source point around `(target_x, target_y)`, avoiding `avoid` points.
#[allow(clippy::too_many_arguments)]
pub fn retouch_auto_source(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    target_x: f32,
    target_y: f32,
    radius: f32,
    avoid_x: f32,
    avoid_y: f32,
) -> Option<AutoSourcePoint> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return None;
    }
    let avoid = if avoid_x >= 0.0 && avoid_y >= 0.0 {
        vec![(avoid_x, avoid_y)]
    } else {
        vec![]
    };
    let (x, y) = retouch::pick_source(
        &rgba,
        width as usize,
        height as usize,
        target_x,
        target_y,
        radius,
        &avoid,
    );
    Some(AutoSourcePoint { x, y })
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ApiDetectedSpot {
    pub x: f32,
    pub y: f32,
    pub radius: f32,
    pub score: f32,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ApiFaceBox {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

/// Detects sensor dust spots (capped at 60) on a preview-scale RGBA image.
pub fn retouch_detect_dust(rgba: Vec<u8>, width: u32, height: u32) -> Vec<ApiDetectedSpot> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return Vec::new();
    }
    crate::nr::dust_detection(&rgba, width as usize, height as usize)
        .into_iter()
        .map(|s| ApiDetectedSpot {
            x: s.x,
            y: s.y,
            radius: s.radius,
            score: s.score,
        })
        .collect()
}

/// Detects face blemishes (capped at 6 per face) inside the given face boxes.
pub fn retouch_detect_blemishes(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    faces: Vec<ApiFaceBox>,
) -> Vec<ApiDetectedSpot> {
    if crate::validate::validate_rgba(&rgba, width, height).is_err() {
        return Vec::new();
    }
    let core_faces: Vec<crate::nr::FaceBox> = faces
        .into_iter()
        .map(|f| crate::nr::FaceBox {
            x: f.x,
            y: f.y,
            w: f.w,
            h: f.h,
        })
        .collect();
    crate::nr::blemish_detection(&rgba, width as usize, height as usize, &core_faces)
        .into_iter()
        .map(|s| ApiDetectedSpot {
            x: s.x,
            y: s.y,
            radius: s.radius,
            score: s.score,
        })
        .collect()
}
