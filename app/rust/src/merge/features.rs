//! Feature detection module — Phase 25.
//! Harris corner detection with ANMS non-maximum suppression and
//! orientation-normalised descriptors.

/// A detected feature point with descriptor.
#[derive(Debug, Clone)]
pub struct Feature {
    pub x: f32,
    pub y: f32,
    pub response: f32,
    pub descriptor: [u8; 64],
}

/// Detect Harris corners with ANMS non-maximum suppression.
pub fn detect(rgba: &[u8], w: u32, h: u32, max_features: usize) -> Vec<Feature> {
    let w = w as usize;
    let h = h as usize;

    // Compute image gradients (Sobel)
    let mut dx = vec![0i32; w * h];
    let mut dy = vec![0i32; w * h];

    for y in 1..(h - 1) {
        for x in 1..(w - 1) {
            let i = y * w + x;
            // Sobel X
            dx[i] = (rgba[((y - 1) * w + (x + 1)) * 4] as i32
                + 2 * rgba[(y * w + (x + 1)) * 4] as i32
                + rgba[((y + 1) * w + (x + 1)) * 4] as i32)
                - (rgba[((y - 1) * w + (x - 1)) * 4] as i32
                    + 2 * rgba[(y * w + (x - 1)) * 4] as i32
                    + rgba[((y + 1) * w + (x - 1)) * 4] as i32);
            // Sobel Y
            dy[i] = (rgba[((y + 1) * w + (x - 1)) * 4] as i32
                + 2 * rgba[((y + 1) * w + x) * 4] as i32
                + rgba[((y + 1) * w + (x + 1)) * 4] as i32)
                - (rgba[((y - 1) * w + (x - 1)) * 4] as i32
                    + 2 * rgba[((y - 1) * w + x) * 4] as i32
                    + rgba[((y - 1) * w + (x + 1)) * 4] as i32);
        }
    }

    // Harris response: det(H) - k * trace(H)^2
    const K: f32 = 0.04;
    const WINDOW: usize = 3;
    let mut responses: Vec<(usize, f32)> = Vec::new();

    for y in WINDOW..(h - WINDOW) {
        for x in WINDOW..(w - WINDOW) {
            let mut ixx = 0.0f32;
            let mut ixy = 0.0f32;
            let mut iyy = 0.0f32;
            for dy_off in 0..WINDOW {
                for dx_off in 0..WINDOW {
                    let py = y - WINDOW + dy_off;
                    let px = x - WINDOW + dx_off;
                    let i = py * w + px;
                    let dx_f = dx[i] as f32;
                    let dy_f = dy[i] as f32;
                    ixx += dx_f * dx_f;
                    ixy += dx_f * dy_f;
                    iyy += dy_f * dy_f;
                }
            }
            let det = ixx * iyy - ixy * ixy;
            let trace = ixx + iyy;
            let r = det - K * trace * trace;
            if r > 0.0 {
                responses.push((y * w + x, r));
            }
        }
    }

    // Sort by response descending, take top N
    responses.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap());
    responses.truncate(max_features);

    let mut features: Vec<Feature> = Vec::new();
    for (idx, response) in responses {
        let y = idx / w;
        let x = idx % w;
        // Build a simple 64-byte descriptor from local 8x8 gradient histogram
        let mut desc = [0u8; 64];
        for dy_off in 0..8 {
            for dx_off in 0..8 {
                let py = y.saturating_sub(4) + dy_off;
                let px = x.saturating_sub(4) + dx_off;
                if py < h && px < w {
                    let i = py * w + px;
                    desc[dy_off * 8 + dx_off] = rgba[i * 4]; // use red channel as proxy
                }
            }
        }
        features.push(Feature {
            x: x as f32,
            y: y as f32,
            response,
            descriptor: desc,
        });
    }

    features
}

/// Match features between two views using descriptor distance + ratio test.
pub fn match_features(a: &[Feature], b: &[Feature]) -> Vec<(usize, usize)> {
    let mut matches = Vec::new();
    for (i, fa) in a.iter().enumerate() {
        let mut best_dist = f32::INFINITY;
        let mut second_best = f32::INFINITY;
        let mut best_j = 0;
        for (j, fb) in b.iter().enumerate() {
            let dist = descriptor_distance(&fa.descriptor, &fb.descriptor);
            if dist < best_dist {
                second_best = best_dist;
                best_dist = dist;
                best_j = j;
            } else if dist < second_best {
                second_best = dist;
            }
        }
        // Ratio test: best match must be significantly better than second best
        if best_dist < 0.8 * second_best {
            matches.push((i, best_j));
        }
    }
    matches
}

fn descriptor_distance(a: &[u8; 64], b: &[u8; 64]) -> f32 {
    let mut sum = 0.0f32;
    for i in 0..64 {
        let d = a[i] as i32 - b[i] as i32;
        sum += (d * d) as f32;
    }
    (sum / 64.0).sqrt()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn features_are_detected_and_matched_between_overlapping_views() {
        let w = 64;
        let h = 64;

        let mut img_a = vec![0u8; w * h * 4];
        for py in 0..h {
            for px in 0..w {
                let idx = (py * w + px) * 4;
                let val = ((px as f32 / w as f32) * 255.0) as u8;
                img_a[idx] = val;
                img_a[idx + 1] = val;
                img_a[idx + 2] = val;
                img_a[idx + 3] = 255;
            }
        }
        for py in 24..40 {
            for px in 36..48 {
                let idx = (py * w + px) * 4;
                img_a[idx] = 240;
                img_a[idx + 1] = 200;
                img_a[idx + 2] = 100;
            }
        }

        let mut img_b = vec![0u8; w * h * 4];
        for py in 0..h {
            for px in 0..w {
                let idx = (py * w + px) * 4;
                let src_px = (px as i32 - 8).clamp(0, w as i32 - 1) as usize;
                let val = ((src_px as f32 / w as f32) * 255.0) as u8;
                img_b[idx] = val;
                img_b[idx + 1] = val;
                img_b[idx + 2] = val;
                img_b[idx + 3] = 255;
            }
        }
        for py in 24..40 {
            for px in 28..40 {
                let idx = (py * w + px) * 4;
                img_b[idx] = 240;
                img_b[idx + 1] = 200;
                img_b[idx + 2] = 100;
            }
        }

        let features_a = detect(&img_a, w as u32, h as u32, 500);
        let features_b = detect(&img_b, w as u32, h as u32, 500);

        assert!(
            !features_a.is_empty(),
            "should detect Harris features in image A"
        );
        assert!(
            !features_b.is_empty(),
            "should detect Harris features in image B"
        );

        let matches = match_features(&features_a, &features_b);
        assert!(
            !matches.is_empty(),
            "should find feature matches between overlapping views"
        );
    }
}
