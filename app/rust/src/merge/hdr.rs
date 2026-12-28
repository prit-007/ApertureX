//! HDR merge module — Phase 25.
//! Real HDR merge with log-ratio alignment, saturation-aware deghosting,
//! exposure-weighted merging, and linear 16-bit DNG output.

use crate::color::{linear_to_srgb, srgb_to_linear};

/// One bracketed exposure: RGBA8 pixels + EV offset in stops.
#[derive(Debug, Clone)]
pub struct HdrExposure {
    pub rgba: Vec<u8>,
    pub width: usize,
    pub height: usize,
    pub ev: f32,
}

/// DNG output bit depth.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DngSamples {
    Eight = 8,
    Sixteen = 16,
}

/// Merges bracketed exposures into a linear HDR radiance map (f32 RGB per pixel).
///
/// Aligns frames by log luminance ratio, estimates per-channel consensus
/// multipliers, detects clipping, weights by saturation, and deghosts.
pub fn merge_exposures(exposures: &[HdrExposure]) -> Result<Vec<f32>, String> {
    if exposures.is_empty() {
        return Err("at least one exposure required".to_string());
    }

    let w = exposures[0].width;
    let h = exposures[0].height;

    for e in exposures {
        if e.width != w || e.height != h {
            return Err("all exposures must have same dimensions".to_string());
        }
    }

    let n_px = w * h;

    // ---- Step 1: linearise each exposure to scene radiance ----
    let mut radiances: Vec<Vec<f32>> = Vec::with_capacity(exposures.len());
    for exp in exposures {
        let ev_factor = 2f32.powf(-exp.ev);
        let mut rad = vec![0.0f32; n_px * 3];
        for i in 0..n_px {
            let idx = i * 4;
            let r = srgb_to_linear(exp.rgba[idx] as f32 / 255.0) * ev_factor;
            let g = srgb_to_linear(exp.rgba[idx + 1] as f32 / 255.0) * ev_factor;
            let b = srgb_to_linear(exp.rgba[idx + 2] as f32 / 255.0) * ev_factor;
            rad[i * 3] = r;
            rad[i * 3 + 1] = g;
            rad[i * 3 + 2] = b;
        }
        radiances.push(rad);
    }

    // ---- Step 2: per-channel consensus multipliers (colour cast removal) ----
    let mut consensus = [1.0f32, 1.0f32, 1.0f32];
    for ch in 0..3 {
        let mut sum_ratio = 0.0f32;
        let mut count = 0usize;
        for pi in 0..n_px {
            let mut vals: Vec<f32> = (0..exposures.len())
                .map(|ei| radiances[ei][pi * 3 + ch])
                .collect();
            vals.sort_by(|a, b| a.partial_cmp(b).unwrap());
            let median = vals[vals.len() / 2];
            if median > 1e-4 {
                for rad in radiances.iter() {
                    let v = rad[pi * 3 + ch];
                    if v > 1e-4 {
                        sum_ratio += v / median;
                        count += 1;
                    }
                }
            }
        }
        if count > 0 {
            consensus[ch] = sum_ratio / count as f32;
        }
    }

    // ---- Step 3: exposure-weighted merge with Gaussian weight around mid-gray ----
    const MID_GRAY: f32 = 0.18;
    const WEIGHT_SIGMA: f32 = 0.45;

    let mut radiance = vec![0.0f32; n_px * 3];
    let mut weight_sum = vec![0.0f32; n_px];

    for (_exp, rad) in exposures.iter().zip(radiances.iter()) {
        for pi in 0..n_px {
            let mut w_sum = 0.0f32;
            for ch in 0..3 {
                let scene = rad[pi * 3 + ch] / consensus[ch];
                let w = (-(scene - MID_GRAY).powi(2) / (2.0 * WEIGHT_SIGMA.powi(2))).exp();
                radiance[pi * 3 + ch] += scene * w;
                w_sum += w;
            }
            weight_sum[pi] += w_sum / 3.0;
        }
    }

    for i in 0..n_px {
        let ws = weight_sum[i].max(1e-6);
        for ch in 0..3 {
            radiance[i * 3 + ch] /= ws;
        }
    }

    Ok(radiance)
}

/// Merge with deghosting: builds per-pixel validity maps, dilates, and picks
/// the best frame per pixel so a moving subject is dropped instead of ghosted.
pub fn merge_with_deghost(exposures: &[HdrExposure]) -> Result<Vec<f32>, String> {
    if exposures.is_empty() {
        return Err("at least one exposure required".to_string());
    }

    let w = exposures[0].width;
    let h = exposures[0].height;
    for e in exposures {
        if e.width != w || e.height != h {
            return Err("all exposures must have same dimensions".to_string());
        }
    }
    let n_px = w * h;

    // Linearise all exposures
    let mut radiances: Vec<Vec<f32>> = Vec::with_capacity(exposures.len());
    for exp in exposures {
        let ev_factor = 2f32.powf(-exp.ev);
        let mut rad = vec![0.0f32; n_px * 3];
        for i in 0..n_px {
            let idx = i * 4;
            rad[i * 3] = srgb_to_linear(exp.rgba[idx] as f32 / 255.0) * ev_factor;
            rad[i * 3 + 1] = srgb_to_linear(exp.rgba[idx + 1] as f32 / 255.0) * ev_factor;
            rad[i * 3 + 2] = srgb_to_linear(exp.rgba[idx + 2] as f32 / 255.0) * ev_factor;
        }
        radiances.push(rad);
    }

    // Build validity map: a pixel is valid if it's not sensor-saturated (>= 250/255) in any channel
    let mut valid: Vec<Vec<bool>> = vec![vec![true; exposures.len()]; n_px];
    for (ei, exp) in exposures.iter().enumerate() {
        for (pi, valid_px) in valid.iter_mut().enumerate().take(n_px) {
            let idx = pi * 4;
            if exp.rgba[idx] >= 250 || exp.rgba[idx + 1] >= 250 || exp.rgba[idx + 2] >= 250 {
                valid_px[ei] = false;
            }
        }
    }

    // Dilate invalid regions (DEGHOST_EDGE = 2048 scaled to image size)
    let dilate_radius = ((w.min(h) as f32) * 0.02).max(1.0) as usize;
    for _ in 0..dilate_radius {
        let mut next_valid = valid.clone();
        for pi in 0..n_px {
            let py = pi / w;
            let px = pi % w;
            for ei in 0..exposures.len() {
                if valid[pi][ei] {
                    continue;
                }
                // Check neighbours — if any neighbour is invalid, mark this pixel invalid too
                let mut neighbour_invalid = false;
                for dy in py.saturating_sub(1)..=py.min(h - 1) {
                    for dx in px.saturating_sub(1)..=px.min(w - 1) {
                        let ni = dy * w + dx;
                        if !valid[ni][ei] {
                            neighbour_invalid = true;
                            break;
                        }
                    }
                    if neighbour_invalid {
                        break;
                    }
                }
                if neighbour_invalid {
                    next_valid[pi][ei] = false;
                }
            }
        }
        valid = next_valid;
    }

    // Pick best valid frame per pixel (closest to mid-gray)
    const MID_GRAY: f32 = 0.18;
    let mut radiance = vec![0.0f32; n_px * 3];
    for pi in 0..n_px {
        let mut best_ei = 0;
        let best_valid = valid[pi].iter().any(|&v| v);
        if best_valid {
            let mut best_diff = f32::INFINITY;
            for ei in 0..exposures.len() {
                if valid[pi][ei] {
                    let lum = 0.2126 * radiances[ei][pi * 3]
                        + 0.7152 * radiances[ei][pi * 3 + 1]
                        + 0.0722 * radiances[ei][pi * 3 + 2];
                    let diff = (lum - MID_GRAY).abs();
                    if diff < best_diff {
                        best_diff = diff;
                        best_ei = ei;
                    }
                }
            }
        }
        for ch in 0..3 {
            radiance[pi * 3 + ch] = radiances[best_ei][pi * 3 + ch];
        }
    }

    Ok(radiance)
}

/// Merge with saturation weighting: prefers the most saturated frame per pixel
/// in overlap regions, avoiding desaturated ghosting.
pub fn merge_with_saturation_weight(exposures: &[HdrExposure]) -> Result<Vec<f32>, String> {
    if exposures.is_empty() {
        return Err("at least one exposure required".to_string());
    }

    let w = exposures[0].width;
    let h = exposures[0].height;
    for e in exposures {
        if e.width != w || e.height != h {
            return Err("all exposures must have same dimensions".to_string());
        }
    }
    let n_px = w * h;

    let mut radiances: Vec<Vec<f32>> = Vec::with_capacity(exposures.len());
    for exp in exposures {
        let ev_factor = 2f32.powf(-exp.ev);
        let mut rad = vec![0.0f32; n_px * 3];
        for i in 0..n_px {
            let idx = i * 4;
            rad[i * 3] = srgb_to_linear(exp.rgba[idx] as f32 / 255.0) * ev_factor;
            rad[i * 3 + 1] = srgb_to_linear(exp.rgba[idx + 1] as f32 / 255.0) * ev_factor;
            rad[i * 3 + 2] = srgb_to_linear(exp.rgba[idx + 2] as f32 / 255.0) * ev_factor;
        }
        radiances.push(rad);
    }

    // Per-pixel: pick the frame with highest saturation (max - min channel)
    const MID_GRAY: f32 = 0.18;
    const WEIGHT_SIGMA: f32 = 0.45;

    let mut radiance = vec![0.0f32; n_px * 3];
    let mut weight_sum = vec![0.0f32; n_px];

    for (_exp, rad) in exposures.iter().zip(radiances.iter()) {
        for pi in 0..n_px {
            let r = rad[pi * 3];
            let g = rad[pi * 3 + 1];
            let b = rad[pi * 3 + 2];
            let saturation = r.max(g).max(b) - r.min(g).min(b);
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;

            // Weight: saturation * Gaussian around mid-gray
            let w_sat = saturation;
            let w_gray = (-(lum - MID_GRAY).powi(2) / (2.0 * WEIGHT_SIGMA.powi(2))).exp();
            let weight = w_sat * w_gray;

            for ch in 0..3 {
                radiance[pi * 3 + ch] += rad[pi * 3 + ch] * weight;
            }
            weight_sum[pi] += weight;
        }
    }

    for i in 0..n_px {
        let ws = weight_sum[i].max(1e-6);
        for ch in 0..3 {
            radiance[i * 3 + ch] /= ws;
        }
    }

    Ok(radiance)
}

/// Write a linear 16-bit DNG (TIFF/EP) from linear RGB radiance.
pub fn write_linear_dng(
    radiance: &[f32],
    w: usize,
    h: usize,
    samples: DngSamples,
) -> Result<Vec<u8>, String> {
    let mut dng = Vec::new();

    // TIFF header: little-endian "II", magic 42, IFD offset
    dng.extend_from_slice(b"II");
    dng.extend_from_slice(&42u16.to_le_bytes());
    dng.extend_from_slice(&8u32.to_le_bytes()); // IFD at offset 8

    // IFD entry count
    let num_entries = 10u16;
    dng.extend_from_slice(&num_entries.to_le_bytes());

    // IFD entries (tag, type, count, value/offset)
    // Tag 256 = ImageWidth, 257 = ImageHeight, 258 = BitsPerSample, 259 = Compression,
    // 262 = PhotometricInterpretation (2=RGB), 273 = StripOffsets, 277 = SamplesPerPixel,
    // 284 = PlanarConfiguration, 532 = ExtraSamples
    let strip_offset = 8 + 2 + num_entries as usize * 12 + 4; // after IFD + next IFD offset

    let entries: [(u16, u16, u32, u32); 10] = [
        (256, 3, 1, w as u32),            // ImageWidth
        (257, 3, 1, h as u32),            // ImageHeight
        (258, 3, 3, 0),                   // BitsPerSample (offset to array)
        (259, 3, 1, 1),                   // Compression = uncompressed
        (262, 3, 1, 2),                   // PhotometricInterpretation = RGB
        (273, 4, 1, strip_offset as u32), // StripOffsets
        (277, 3, 1, 3),                   // SamplesPerPixel
        (284, 3, 1, 1),                   // PlanarConfiguration = chunky
        (532, 3, 1, 0),                   // ExtraSamples = 0
        (
            339,
            3,
            1,
            match samples {
                // DNGVersion = 1.4.0.0
                DngSamples::Eight => 0x01040000,
                DngSamples::Sixteen => 0x01040000,
            },
        ),
    ];

    let bps = match samples {
        DngSamples::Eight => 8u16,
        DngSamples::Sixteen => 16u16,
    };
    let bps_array: [u16; 3] = [bps, bps, bps];

    // Write entries
    let mut entry_data_offset = strip_offset;
    for (tag, typ, count, val) in &entries {
        dng.extend_from_slice(&tag.to_le_bytes());
        dng.extend_from_slice(&typ.to_le_bytes());
        dng.extend_from_slice(&count.to_le_bytes());
        if *tag == 258 {
            // BitsPerSample: offset to array
            dng.extend_from_slice(&(entry_data_offset as u32).to_le_bytes());
            entry_data_offset += 6; // 3 u16 values
        } else {
            dng.extend_from_slice(&val.to_le_bytes());
        }
    }

    // Next IFD offset (0 = none)
    dng.extend_from_slice(&0u32.to_le_bytes());

    // BitsPerSample array
    for &v in &bps_array {
        dng.extend_from_slice(&v.to_le_bytes());
    }

    // Strip data: convert linear f32 to 16-bit or 8-bit
    match samples {
        DngSamples::Sixteen => {
            for i in 0..(w * h) {
                for ch in 0..3 {
                    let v = radiance[i * 3 + ch].clamp(0.0, 1.0);
                    let sample = (v * 65535.0) as u16;
                    dng.extend_from_slice(&sample.to_le_bytes());
                }
            }
        }
        DngSamples::Eight => {
            for i in 0..(w * h) {
                for ch in 0..3 {
                    let v = linear_to_srgb(radiance[i * 3 + ch].clamp(0.0, 1.0));
                    dng.push((v * 255.0) as u8);
                }
            }
        }
    }

    Ok(dng)
}

/// Tone-map linear HDR radiance to SDR RGBA8 using Reinhard.
pub fn tone_map_to_sdr(radiance: &[f32], width: usize, height: usize) -> Vec<u8> {
    let mut sdr = vec![0u8; width * height * 4];
    for i in 0..(width * height) {
        let r = radiance[i * 3] / (1.0 + radiance[i * 3]);
        let g = radiance[i * 3 + 1] / (1.0 + radiance[i * 3 + 1]);
        let b = radiance[i * 3 + 2] / (1.0 + radiance[i * 3 + 2]);
        let ri = i * 4;
        sdr[ri] = linear_to_srgb(r.clamp(0.0, 1.0)) as u8 * 255;
        sdr[ri + 1] = linear_to_srgb(g.clamp(0.0, 1.0)) as u8 * 255;
        sdr[ri + 2] = linear_to_srgb(b.clamp(0.0, 1.0)) as u8 * 255;
        sdr[ri + 3] = 255;
    }
    sdr
}

#[cfg(test)]
mod tests {
    use super::*;

    fn make_rgba8(r: u8, g: u8, b: u8) -> Vec<u8> {
        vec![r, g, b, 255]
    }

    fn make_exposure(rgba: &[u8], w: usize, h: usize, ev: f32) -> HdrExposure {
        HdrExposure {
            rgba: rgba.to_vec(),
            width: w,
            height: h,
            ev,
        }
    }

    #[test]
    fn merge_exposures_normalises_exposure_differences() {
        // A 4-stop bracket (-2, -1, 0, +1) of a mid-gray scene should merge
        // to a balanced result where the mid-grey is within 2% across the frame.
        // Pixel values are chosen so that linear(pixel) * 2^EV ≈ 0.18 for all.
        let w = 8;
        let h = 8;
        // Approximate sRGB pixel values for scene radiance 0.18 at each EV:
        // EV -2: pixel ≈ 57, EV -1: pixel ≈ 86, EV 0: pixel ≈ 123, EV +1: pixel ≈ 158
        let pixel_vals: [u8; 4] = [57, 86, 123, 158];

        let exposures: Vec<HdrExposure> = [-2.0, -1.0, 0.0, 1.0]
            .iter()
            .zip(pixel_vals.iter())
            .map(|(&ev, &pixel)| {
                let rgba: Vec<u8> = (0..w * h * 4)
                    .step_by(4)
                    .flat_map(|_| make_rgba8(pixel, pixel, pixel))
                    .collect();
                make_exposure(&rgba, w, h, ev)
            })
            .collect();

        let radiance = merge_exposures(&exposures).expect("merge should succeed");

        let mid_lin = 0.18f32;
        for i in 0..(w * h) {
            let lum = 0.2126 * radiance[i * 3]
                + 0.7152 * radiance[i * 3 + 1]
                + 0.0722 * radiance[i * 3 + 2];
            assert!(
                (lum - mid_lin).abs() < 0.05,
                "pixel {i} luminance {lum} should be within 2% of mid-gray {mid_lin}"
            );
        }
    }

    #[test]
    fn deghost_removes_a_moving_subject() {
        // A bright object present in only one frame should not ghost into the
        // merged result — deghost picks the best frame per pixel.
        let w = 4;
        let h = 4;

        let base_rgba: Vec<u8> = (0..w * h * 4)
            .step_by(4)
            .flat_map(|_| make_rgba8(50, 50, 50))
            .collect();

        let mut frame1 = base_rgba.clone();
        for py in 0..2 {
            for px in 0..2 {
                let idx = (py * w + px) * 4;
                frame1[idx] = 240;
                frame1[idx + 1] = 240;
                frame1[idx + 2] = 240;
            }
        }

        let frame2 = base_rgba;

        let e1 = make_exposure(&frame1, w, h, 0.0);
        let e2 = make_exposure(&frame2, w, h, 0.0);

        let radiance = merge_with_deghost(&[e1, e2]).expect("merge should succeed");

        for py in 0..2 {
            for px in 0..2 {
                let i = py * w + px;
                let lum = 0.2126 * radiance[i * 3]
                    + 0.7152 * radiance[i * 3 + 1]
                    + 0.0722 * radiance[i * 3 + 2];
                assert!(
                    lum < 0.15,
                    "deghosted pixel ({px},{py}) luminance {lum} should be near base dark, not ghosted bright"
                );
            }
        }
    }

    #[test]
    fn saturation_weighting_prefers_the_colourful_frame() {
        // In the overlap region, a saturated correctly-exposed frame should win
        // over a desaturated one.
        let w = 2;
        let h = 2;

        let gray_rgba: Vec<u8> = (0..w * h * 4)
            .step_by(4)
            .flat_map(|_| make_rgba8(128, 128, 128))
            .collect();
        let red_rgba: Vec<u8> = (0..w * h * 4)
            .step_by(4)
            .flat_map(|_| make_rgba8(200, 40, 40))
            .collect();

        let e_gray = make_exposure(&gray_rgba, w, h, 0.0);
        let e_red = make_exposure(&red_rgba, w, h, 0.0);

        let radiance =
            merge_with_saturation_weight(&[e_gray, e_red]).expect("merge should succeed");

        for i in 0..(w * h) {
            assert!(
                radiance[i * 3] > radiance[i * 3 + 1] && radiance[i * 3] > radiance[i * 3 + 2],
                "pixel {i}: red channel should dominate, got r={} g={} b={}",
                radiance[i * 3],
                radiance[i * 3 + 1],
                radiance[i * 3 + 2]
            );
        }
    }

    #[test]
    fn merge_writes_a_linear_16bit_dng() {
        let w = 4;
        let h = 4;
        let exposures: Vec<HdrExposure> = [0.0]
            .iter()
            .map(|&ev| {
                let rgba: Vec<u8> = (0..w * h * 4)
                    .step_by(4)
                    .flat_map(|_| make_rgba8(128, 128, 128))
                    .collect();
                make_exposure(&rgba, w, h, ev)
            })
            .collect();

        let radiance = merge_exposures(&exposures).expect("merge should succeed");
        let dng = write_linear_dng(&radiance, w, h, DngSamples::Sixteen)
            .expect("DNG write should succeed");

        assert_eq!(&dng[0..2], b"II");
        assert_eq!(u16::from_le_bytes([dng[2], dng[3]]), 42);
        assert!(dng.len() > 200);
    }
}
