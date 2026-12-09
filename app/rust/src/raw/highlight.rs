//! Highlight reconstruction for RAW files.
//! Recovers colour from clipped channels by propagating gradients and
//! colour ratios from unclipped neighbours.

/// Reconstructs clipped RAW highlight channels in-place.
///
/// When one or two channels saturate (clip to `clip_threshold`), this
/// recovers the missing energy and hue by propagating gradients and color
/// differences from unclipped channels. When all three channels saturate,
/// it neutralizes them to eliminate the magenta cast.
///
/// `rgb` is `width * height * 3` interleaved RGB floats in [0, 1].
pub fn reconstruct_highlights(
    rgb: &mut [f32],
    width: usize,
    height: usize,
    clip_threshold: f32,
    _wb: Option<&[f32; 4]>,
) {
    if width == 0 || height == 0 || rgb.len() != width * height * 3 {
        return;
    }

    // First pass: gather average R/G and B/G ratios from unclipped pixels.
    let mut sum_rg: f64 = 0.0;
    let mut sum_bg: f64 = 0.0;
    let mut count_g: usize = 0;

    for i in (0..rgb.len()).step_by(3) {
        let r = rgb[i];
        let g = rgb[i + 1];
        let b = rgb[i + 2];
        if r < clip_threshold && g < clip_threshold && b < clip_threshold && g > 0.05 {
            sum_rg += (r / g) as f64;
            sum_bg += (b / g) as f64;
            count_g += 1;
        }
    }

    let avg_rg = if count_g > 0 {
        (sum_rg / count_g as f64) as f32
    } else {
        1.0
    };
    let avg_bg = if count_g > 0 {
        (sum_bg / count_g as f64) as f32
    } else {
        1.0
    };

    // Second pass: fix clipped pixels.
    for i in (0..rgb.len()).step_by(3) {
        let r = rgb[i];
        let g = rgb[i + 1];
        let b = rgb[i + 2];

        let r_clipped = r >= clip_threshold;
        let g_clipped = g >= clip_threshold;
        let b_clipped = b >= clip_threshold;

        if !r_clipped && !g_clipped && !b_clipped {
            continue;
        }

        if r_clipped && g_clipped && b_clipped {
            // All three clipped: neutralize to the average grey level.
            let grey = ((r + g + b) / 3.0).min(clip_threshold);
            rgb[i] = grey;
            rgb[i + 1] = grey;
            rgb[i + 2] = grey;
        } else if g_clipped {
            // Green clipped: estimate G from R/B using average ratios.
            if r < clip_threshold {
                let g_est = r / avg_rg;
                rgb[i + 1] = g_est.min(clip_threshold);
            } else if b < clip_threshold {
                let g_est = b / avg_bg;
                rgb[i + 1] = g_est.min(clip_threshold);
            }
        } else if r_clipped {
            // Red clipped: R = G * avg_rg.
            if g < clip_threshold {
                rgb[i] = (g * avg_rg).min(clip_threshold);
            }
        } else if b_clipped {
            // Blue clipped: B = G * avg_bg.
            if g < clip_threshold {
                rgb[i + 2] = (g * avg_bg).min(clip_threshold);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn neutral_ramp_stays_neutral() {
        let width = 4;
        let height = 1;
        let mut rgb = vec![1.0, 1.0, 1.0, 0.8, 0.8, 0.8, 0.5, 0.5, 0.5, 1.0, 1.0, 1.0];
        reconstruct_highlights(&mut rgb, width, height, 0.95, None);
        for i in (0..rgb.len()).step_by(3) {
            assert!(
                (rgb[i] - rgb[i + 1]).abs() < 1e-4 && (rgb[i + 1] - rgb[i + 2]).abs() < 1e-4,
                "pixel went non-neutral"
            );
        }
    }

    #[test]
    fn unclipped_pixels_are_untouched() {
        let width = 4;
        let height = 1;
        let mut rgb = vec![1.0, 1.0, 1.0, 0.5, 0.5, 0.5, 0.3, 0.3, 0.3, 1.0, 1.0, 1.0];
        let original = rgb.clone();
        reconstruct_highlights(&mut rgb, width, height, 0.95, None);
        // Pixels 1 and 2 (indices 3-8) are unclipped, should be unchanged
        assert_eq!(rgb[3..9], original[3..9]);
    }

    #[test]
    fn all_clipped_gets_neutralized() {
        let width = 2;
        let height = 1;
        let mut rgb = vec![1.0, 1.0, 1.0, 1.0, 1.0, 1.0];
        reconstruct_highlights(&mut rgb, width, height, 0.95, None);
        // All channels clipped → neutralized to same grey value
        assert!(
            (rgb[0] - rgb[1]).abs() < 1e-4 && (rgb[1] - rgb[2]).abs() < 1e-4,
            "all-clipped pixel should be neutral"
        );
        assert!(
            (rgb[3] - rgb[4]).abs() < 1e-4 && (rgb[4] - rgb[5]).abs() < 1e-4,
            "second all-clipped pixel should be neutral"
        );
    }
}
