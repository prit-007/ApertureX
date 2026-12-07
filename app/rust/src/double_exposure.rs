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
}
