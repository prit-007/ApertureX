//! Dense block-matching optical flow estimation and bilinear warping (Phase 25).

/// Estimate dense 2D optical flow `(dx, dy)` per pixel from `a` to `b`.
/// Returns a `Vec<f32>` of length `w * h * 2` (`[dx0, dy0, dx1, dy1, ...]`).
pub fn estimate(a: &[u8], b: &[u8], w: u32, h: u32) -> Result<Vec<f32>, String> {
    let expected = (w as usize)
        .checked_mul(h as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "optical flow: dimension overflow".to_string())?;
    if a.len() != expected || b.len() != expected {
        return Err(format!(
            "optical flow: expected {expected} bytes, got a={} b={}",
            a.len(),
            b.len()
        ));
    }
    if w == 0 || h == 0 {
        return Ok(Vec::new());
    }

    let wi = w as usize;
    let hi = h as usize;
    let luma = |rgba: &[u8]| -> Vec<f32> {
        (0..wi * hi)
            .map(|i| {
                let o = i * 4;
                0.299 * rgba[o] as f32 + 0.587 * rgba[o + 1] as f32 + 0.114 * rgba[o + 2] as f32
            })
            .collect()
    };
    let la = luma(a);
    let lb = luma(b);

    let radius: isize = 2;
    let search: isize = 4;
    let mut flow = vec![0.0f32; wi * hi * 2];

    for y in 0..hi {
        for x in 0..wi {
            let mut best_dx = 0isize;
            let mut best_dy = 0isize;
            let mut best_sad = f32::INFINITY;

            for sy in -search..=search {
                for sx in -search..=search {
                    let mut sad = 0.0f32;
                    let mut count = 0usize;
                    for py in -radius..=radius {
                        let ay = y as isize + py;
                        let by = ay + sy;
                        if ay < 0 || ay >= hi as isize || by < 0 || by >= hi as isize {
                            continue;
                        }
                        for px in -radius..=radius {
                            let ax = x as isize + px;
                            let bx = ax + sx;
                            if ax < 0 || ax >= wi as isize || bx < 0 || bx >= wi as isize {
                                continue;
                            }
                            let va = la[ay as usize * wi + ax as usize];
                            let vb = lb[by as usize * wi + bx as usize];
                            sad += (va - vb).abs();
                            count += 1;
                        }
                    }
                    if count > 0 {
                        let mean_sad = sad / count as f32;
                        // Prefer smaller displacement on exact ties.
                        let tie = (sx * sx + sy * sy) as f32 * 1e-4;
                        let score = mean_sad + tie;
                        if score < best_sad {
                            best_sad = score;
                            best_dx = sx;
                            best_dy = sy;
                        }
                    }
                }
            }

            let idx = (y * wi + x) * 2;
            flow[idx] = best_dx as f32;
            flow[idx + 1] = best_dy as f32;
        }
    }

    Ok(flow)
}

/// Bilinearly warp an RGBA8 image using a `w * h * 2` flow field `(dx, dy)`.
pub fn warp(rgba: &[u8], flow: &[f32], w: u32, h: u32) -> Result<Vec<u8>, String> {
    let n_px = (w as usize)
        .checked_mul(h as usize)
        .ok_or_else(|| "optical flow warp: dimension overflow".to_string())?;
    let expected_rgba = n_px
        .checked_mul(4)
        .ok_or_else(|| "optical flow warp: byte overflow".to_string())?;
    let expected_flow = n_px
        .checked_mul(2)
        .ok_or_else(|| "optical flow warp: flow overflow".to_string())?;
    if rgba.len() != expected_rgba {
        return Err(format!(
            "optical flow warp: expected {expected_rgba} rgba bytes, got {}",
            rgba.len()
        ));
    }
    if flow.len() != expected_flow {
        return Err(format!(
            "optical flow warp: expected {expected_flow} flow floats, got {}",
            flow.len()
        ));
    }
    if w == 0 || h == 0 {
        return Ok(Vec::new());
    }

    let wi = w as usize;
    let hi = h as usize;
    let mut out = vec![0u8; expected_rgba];

    for y in 0..hi {
        for x in 0..wi {
            let fidx = (y * wi + x) * 2;
            let sx = (x as f32 + flow[fidx]).clamp(0.0, (wi - 1) as f32);
            let sy = (y as f32 + flow[fidx + 1]).clamp(0.0, (hi - 1) as f32);

            let x0 = sx.floor() as usize;
            let y0 = sy.floor() as usize;
            let x1 = (x0 + 1).min(wi - 1);
            let y1 = (y0 + 1).min(hi - 1);
            let fx = sx - x0 as f32;
            let fy = sy - y0 as f32;

            let p00 = (y0 * wi + x0) * 4;
            let p10 = (y0 * wi + x1) * 4;
            let p01 = (y1 * wi + x0) * 4;
            let p11 = (y1 * wi + x1) * 4;
            let dst = (y * wi + x) * 4;

            for c in 0..4 {
                let v = (1.0 - fx) * (1.0 - fy) * rgba[p00 + c] as f32
                    + fx * (1.0 - fy) * rgba[p10 + c] as f32
                    + (1.0 - fx) * fy * rgba[p01 + c] as f32
                    + fx * fy * rgba[p11 + c] as f32;
                out[dst + c] = v.round().clamp(0.0, 255.0) as u8;
            }
        }
    }

    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn flow_estimate_detects_horizontal_shift_and_warp_aligns() {
        let w = 16u32;
        let h = 16u32;
        let mut a = vec![20u8; (w * h * 4) as usize];
        let mut b = vec![20u8; (w * h * 4) as usize];

        for y in 5..11 {
            for x in 4..8 {
                let ia = ((y * w + x) * 4) as usize;
                a[ia] = 230;
                a[ia + 1] = 230;
                a[ia + 2] = 230;
                a[ia + 3] = 255;

                let ib = ((y * w + (x + 2)) * 4) as usize;
                b[ib] = 230;
                b[ib + 1] = 230;
                b[ib + 2] = 230;
                b[ib + 3] = 255;
            }
        }

        let flow = estimate(&a, &b, w, h).expect("estimate flow");
        assert_eq!(flow.len(), (w * h * 2) as usize);
        let center = ((8 * w + 6) * 2) as usize;
        assert!(
            (flow[center] - 2.0).abs() <= 0.5,
            "expected dx ~2.0, got {}",
            flow[center]
        );

        let warped = warp(&b, &flow, w, h).expect("warp");
        let check_px = ((8 * w + 6) * 4) as usize;
        assert!(
            warped[check_px] > 200,
            "warped pixel should match bright patch, got {}",
            warped[check_px]
        );
    }
}
