//! Double exposure compositing (Phase 30).
//!
//! Blends two RGBA8 frames of equal dimensions using standard Lightroom/blend modes.

/// Supported double-exposure blend modes.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BlendMode {
    Normal = 0,
    Screen = 1,
    Multiply = 2,
    SoftLight = 3,
    Overlay = 4,
}

impl BlendMode {
    pub fn from_index(idx: u32) -> Self {
        match idx {
            1 => Self::Screen,
            2 => Self::Multiply,
            3 => Self::SoftLight,
            4 => Self::Overlay,
            _ => Self::Normal,
        }
    }
}

fn blend_channel(b: f32, o: f32, mode: BlendMode) -> f32 {
    match mode {
        BlendMode::Normal => o,
        BlendMode::Screen => 1.0 - (1.0 - b) * (1.0 - o),
        BlendMode::Multiply => b * o,
        BlendMode::SoftLight => {
            if o <= 0.5 {
                b - (1.0 - 2.0 * o) * b * (1.0 - b)
            } else {
                let d = if b <= 0.25 {
                    ((16.0 * b - 12.0) * b + 4.0) * b
                } else {
                    b.sqrt()
                };
                b + (2.0 * o - 1.0) * (d - b)
            }
        }
        BlendMode::Overlay => {
            if b <= 0.5 {
                2.0 * b * o
            } else {
                1.0 - 2.0 * (1.0 - b) * (1.0 - o)
            }
        }
    }
}

/// Blends `overlay` over `base` (both RGBA8 of `width * height * 4` bytes).
pub fn blend_frames(
    base: &[u8],
    overlay: &[u8],
    width: u32,
    height: u32,
    opacity: f32,
    mode: BlendMode,
) -> Result<Vec<u8>, String> {
    let expected = (width as usize)
        .checked_mul(height as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "double_exposure: dimension overflow".to_string())?;
    if base.len() != expected || overlay.len() != expected {
        return Err(format!(
            "double_exposure: expected {expected} bytes, got base={} overlay={}",
            base.len(),
            overlay.len()
        ));
    }

    let op = opacity.clamp(0.0, 1.0);
    let mut out = Vec::with_capacity(expected);
    for (b_px, o_px) in base
        .as_chunks::<4>()
        .0
        .iter()
        .zip(overlay.as_chunks::<4>().0.iter())
    {
        let oa = (o_px[3] as f32 / 255.0) * op;
        for ch in 0..3 {
            let bv = b_px[ch] as f32 / 255.0;
            let ov = o_px[ch] as f32 / 255.0;
            let blended = blend_channel(bv, ov, mode);
            let mixed = bv * (1.0 - oa) + blended * oa;
            out.push((mixed.clamp(0.0, 1.0) * 255.0 + 0.5) as u8);
        }
        out.push(b_px[3]);
    }
    Ok(out)
}

/// Bilinearly samples `overlay` (`overlay_w x overlay_h` RGBA8) with normalized
/// `scale` (1.0 = fit canvas), normalized `offset_x`/`offset_y` (in `[-1, 1]`),
/// and blends it in-place onto `base` (`base_w x base_h` RGBA8).
#[allow(clippy::too_many_arguments)]
pub fn blend_transformed_overlay(
    base: &mut [u8],
    base_w: u32,
    base_h: u32,
    overlay: &[u8],
    overlay_w: u32,
    overlay_h: u32,
    opacity: f32,
    mode: BlendMode,
    scale: f32,
    offset_x: f32,
    offset_y: f32,
) -> Result<(), String> {
    let expected_base = (base_w as usize)
        .checked_mul(base_h as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "double_exposure: base dimension overflow".to_string())?;
    let expected_over = (overlay_w as usize)
        .checked_mul(overlay_h as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "double_exposure: overlay dimension overflow".to_string())?;
    if base.len() != expected_base {
        return Err(format!(
            "double_exposure: expected {expected_base} base bytes, got {}",
            base.len()
        ));
    }
    if overlay.len() != expected_over {
        return Err(format!(
            "double_exposure: expected {expected_over} overlay bytes, got {}",
            overlay.len()
        ));
    }
    if base_w == 0 || base_h == 0 || overlay_w == 0 || overlay_h == 0 {
        return Ok(());
    }

    let op = opacity.clamp(0.0, 1.0);
    if op <= 0.0 {
        return Ok(());
    }
    let sc = scale.max(0.05);
    let bw = base_w as usize;
    let bh = base_h as usize;
    let ow = overlay_w as usize;
    let oh = overlay_h as usize;

    for y in 0..bh {
        let ny = (y as f32 + 0.5) / bh as f32;
        let oy_norm = (ny - 0.5 - offset_y) / sc + 0.5;
        if !(0.0..=1.0).contains(&oy_norm) {
            continue;
        }
        let sy = (oy_norm * (oh.saturating_sub(1)) as f32).clamp(0.0, (oh - 1) as f32);
        let y0 = sy.floor() as usize;
        let y1 = (y0 + 1).min(oh - 1);
        let fy = sy - y0 as f32;

        for x in 0..bw {
            let nx = (x as f32 + 0.5) / bw as f32;
            let ox_norm = (nx - 0.5 - offset_x) / sc + 0.5;
            if !(0.0..=1.0).contains(&ox_norm) {
                continue;
            }
            let sx = (ox_norm * (ow.saturating_sub(1)) as f32).clamp(0.0, (ow - 1) as f32);
            let x0 = sx.floor() as usize;
            let x1 = (x0 + 1).min(ow - 1);
            let fx = sx - x0 as f32;

            let p00 = (y0 * ow + x0) * 4;
            let p10 = (y0 * ow + x1) * 4;
            let p01 = (y1 * ow + x0) * 4;
            let p11 = (y1 * ow + x1) * 4;

            let oa_sample = ((1.0 - fx) * (1.0 - fy) * overlay[p00 + 3] as f32
                + fx * (1.0 - fy) * overlay[p10 + 3] as f32
                + (1.0 - fx) * fy * overlay[p01 + 3] as f32
                + fx * fy * overlay[p11 + 3] as f32)
                / 255.0;
            let oa = oa_sample * op;
            let bi = (y * bw + x) * 4;

            for ch in 0..3 {
                let ov = ((1.0 - fx) * (1.0 - fy) * overlay[p00 + ch] as f32
                    + fx * (1.0 - fy) * overlay[p10 + ch] as f32
                    + (1.0 - fx) * fy * overlay[p01 + ch] as f32
                    + fx * fy * overlay[p11 + ch] as f32)
                    / 255.0;
                let bv = base[bi + ch] as f32 / 255.0;
                let blended = blend_channel(bv, ov, mode);
                let mixed = bv * (1.0 - oa) + blended * oa;
                base[bi + ch] = (mixed.clamp(0.0, 1.0) * 255.0 + 0.5) as u8;
            }
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normal_blend_interpolates_by_opacity() {
        let base = vec![0, 0, 0, 255];
        let over = vec![200, 100, 50, 255];
        let out = blend_frames(&base, &over, 1, 1, 0.5, BlendMode::Normal).unwrap();
        assert!((out[0] as i32 - 100).abs() <= 1);
        assert!((out[1] as i32 - 50).abs() <= 1);
        assert!((out[2] as i32 - 25).abs() <= 1);
    }

    #[test]
    fn screen_and_multiply_behave_distinctly() {
        let base = vec![128, 128, 128, 255];
        let over = vec![128, 128, 128, 255];
        let screened = blend_frames(&base, &over, 1, 1, 1.0, BlendMode::Screen).unwrap();
        let multiplied = blend_frames(&base, &over, 1, 1, 1.0, BlendMode::Multiply).unwrap();
        assert!(screened[0] > 160);
        assert!(multiplied[0] < 80);
    }

    #[test]
    fn transformed_overlay_blends_in_place() {
        let mut base = vec![40u8; 4 * 4 * 4];
        for px in base.as_chunks_mut::<4>().0 {
            px[3] = 255;
        }
        let overlay = vec![240u8; 2 * 2 * 4];
        blend_transformed_overlay(
            &mut base,
            4,
            4,
            &overlay,
            2,
            2,
            0.5,
            BlendMode::Screen,
            1.0,
            0.0,
            0.0,
        )
        .expect("blend transformed");
        assert!(base[0] > 120);
    }
}
