//! Histogram API exposed across the `flutter_rust_bridge` boundary.
//!
//! Thin wrapper over [`crate::histogram`]: downsample + grade + bin on the CPU.

use crate::api::color::{to_hsl24, ColorParams, CurveParams};
use crate::histogram;

/// 256-bin counts for R, G, B and luminance of the graded image.
pub struct Histogram {
    pub r: Vec<u32>,
    pub g: Vec<u32>,
    pub b: Vec<u32>,
    pub luma: Vec<u32>,
}

/// Downsamples [rgba] by stride, applies the colour pipeline (and tone curves),
/// and bins the result. `sample_dim` caps the samples per axis (e.g. 256).
pub fn histogram_graded(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    params: ColorParams,
    sample_dim: u32,
    curves: CurveParams,
    hsl: Vec<f32>,
) -> Histogram {
    let set = curves.to_set();
    let h = histogram::histogram_graded(
        &rgba,
        width,
        height,
        params.to_core(),
        sample_dim,
        Some(&set),
        &to_hsl24(&hsl),
    );
    Histogram {
        r: h.r,
        g: h.g,
        b: h.b,
        luma: h.luma,
    }
}

/// Broadcast scopes (Luma Waveform, RGB Parade, Vectorscope) of the graded image.
pub struct BroadcastScopes {
    pub cols: u32,
    pub rows: u32,
    pub luma_waveform: Vec<u8>,
    pub r_parade: Vec<u8>,
    pub g_parade: Vec<u8>,
    pub b_parade: Vec<u8>,
    pub vectorscope: Vec<u8>,
}

/// Computes Luma Waveform, RGB Parade, and Rec.709 Vectorscope grids for [rgba].
pub fn broadcast_scopes_graded(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    params: ColorParams,
    sample_dim: u32,
    curves: CurveParams,
    hsl: Vec<f32>,
) -> BroadcastScopes {
    let set = curves.to_set();
    let s = histogram::broadcast_scopes_graded(
        &rgba,
        width,
        height,
        params.to_core(),
        sample_dim,
        Some(&set),
        &to_hsl24(&hsl),
    );
    BroadcastScopes {
        cols: s.cols,
        rows: s.rows,
        luma_waveform: s.luma_waveform,
        r_parade: s.r_parade,
        g_parade: s.g_parade,
        b_parade: s.b_parade,
        vectorscope: s.vectorscope,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn broadcast_scopes_empty_is_zeroed() {
        let s = broadcast_scopes_graded(
            vec![],
            0,
            0,
            ColorParams::default(),
            64,
            CurveParams {
                master: vec![],
                red: vec![],
                green: vec![],
                blue: vec![],
            },
            vec![],
        );
        assert_eq!(s.cols, 64);
        assert_eq!(s.rows, 32);
        assert_eq!(s.luma_waveform.len(), 64 * 32);
        assert!(s.luma_waveform.iter().all(|&v| v == 0));
    }

    #[test]
    fn broadcast_scopes_white_image_peaks_at_top_row() {
        let rgba = [255u8, 255, 255, 255].repeat(16);
        let s = broadcast_scopes_graded(
            rgba,
            4,
            4,
            ColorParams::default(),
            64,
            CurveParams {
                master: vec![],
                red: vec![],
                green: vec![],
                blue: vec![],
            },
            vec![],
        );
        // Row 0 is top (100 IRE)
        let top_row_sum: u32 = s.luma_waveform[0..s.cols as usize]
            .iter()
            .map(|&v| v as u32)
            .sum();
        assert!(top_row_sum > 0, "white image must hit top IRE row");
    }

    #[test]
    fn broadcast_scopes_red_image_populates_r_parade_at_top() {
        let rgba = [255u8, 0, 0, 255].repeat(16);
        let s = broadcast_scopes_graded(
            rgba,
            4,
            4,
            ColorParams::default(),
            64,
            CurveParams {
                master: vec![],
                red: vec![],
                green: vec![],
                blue: vec![],
            },
            vec![],
        );
        let r_top: u32 = s.r_parade[0..s.cols as usize]
            .iter()
            .map(|&v| v as u32)
            .sum();
        let b_top: u32 = s.b_parade[0..s.cols as usize]
            .iter()
            .map(|&v| v as u32)
            .sum();
        assert!(
            r_top > b_top,
            "red image R parade top ({r_top}) > B ({b_top})"
        );
        assert_eq!(s.vectorscope.len(), 32 * 32);
    }
}
