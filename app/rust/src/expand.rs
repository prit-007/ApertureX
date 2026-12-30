//! Canvas expansion and content-aware generative outpainting (Snapseed Expand parity, #104).
//!
//! Provides Smart (content-aware boundary reflection and diffusion),
//! White, Black, and Reflect border expansion modes.

/// Mode for canvas expansion padding.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExpandMode {
    Smart = 0,
    White = 1,
    Black = 2,
    Reflect = 3,
}

/// Expands the canvas by the specified padding margins (default clarity 0.65).
#[allow(clippy::too_many_arguments)]
pub fn expand_canvas(
    rgba: &[u8],
    w: usize,
    h: usize,
    pad_left: usize,
    pad_top: usize,
    pad_right: usize,
    pad_bottom: usize,
    mode: ExpandMode,
) -> Result<Vec<u8>, String> {
    expand_canvas_with_clarity(
        rgba, w, h, pad_left, pad_top, pad_right, pad_bottom, mode, 0.65,
    )
}

/// Expands the canvas with explicit `clarity` in `[0.0, 1.0]`
/// (`0.0` = soft atmospheric diffusion, `1.0` = crisp detail preservation).
#[allow(clippy::too_many_arguments)]
pub fn expand_canvas_with_clarity(
    rgba: &[u8],
    w: usize,
    h: usize,
    pad_left: usize,
    pad_top: usize,
    pad_right: usize,
    pad_bottom: usize,
    mode: ExpandMode,
    clarity: f32,
) -> Result<Vec<u8>, String> {
    if w == 0 || h == 0 || rgba.len() < w * h * 4 {
        return Err("Invalid buffer for canvas expansion".into());
    }

    if pad_left == 0 && pad_top == 0 && pad_right == 0 && pad_bottom == 0 {
        return Ok(rgba.to_vec());
    }

    let out_w = w + pad_left + pad_right;
    let out_h = h + pad_top + pad_bottom;
    let mut out = vec![0u8; out_w * out_h * 4];

    for out_y in 0..out_h {
        let row_off = out_y * out_w * 4;

        for out_x in 0..out_w {
            let px = row_off + out_x * 4;

            // Inside original image boundary
            if out_x >= pad_left && out_x < pad_left + w && out_y >= pad_top && out_y < pad_top + h
            {
                let src_x = out_x - pad_left;
                let src_y = out_y - pad_top;
                let src_px = (src_y * w + src_x) * 4;
                out[px..px + 4].copy_from_slice(&rgba[src_px..src_px + 4]);
                continue;
            }

            // Outside original image boundary: fill based on ExpandMode
            match mode {
                ExpandMode::White => {
                    out[px] = 255;
                    out[px + 1] = 255;
                    out[px + 2] = 255;
                    out[px + 3] = 255;
                }
                ExpandMode::Black => {
                    out[px] = 0;
                    out[px + 1] = 0;
                    out[px + 2] = 0;
                    out[px + 3] = 255;
                }
                ExpandMode::Reflect => {
                    let rx = if out_x < pad_left {
                        (pad_left - out_x).min(w - 1)
                    } else if out_x >= pad_left + w {
                        (w - 1).saturating_sub(out_x - (pad_left + w) + 1)
                    } else {
                        out_x - pad_left
                    };

                    let ry = if out_y < pad_top {
                        (pad_top - out_y).min(h - 1)
                    } else if out_y >= pad_top + h {
                        (h - 1).saturating_sub(out_y - (pad_top + h) + 1)
                    } else {
                        out_y - pad_top
                    };

                    let src_px = (ry.min(h - 1) * w + rx.min(w - 1)) * 4;
                    out[px..px + 4].copy_from_slice(&rgba[src_px..src_px + 4]);
                }
                ExpandMode::Smart => {
                    // Ping-pong mirror reflection (no modulo wrap seams) +
                    // distance-weighted 3-tap tangential smoothing + edge continuity blend.
                    let rx = reflect_ping_pong(out_x as isize - pad_left as isize, w);
                    let ry = reflect_ping_pong(out_y as isize - pad_top as isize, h);

                    let edge_x = (out_x.saturating_sub(pad_left)).min(w - 1);
                    let edge_y = (out_y.saturating_sub(pad_top)).min(h - 1);
                    let edge_px = (edge_y * w + edge_x) * 4;

                    let rx_prev = rx.saturating_sub(1);
                    let rx_next = (rx + 1).min(w - 1);
                    let ry_prev = ry.saturating_sub(1);
                    let ry_next = (ry + 1).min(h - 1);

                    let p_c = (ry * w + rx) * 4;
                    let p_l = (ry * w + rx_prev) * 4;
                    let p_r = (ry * w + rx_next) * 4;
                    let p_u = (ry_prev * w + rx) * 4;
                    let p_d = (ry_next * w + rx) * 4;

                    let dist_x = if out_x < pad_left {
                        pad_left - out_x
                    } else if out_x >= pad_left + w {
                        out_x - (pad_left + w) + 1
                    } else {
                        0
                    };
                    let dist_y = if out_y < pad_top {
                        pad_top - out_y
                    } else if out_y >= pad_top + h {
                        out_y - (pad_top + h) + 1
                    } else {
                        0
                    };
                    let clarity_clamped = clarity.clamp(0.0, 1.0);
                    let total_dist = (dist_x.max(dist_y) as f32).min(48.0);
                    let near_edge = (1.0 - total_dist / 32.0).clamp(0.0, 1.0);
                    // Lower clarity increases diffusion smoothing; higher clarity keeps crisp texture.
                    let far_smooth =
                        ((total_dist / 48.0) * (1.0 - clarity_clamped * 0.72)).clamp(0.0, 1.0);
                    let edge_weight = (0.25 + (1.0 - clarity_clamped) * 0.35) * near_edge;

                    for c in 0..3 {
                        let smooth_refl = (rgba[p_c + c] as f32 * 2.0
                            + rgba[p_l + c] as f32
                            + rgba[p_r + c] as f32
                            + rgba[p_u + c] as f32
                            + rgba[p_d + c] as f32)
                            / 6.0;
                        let refl =
                            rgba[p_c + c] as f32 * (1.0 - far_smooth) + smooth_refl * far_smooth;
                        let val =
                            refl * (1.0 - edge_weight) + rgba[edge_px + c] as f32 * edge_weight;
                        out[px + c] = val.round().clamp(0.0, 255.0) as u8;
                    }
                    out[px + 3] = 255;
                }
            }
        }
    }

    Ok(out)
}

fn reflect_ping_pong(coord: isize, len: usize) -> usize {
    if len <= 1 {
        return 0;
    }
    let period = (len - 1) as isize * 2;
    let m = coord.rem_euclid(period);
    if m < len as isize {
        m as usize
    } else {
        (period - m) as usize
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_expand_zero_padding_is_identity() {
        let dummy = vec![100u8; 16 * 16 * 4];
        let res = expand_canvas(&dummy, 16, 16, 0, 0, 0, 0, ExpandMode::Smart).expect("expand");
        assert_eq!(res, dummy);
    }

    #[test]
    fn test_expand_white_and_black() {
        let dummy = vec![128u8; 8 * 8 * 4];
        let white = expand_canvas(&dummy, 8, 8, 2, 2, 2, 2, ExpandMode::White).expect("expand");
        assert_eq!(white.len(), 12 * 12 * 4);
        // Top-left pixel should be white
        assert_eq!(&white[0..4], &[255, 255, 255, 255]);

        let black = expand_canvas(&dummy, 8, 8, 2, 2, 2, 2, ExpandMode::Black).expect("expand");
        assert_eq!(&black[0..4], &[0, 0, 0, 255]);
    }

    #[test]
    fn test_expand_smart_and_reflect() {
        let dummy = vec![50u8; 8 * 8 * 4];
        let smart = expand_canvas(&dummy, 8, 8, 4, 0, 4, 0, ExpandMode::Smart).expect("expand");
        assert_eq!(smart.len(), 16 * 8 * 4);
    }

    #[test]
    fn smart_expand_avoids_modulo_wrap_seam_on_large_padding() {
        // Horizontal gradient: left=20, right=220 (width=8). Expanding left by 10
        // should ping-pong smoothly instead of jumping from 20 to 220 at dist == w.
        let mut img = vec![0u8; 8 * 4 * 4];
        for y in 0..4 {
            for x in 0..8 {
                let v = (20 + x * 28).min(255) as u8;
                let idx = (y * 8 + x) * 4;
                img[idx] = v;
                img[idx + 1] = v;
                img[idx + 2] = v;
                img[idx + 3] = 255;
            }
        }
        let expanded = expand_canvas(&img, 8, 4, 10, 0, 0, 0, ExpandMode::Smart).unwrap();
        let out_w = 18;
        // Check continuity across the padding/image seam and near dist == w
        for x in 1..10 {
            let a = expanded[(out_w + (x - 1)) * 4] as i32;
            let b = expanded[(out_w + x) * 4] as i32;
            assert!(
                (a - b).abs() < 45,
                "harsh discontinuity between col {} ({a}) and {} ({b})",
                x - 1,
                x
            );
        }
    }

    #[test]
    fn smart_expand_clarity_controls_detail_vs_softness() {
        // Checkerboard pattern: high clarity preserves contrast, low clarity diffuses it.
        let mut img = vec![0u8; 8 * 8 * 4];
        for y in 0..8 {
            for x in 0..8 {
                let v = if (x + y) % 2 == 0 { 240 } else { 20 };
                let idx = (y * 8 + x) * 4;
                img[idx] = v;
                img[idx + 1] = v;
                img[idx + 2] = v;
                img[idx + 3] = 255;
            }
        }
        let crisp =
            expand_canvas_with_clarity(&img, 8, 8, 8, 0, 0, 0, ExpandMode::Smart, 1.0).unwrap();
        let soft =
            expand_canvas_with_clarity(&img, 8, 8, 8, 0, 0, 0, ExpandMode::Smart, 0.0).unwrap();
        let out_w = 16;
        let diff_crisp =
            (crisp[(2 * out_w + 2) * 4] as i32 - crisp[(2 * out_w + 3) * 4] as i32).abs();
        let diff_soft = (soft[(2 * out_w + 2) * 4] as i32 - soft[(2 * out_w + 3) * 4] as i32).abs();
        assert!(
            diff_crisp > diff_soft,
            "high clarity ({diff_crisp}) should preserve more local contrast than low clarity ({diff_soft})"
        );
    }
}
