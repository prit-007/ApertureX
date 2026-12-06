//! Noise reduction (classical luminance/chroma + joint colour NR) and
//! automatic dust/blemish spot detection (Phase 11, LightCraft parity).

#[cfg(test)]
#[path = "nr/classical_nr_test.rs"]
mod classical_nr_test;

#[cfg(test)]
#[path = "nr/joint_nr_test.rs"]
mod joint_nr_test;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FaceBox {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DetectedSpot {
    pub x: f32,
    pub y: f32,
    pub radius: f32,
    pub score: f32,
}

/// Minimum 1.0 px radius floor for NR filters.
pub fn nr_radius(strength: f32) -> f32 {
    (1.0 + strength.clamp(0.0, 1.0) * 3.0).max(1.0)
}

/// Classical luminance NR: edge-aware guided filter on luminance, preserving RGB ratios.
pub fn apply_luminance_nr(
    rgba: &[u8],
    w: usize,
    h: usize,
    nr_luminance: f32,
    nr_detail: f32,
) -> Vec<u8> {
    if w == 0 || h == 0 || rgba.len() != w * h * 4 || nr_luminance <= 0.0 {
        return rgba.to_vec();
    }
    let n = w * h;
    let mut y_plane = Vec::with_capacity(n);
    for px in rgba.as_chunks::<4>().0 {
        let y = (0.299 * px[0] as f32 + 0.587 * px[1] as f32 + 0.114 * px[2] as f32) / 255.0;
        y_plane.push(y);
    }
    let radius = nr_radius(nr_luminance).round() as usize;
    let eps = 0.002 + (1.0 - nr_detail.clamp(0.0, 1.0)) * 0.04;
    let filtered =
        crate::spatial::guided_filter_channel(&y_plane, &y_plane, w, h, radius.max(1), eps);
    let mix = nr_luminance.clamp(0.0, 1.0);
    let mut out = rgba.to_vec();
    for i in 0..n {
        let y0 = y_plane[i].max(1e-5);
        let y1 = y0 * (1.0 - mix) + filtered[i].clamp(0.0, 1.0) * mix;
        let scale = y1 / y0;
        for c in 0..3 {
            out[i * 4 + c] = (rgba[i * 4 + c] as f32 * scale).round().clamp(0.0, 255.0) as u8;
        }
    }
    out
}

/// Classical chroma NR: blurs chromaticity (`R-Y`, `B-Y`) while preserving luminance `Y`.
pub fn apply_chroma_nr(
    rgba: &[u8],
    w: usize,
    h: usize,
    nr_color: f32,
    nr_color_detail: f32,
    nr_color_smoothness: f32,
) -> Vec<u8> {
    if w == 0 || h == 0 || rgba.len() != w * h * 4 || nr_color <= 0.0 {
        return rgba.to_vec();
    }
    let n = w * h;
    let mut y_plane = Vec::with_capacity(n);
    let mut cb = Vec::with_capacity(n);
    let mut cr = Vec::with_capacity(n);
    for px in rgba.as_chunks::<4>().0 {
        let r = px[0] as f32;
        let g = px[1] as f32;
        let b = px[2] as f32;
        let y = 0.299 * r + 0.587 * g + 0.114 * b;
        y_plane.push(y);
        cb.push(b - y);
        cr.push(r - y);
    }
    let radius = ((1.0 + nr_color_smoothness.clamp(0.0, 1.0) * 3.0)
        * (1.0 - nr_color_detail.clamp(0.0, 1.0) * 0.5))
        .round()
        .max(1.0) as isize;
    let cb_blur = box_blur_plane(&cb, w, h, radius);
    let cr_blur = box_blur_plane(&cr, w, h, radius);
    let mix = nr_color.clamp(0.0, 1.0);
    let mut out = rgba.to_vec();
    for i in 0..n {
        let y = y_plane[i];
        let cbm = cb[i] * (1.0 - mix) + cb_blur[i] * mix;
        let crm = cr[i] * (1.0 - mix) + cr_blur[i] * mix;
        let r = y + crm;
        let b = y + cbm;
        let g = (y - 0.299 * r - 0.114 * b) / 0.587;
        out[i * 4] = r.round().clamp(0.0, 255.0) as u8;
        out[i * 4 + 1] = g.round().clamp(0.0, 255.0) as u8;
        out[i * 4 + 2] = b.round().clamp(0.0, 255.0) as u8;
    }
    out
}

/// Suppresses isoluminant color specks relative to their 3×3 neighborhood.
pub fn speck_brake(rgba: &[u8], w: usize, h: usize, strength: f32) -> Vec<u8> {
    if w < 3 || h < 3 || rgba.len() != w * h * 4 || strength <= 0.0 {
        return rgba.to_vec();
    }
    let mix = strength.clamp(0.0, 1.0);
    let mut out = rgba.to_vec();
    for y in 1..(h - 1) {
        for x in 1..(w - 1) {
            let idx = (y * w + x) * 4;
            let l_center = 0.299 * rgba[idx] as f32
                + 0.587 * rgba[idx + 1] as f32
                + 0.114 * rgba[idx + 2] as f32;
            let mut sum = [0.0f32; 3];
            let mut cnt = 0.0f32;
            for dy in -1isize..=1 {
                for dx in -1isize..=1 {
                    if dx == 0 && dy == 0 {
                        continue;
                    }
                    let nidx = ((y as isize + dy) as usize * w + (x as isize + dx) as usize) * 4;
                    let l_n = 0.299 * rgba[nidx] as f32
                        + 0.587 * rgba[nidx + 1] as f32
                        + 0.114 * rgba[nidx + 2] as f32;
                    if (l_n - l_center).abs() < 35.0 {
                        sum[0] += rgba[nidx] as f32;
                        sum[1] += rgba[nidx + 1] as f32;
                        sum[2] += rgba[nidx + 2] as f32;
                        cnt += 1.0;
                    }
                }
            }
            if cnt >= 4.0 {
                let mr = sum[0] / cnt;
                let mg = sum[1] / cnt;
                let mb = sum[2] / cnt;
                let chroma_diff = (rgba[idx] as f32 - mr).abs()
                    + (rgba[idx + 1] as f32 - mg).abs()
                    + (rgba[idx + 2] as f32 - mb).abs();
                if chroma_diff > 25.0 {
                    out[idx] = (rgba[idx] as f32 * (1.0 - mix) + mr * mix)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                    out[idx + 1] = (rgba[idx + 1] as f32 * (1.0 - mix) + mg * mix)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                    out[idx + 2] = (rgba[idx + 2] as f32 * (1.0 - mix) + mb * mix)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                }
            }
        }
    }
    out
}

/// Joint colour NR (V6+): speck brake + pilot + two dyadic diffusion passes (`sigma`, `sigma*3`).
pub fn joint_colour_nr(
    rgba: &[u8],
    w: usize,
    h: usize,
    strength: f32,
    sigma: f32,
    tolerance: f32,
) -> Vec<u8> {
    if w == 0 || h == 0 || rgba.len() != w * h * 4 || strength <= 0.0 {
        return rgba.to_vec();
    }
    let braked = speck_brake(rgba, w, h, strength);
    let pilot = edge_aware_chroma_pass(&braked, w, h, 1, tolerance * 1.5);
    let r1 = sigma.max(1.0).round() as isize;
    let r2 = (sigma.max(1.0) * 3.0).round() as isize;
    let pass1 = edge_aware_chroma_pass(&pilot, w, h, r1, tolerance);
    let pass2 = edge_aware_chroma_pass(&pass1, w, h, r2, tolerance);
    let mix = strength.clamp(0.0, 1.0);
    let mut out = rgba.to_vec();
    for i in 0..(w * h) {
        for c in 0..3 {
            let v = rgba[i * 4 + c] as f32 * (1.0 - mix) + pass2[i * 4 + c] as f32 * mix;
            out[i * 4 + c] = v.round().clamp(0.0, 255.0) as u8;
        }
    }
    out
}

/// Process-version-gated Joint Colour NR: uses full pilot + dyadic diffusion on V6+,
/// falling back to classical `apply_chroma_nr` on V1..V5.
pub fn joint_colour_nr_for_version(
    rgba: &[u8],
    w: usize,
    h: usize,
    strength: f32,
    sigma: f32,
    tolerance: f32,
    process_version: u8,
) -> Vec<u8> {
    if process_version >= 6 {
        joint_colour_nr(rgba, w, h, strength, sigma, tolerance)
    } else {
        apply_chroma_nr(rgba, w, h, strength, 0.5, 0.5)
    }
}

/// Memoized AI denoise Twin blend quantized per thousandths.
pub fn ai_denoise_twin_blend(plain: Vec<f32>, denoised: Vec<f32>, amount: f32) -> Vec<f32> {
    let twin =
        crate::raw::DenoiseTwin::new(std::sync::Arc::new(plain), std::sync::Arc::new(denoised));
    twin.image_for(amount).as_ref().clone()
}

fn edge_aware_chroma_pass(
    rgba: &[u8],
    w: usize,
    h: usize,
    radius: isize,
    tolerance: f32,
) -> Vec<u8> {
    let n = w * h;
    let tol = (tolerance.max(0.05) * 255.0).max(8.0);
    let mut out = rgba.to_vec();
    for y in 0..h {
        for x in 0..w {
            let idx = (y * w + x) * 4;
            let yc = 0.299 * rgba[idx] as f32
                + 0.587 * rgba[idx + 1] as f32
                + 0.114 * rgba[idx + 2] as f32;
            let mut sum_cb = 0.0f32;
            let mut sum_cr = 0.0f32;
            let mut w_sum = 0.0f32;
            let y0 = (y as isize - radius).max(0) as usize;
            let y1 = (y as isize + radius).min(h as isize - 1) as usize;
            let x0 = (x as isize - radius).max(0) as usize;
            let x1 = (x as isize + radius).min(w as isize - 1) as usize;
            for ny in y0..=y1 {
                for nx in x0..=x1 {
                    let nidx = (ny * w + nx) * 4;
                    let r = rgba[nidx] as f32;
                    let g = rgba[nidx + 1] as f32;
                    let b = rgba[nidx + 2] as f32;
                    let yn = 0.299 * r + 0.587 * g + 0.114 * b;
                    let d = (yn - yc).abs() / tol;
                    let wt = (-d * d).exp();
                    sum_cb += (b - yn) * wt;
                    sum_cr += (r - yn) * wt;
                    w_sum += wt;
                }
            }
            if w_sum > 0.0 && n > 0 {
                let cbm = sum_cb / w_sum;
                let crm = sum_cr / w_sum;
                let r = yc + crm;
                let b = yc + cbm;
                let g = (yc - 0.299 * r - 0.114 * b) / 0.587;
                out[idx] = r.round().clamp(0.0, 255.0) as u8;
                out[idx + 1] = g.round().clamp(0.0, 255.0) as u8;
                out[idx + 2] = b.round().clamp(0.0, 255.0) as u8;
            }
        }
    }
    out
}

fn box_blur_plane(plane: &[f32], w: usize, h: usize, radius: isize) -> Vec<f32> {
    let mut out = vec![0.0f32; w * h];
    for y in 0..h {
        let y0 = (y as isize - radius).max(0) as usize;
        let y1 = (y as isize + radius).min(h as isize - 1) as usize;
        for x in 0..w {
            let x0 = (x as isize - radius).max(0) as usize;
            let x1 = (x as isize + radius).min(w as isize - 1) as usize;
            let mut sum = 0.0f32;
            let mut cnt = 0usize;
            for ny in y0..=y1 {
                for nx in x0..=x1 {
                    sum += plane[ny * w + nx];
                    cnt += 1;
                }
            }
            out[y * w + x] = if cnt > 0 {
                sum / cnt as f32
            } else {
                plane[y * w + x]
            };
        }
    }
    out
}

/// Detects sensor dust spots by local luminance anomaly, capped at 60 spots.
pub fn dust_detection(rgba: &[u8], w: usize, h: usize) -> Vec<DetectedSpot> {
    if w < 5 || h < 5 || rgba.len() != w * h * 4 {
        return Vec::new();
    }
    let luma: Vec<f32> = rgba
        .as_chunks::<4>()
        .0
        .iter()
        .map(|px| 0.299 * px[0] as f32 + 0.587 * px[1] as f32 + 0.114 * px[2] as f32)
        .collect();
    let mut candidates = Vec::new();
    for y in 2..(h - 2) {
        for x in 2..(w - 2) {
            let c = luma[y * w + x];
            let mut ring_sum = 0.0f32;
            let mut ring_cnt = 0.0f32;
            for dy in -2isize..=2 {
                for dx in -2isize..=2 {
                    if dx.abs() == 2 || dy.abs() == 2 {
                        ring_sum +=
                            luma[(y as isize + dy) as usize * w + (x as isize + dx) as usize];
                        ring_cnt += 1.0;
                    }
                }
            }
            let bg = ring_sum / ring_cnt;
            let diff = (bg - c).abs();
            if diff > 40.0 {
                candidates.push(DetectedSpot {
                    x: x as f32 / (w - 1) as f32,
                    y: y as f32 / (h - 1) as f32,
                    radius: 2.0 / w.min(h) as f32,
                    score: diff,
                });
            }
        }
    }
    candidates.sort_by(|a, b| b.score.total_cmp(&a.score));
    candidates.truncate(60);
    candidates
}

/// Detects face blemishes inside each face box, capped at 6 per face.
pub fn blemish_detection(rgba: &[u8], w: usize, h: usize, faces: &[FaceBox]) -> Vec<DetectedSpot> {
    if w < 5 || h < 5 || rgba.len() != w * h * 4 || faces.is_empty() {
        return Vec::new();
    }
    let mut all = Vec::new();
    for face in faces {
        let x0 = ((face.x * w as f32).round() as usize).clamp(2, w - 3);
        let y0 = ((face.y * h as f32).round() as usize).clamp(2, h - 3);
        let x1 = (((face.x + face.w) * w as f32).round() as usize).clamp(x0, w - 3);
        let y1 = (((face.y + face.h) * h as f32).round() as usize).clamp(y0, h - 3);

        let mut per_face = Vec::new();
        for y in y0..=y1 {
            for x in x0..=x1 {
                let idx = (y * w + x) * 4;
                let r = rgba[idx] as f32;
                let g = rgba[idx + 1] as f32;
                let b = rgba[idx + 2] as f32;
                let l = 0.299 * r + 0.587 * g + 0.114 * b;
                // Compare against 2px ring
                let mut bg_l = 0.0f32;
                let mut bg_r = 0.0f32;
                let mut cnt = 0.0f32;
                for dy in -2isize..=2 {
                    for dx in -2isize..=2 {
                        if dx.abs() == 2 || dy.abs() == 2 {
                            let ni =
                                ((y as isize + dy) as usize * w + (x as isize + dx) as usize) * 4;
                            let nr = rgba[ni] as f32;
                            let ng = rgba[ni + 1] as f32;
                            let nb = rgba[ni + 2] as f32;
                            bg_l += 0.299 * nr + 0.587 * ng + 0.114 * nb;
                            bg_r += nr - ng;
                            cnt += 1.0;
                        }
                    }
                }
                bg_l /= cnt;
                bg_r /= cnt;
                let score = (bg_l - l).max(0.0) + ((r - g) - bg_r).max(0.0);
                if score > 25.0 {
                    per_face.push(DetectedSpot {
                        x: x as f32 / (w - 1) as f32,
                        y: y as f32 / (h - 1) as f32,
                        radius: 2.0 / w.min(h) as f32,
                        score,
                    });
                }
            }
        }
        per_face.sort_by(|a, b| b.score.total_cmp(&a.score));
        per_face.truncate(6);
        all.extend(per_face);
    }
    all
}
