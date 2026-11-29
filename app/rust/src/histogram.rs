//! Image histogram core (P2).
//!
//! The spec's live-histogram trick is *compute on a small image*. We do it
//! entirely on the CPU (no GPU readback needed): downsample the source by a
//! stride to ~[`sample_dim`], run the same colour pipeline the LUT bakes, and
//! bin the result. That makes the histogram reflect the current *grade* and
//! stay unit-testable.

use rayon::prelude::*;

use crate::color::{grade_pixel_c, CurveSet, GradeParams};

/// Number of bins per channel.
pub const BINS: usize = 256;

/// 256-bin counts for R, G, B, and luminance (of the graded image).
pub struct Histogram {
    pub r: Vec<u32>,
    pub g: Vec<u32>,
    pub b: Vec<u32>,
    pub luma: Vec<u32>,
}

impl Histogram {
    fn empty() -> Self {
        Self {
            r: vec![0; BINS],
            g: vec![0; BINS],
            b: vec![0; BINS],
            luma: vec![0; BINS],
        }
    }
}

fn bin(v: f32) -> usize {
    (v.clamp(0.0, 1.0) * 255.0 + 0.5) as usize
}

/// Histogram of [rgba] after grading with [params], sampled by striding so at
/// most ~`sample_dim` samples are taken per axis.
pub fn histogram_graded(
    rgba: &[u8],
    width: u32,
    height: u32,
    params: GradeParams,
    sample_dim: u32,
    curves: Option<&CurveSet>,
    hsl: &[f32; 24],
) -> Histogram {
    if crate::validate::validate_rgba(rgba, width, height).is_err() {
        return Histogram::empty();
    }
    let dim = sample_dim.max(1);
    let step = (width.max(height) / dim).max(1) as usize;

    let y_indices: Vec<usize> = (0..height as usize).step_by(step).collect();
    y_indices
        .into_par_iter()
        .fold(Histogram::empty, |mut local_h, y| {
            for x in (0..width as usize).step_by(step) {
                let idx = (y * width as usize + x) * 4;
                let c = grade_pixel_c(
                    rgba[idx] as f32 / 255.0,
                    rgba[idx + 1] as f32 / 255.0,
                    rgba[idx + 2] as f32 / 255.0,
                    params,
                    curves,
                    hsl,
                );
                local_h.r[bin(c[0])] += 1;
                local_h.g[bin(c[1])] += 1;
                local_h.b[bin(c[2])] += 1;
                local_h.luma[bin(0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2])] += 1;
            }
            local_h
        })
        .reduce(Histogram::empty, |mut a, b| {
            for i in 0..BINS {
                a.r[i] += b.r[i];
                a.g[i] += b.g[i];
                a.b[i] += b.b[i];
                a.luma[i] += b.luma[i];
            }
            a
        })
}

pub const SCOPE_COLS: usize = 64;
pub const SCOPE_ROWS: usize = 32;
pub const VECTORSCOPE_DIM: usize = 32;

/// Broadcast video/photo scopes computed on the graded image:
/// - `luma_waveform`: `cols × rows` vertical luma density (row 0 = 100 IRE top)
/// - `r_parade`, `g_parade`, `b_parade`: `cols × rows` per-channel parade
/// - `vectorscope`: `32 × 32` Rec.709 Cb/Cr density centered at (16, 16)
pub struct BroadcastScopes {
    pub cols: u32,
    pub rows: u32,
    pub luma_waveform: Vec<u8>,
    pub r_parade: Vec<u8>,
    pub g_parade: Vec<u8>,
    pub b_parade: Vec<u8>,
    pub vectorscope: Vec<u8>,
}

struct ScopeCounts {
    luma: Vec<u32>,
    r: Vec<u32>,
    g: Vec<u32>,
    b: Vec<u32>,
    vec2d: Vec<u32>,
}

impl ScopeCounts {
    fn empty() -> Self {
        Self {
            luma: vec![0; SCOPE_COLS * SCOPE_ROWS],
            r: vec![0; SCOPE_COLS * SCOPE_ROWS],
            g: vec![0; SCOPE_COLS * SCOPE_ROWS],
            b: vec![0; SCOPE_COLS * SCOPE_ROWS],
            vec2d: vec![0; VECTORSCOPE_DIM * VECTORSCOPE_DIM],
        }
    }
}

fn norm_u8(counts: &[u32]) -> Vec<u8> {
    let max_v = counts.iter().copied().max().unwrap_or(0);
    if max_v == 0 {
        return vec![0; counts.len()];
    }
    let inv = 255.0 / (max_v as f32).sqrt();
    counts
        .iter()
        .map(|&c| {
            if c == 0 {
                0
            } else {
                ((c as f32).sqrt() * inv).round().clamp(1.0, 255.0) as u8
            }
        })
        .collect()
}

pub fn broadcast_scopes_graded(
    rgba: &[u8],
    width: u32,
    height: u32,
    params: GradeParams,
    sample_dim: u32,
    curves: Option<&CurveSet>,
    hsl: &[f32; 24],
) -> BroadcastScopes {
    if crate::validate::validate_rgba(rgba, width, height).is_err() {
        return BroadcastScopes {
            cols: SCOPE_COLS as u32,
            rows: SCOPE_ROWS as u32,
            luma_waveform: vec![0; SCOPE_COLS * SCOPE_ROWS],
            r_parade: vec![0; SCOPE_COLS * SCOPE_ROWS],
            g_parade: vec![0; SCOPE_COLS * SCOPE_ROWS],
            b_parade: vec![0; SCOPE_COLS * SCOPE_ROWS],
            vectorscope: vec![0; VECTORSCOPE_DIM * VECTORSCOPE_DIM],
        };
    }

    let dim = sample_dim.max(1);
    let step = (width.max(height) / dim).max(1) as usize;
    let w_f = (width as usize).max(1) as f32;

    let row_for = |v: f32| -> usize {
        let clamped = v.clamp(0.0, 1.0);
        ((1.0 - clamped) * (SCOPE_ROWS - 1) as f32 + 0.5) as usize
    };

    let y_indices: Vec<usize> = (0..height as usize).step_by(step).collect();
    let counts = y_indices
        .into_par_iter()
        .fold(ScopeCounts::empty, |mut local, y| {
            for x in (0..width as usize).step_by(step) {
                let idx = (y * width as usize + x) * 4;
                let c = grade_pixel_c(
                    rgba[idx] as f32 / 255.0,
                    rgba[idx + 1] as f32 / 255.0,
                    rgba[idx + 2] as f32 / 255.0,
                    params,
                    curves,
                    hsl,
                );
                let col = (((x as f32) / w_f) * SCOPE_COLS as f32)
                    .floor()
                    .clamp(0.0, (SCOPE_COLS - 1) as f32) as usize;

                let luma = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2];
                local.luma[row_for(luma) * SCOPE_COLS + col] += 1;
                local.r[row_for(c[0]) * SCOPE_COLS + col] += 1;
                local.g[row_for(c[1]) * SCOPE_COLS + col] += 1;
                local.b[row_for(c[2]) * SCOPE_COLS + col] += 1;

                // Rec.709 Cb / Cr in [-0.5, 0.5]
                let cb = -0.1146 * c[0] - 0.3854 * c[1] + 0.5000 * c[2];
                let cr = 0.5000 * c[0] - 0.4542 * c[1] - 0.0458 * c[2];
                let vx = ((cb + 0.5).clamp(0.0, 1.0) * (VECTORSCOPE_DIM - 1) as f32 + 0.5) as usize;
                let vy = ((0.5 - cr).clamp(0.0, 1.0) * (VECTORSCOPE_DIM - 1) as f32 + 0.5) as usize;
                local.vec2d[vy * VECTORSCOPE_DIM + vx] += 1;
            }
            local
        })
        .reduce(ScopeCounts::empty, |mut a, b| {
            for i in 0..a.luma.len() {
                a.luma[i] += b.luma[i];
                a.r[i] += b.r[i];
                a.g[i] += b.g[i];
                a.b[i] += b.b[i];
            }
            for i in 0..a.vec2d.len() {
                a.vec2d[i] += b.vec2d[i];
            }
            a
        });

    BroadcastScopes {
        cols: SCOPE_COLS as u32,
        rows: SCOPE_ROWS as u32,
        luma_waveform: norm_u8(&counts.luma),
        r_parade: norm_u8(&counts.r),
        g_parade: norm_u8(&counts.g),
        b_parade: norm_u8(&counts.b),
        vectorscope: norm_u8(&counts.vec2d),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::color::ZERO_HSL;

    fn solid(w: u32, h: u32, v: u8) -> Vec<u8> {
        let mut buf = Vec::with_capacity((w * h * 4) as usize);
        for _ in 0..w * h {
            buf.extend_from_slice(&[v, v, v, 255]);
        }
        buf
    }

    #[test]
    fn empty_for_degenerate_input() {
        let h = histogram_graded(&[], 0, 0, GradeParams::default(), 64, None, &ZERO_HSL);
        assert_eq!(h.r.iter().sum::<u32>(), 0u32);
    }

    #[test]
    fn solid_image_lands_in_one_bin() {
        let h = histogram_graded(
            &solid(64, 64, 128),
            64,
            64,
            GradeParams::default(),
            64,
            None,
            &ZERO_HSL,
        );
        // Neutral grade on mid-grey: one populated bin near 128.
        assert_eq!(h.r.iter().sum::<u32>(), 64u32 * 64);
        let peak = h.r.iter().enumerate().max_by_key(|(_, c)| **c).unwrap().0;
        assert!((peak as i32 - 128).abs() <= 2, "peak bin {peak}");
    }

    #[test]
    fn exposure_shifts_the_histogram_bright() {
        let src = solid(32, 32, 96);
        let neutral = histogram_graded(&src, 32, 32, GradeParams::default(), 32, None, &ZERO_HSL);
        let brighter = histogram_graded(
            &src,
            32,
            32,
            GradeParams {
                exposure: 1.0,
                ..Default::default()
            },
            32,
            None,
            &ZERO_HSL,
        );
        let mean = |h: &Histogram| {
            h.luma
                .iter()
                .enumerate()
                .map(|(i, c)| i as u64 * *c as u64)
                .sum::<u64>() as f64
                / h.luma.iter().map(|c| *c as u64).sum::<u64>() as f64
        };
        assert!(mean(&brighter) > mean(&neutral));
    }
}
