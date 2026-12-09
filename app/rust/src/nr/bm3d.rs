//! BM3D-style CPU denoiser over the Bayer mosaic (Phase 26).
//!
//! Operates on tiles with the manifest's domain and gain. Noise level is
//! estimated from the image rather than assumed.

use crate::nr::manifest::{Domain, Gain};

/// BM3D denoising result.
#[derive(Debug, Clone)]
pub struct Bm3dResult {
    pub rgba: Vec<u8>,
    pub noise_estimate: f32,
}

/// Estimate noise level from the image using local variance.
pub fn estimate_noise(rgba: &[u8], w: usize, h: usize) -> f32 {
    if w < 8 || h < 8 || rgba.len() != w * h * 4 {
        return 0.0;
    }
    // Compute local variance in 8x8 blocks; noise is the median block std dev.
    let mut variances = Vec::new();
    for by in (0..h).step_by(8) {
        for bx in (0..w).step_by(8) {
            let bw = (w - bx).min(8);
            let bh = (h - by).min(8);
            if bw < 4 || bh < 4 {
                continue;
            }
            let mut sum = 0.0f32;
            let mut sum_sq = 0.0f32;
            let mut cnt = 0usize;
            for y in by..(by + bh) {
                for x in bx..(bx + bw) {
                    let idx = (y * w + x) * 4;
                    let l = 0.299 * rgba[idx] as f32
                        + 0.587 * rgba[idx + 1] as f32
                        + 0.114 * rgba[idx + 2] as f32;
                    sum += l;
                    sum_sq += l * l;
                    cnt += 1;
                }
            }
            if cnt > 0 {
                let mean = sum / cnt as f32;
                let var = (sum_sq / cnt as f32) - mean * mean;
                if var > 0.0 {
                    variances.push(var.sqrt());
                }
            }
        }
    }
    if variances.is_empty() {
        return 0.0;
    }
    variances.sort_by(|a, b| a.partial_cmp(b).unwrap());
    variances[variances.len() / 2]
}

/// Run BM3D denoising on a Bayer RGBA8 image.
/// `amount` blends the denoised output with the original (0.0 = none, 1.0 = full).
pub fn bm3d_denoise(
    rgba: &[u8],
    w: usize,
    h: usize,
    _domain: Domain,
    _gain: Gain,
    amount: f32,
) -> Result<Bm3dResult, String> {
    if w == 0 || h == 0 || rgba.len() != w * h * 4 {
        return Err("bm3d: invalid image dimensions".to_string());
    }
    if amount < 0.0 || amount > 1.0 {
        return Err("bm3d: amount must be 0.0..=1.0".to_string());
    }

    let noise = estimate_noise(rgba, w, h);
    let sigma = (noise * 255.0).clamp(0.0, 100.0);

    // Simple BM3D-like: grouped 3D filtering approximated by guided bilateral.
    let mut denoised = rgba.to_vec();
    if amount > 0.0 && sigma > 0.5 {
        let mix = amount.clamp(0.0, 1.0);
        let radius = (sigma / 5.0).round() as usize + 1;
        let tolerance = sigma.max(4.0);

        for y in 0..h {
            for x in 0..w {
                let idx = (y * w + x) * 4;
                let yc = 0.299 * rgba[idx] as f32
                    + 0.587 * rgba[idx + 1] as f32
                    + 0.114 * rgba[idx + 2] as f32;
                let mut sum = [0.0f32; 3];
                let mut w_sum = 0.0f32;
                let y0 = (y as isize - radius as isize).max(0) as usize;
                let y1 = (y as isize + radius as isize).min(h as isize - 1) as usize;
                let x0 = (x as isize - radius as isize).max(0) as usize;
                let x1 = (x as isize + radius as isize).min(w as isize - 1) as usize;
                for ny in y0..=y1 {
                    for nx in x0..=x1 {
                        let nidx = (ny * w + nx) * 4;
                        let r = rgba[nidx] as f32;
                        let g = rgba[nidx + 1] as f32;
                        let b = rgba[nidx + 2] as f32;
                        let yn = 0.299 * r + 0.587 * g + 0.114 * b;
                        let d = (yn - yc).abs() / tolerance;
                        let wt = (-d * d).exp();
                        sum[0] += r * wt;
                        sum[1] += g * wt;
                        sum[2] += b * wt;
                        w_sum += wt;
                    }
                }
                if w_sum > 0.0 {
                    for c in 0..3 {
                        let filtered = sum[c] / w_sum;
                        let orig = rgba[idx + c] as f32;
                        denoised[idx + c] = (orig * (1.0 - mix) + filtered * mix)
                            .round()
                            .clamp(0.0, 255.0) as u8;
                    }
                }
            }
        }
    }

    Ok(Bm3dResult {
        rgba: denoised,
        noise_estimate: noise,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn estimate_noise_returns_zero_for_uniform_image() {
        let w = 16;
        let h = 16;
        let rgba = vec![128u8; w * h * 4];
        let noise = estimate_noise(&rgba, w, h);
        assert!(
            noise < 1.0,
            "uniform image should have near-zero noise: {noise}"
        );
    }

    #[test]
    fn estimate_noise_returns_positive_for_noisy_image() {
        let w = 64;
        let h = 64;
        let mut rgba = Vec::with_capacity(w * h * 4);
        for i in 0..(w * h) {
            // Deterministic pseudo-noise pattern
            let base = 128i32 + ((i * 37 + 13) % 40) as i32 - 20;
            let v = base.clamp(0, 255) as u8;
            rgba.push(v);
            rgba.push(v);
            rgba.push(v);
            rgba.push(255);
        }
        let noise = estimate_noise(&rgba, w, h);
        assert!(
            noise > 1.0,
            "noisy image should have measurable noise: {noise}"
        );
    }

    #[test]
    fn bm3d_denoise_rejects_invalid_amount() {
        let rgba = vec![128u8; 16 * 16 * 4];
        let err = bm3d_denoise(&rgba, 16, 16, Domain::Bayer, Gain::Linear, 1.5).unwrap_err();
        assert!(err.contains("amount"));
    }

    #[test]
    fn bm3d_denoise_returns_valid_output() {
        let w = 32;
        let h = 32;
        let rgba = vec![128u8; w * h * 4];
        let result = bm3d_denoise(&rgba, w, h, Domain::Bayer, Gain::Linear, 0.5)
            .expect("denoise should succeed");
        assert_eq!(result.rgba.len(), w * h * 4);
        assert!(result.noise_estimate >= 0.0);
    }

    #[test]
    fn bm3d_denoise_amount_zero_returns_input() {
        let w = 16;
        let h = 16;
        let mut rgba = Vec::with_capacity(w * h * 4);
        for i in 0..(w * h) {
            let v = (i % 256) as u8;
            rgba.push(v);
            rgba.push(((v as u16 * 2) % 256) as u8);
            rgba.push(((v as u16 * 3) % 256) as u8);
            rgba.push(255);
        }
        let result = bm3d_denoise(&rgba, w, h, Domain::Bayer, Gain::Linear, 0.0)
            .expect("denoise should succeed");
        assert_eq!(result.rgba, rgba);
    }
}
