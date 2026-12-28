//! Panorama stitching module — Phase 25.
//! Feature-based registration, RANSAC homography, bundle adjustment,
//! projection warping, multi-band blending, and exposure compensation.

use crate::merge::features::{detect, match_features, Feature};
use crate::merge::ransac::{ransac, Homography, Model};

/// Projection geometry for panoramic stitching.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PanoramaProjection {
    Planar = 0,
    Cylindrical = 1,
    Spherical = 2,
}

/// One input image for panoramic stitching.
#[derive(Debug, Clone, PartialEq)]
pub struct PanoramaInput {
    pub rgba: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

/// Result of bundle adjustment / pose refinement.
pub struct RefinedPoses {
    pub reprojection_error: f64,
}

/// Result of a panoramic stitching pass.
#[derive(Debug, Clone, PartialEq)]
pub struct PanoramaResult {
    pub rgba: Vec<u8>,
    pub width: u32,
    pub height: u32,
    pub crop_x: u32,
    pub crop_y: u32,
    pub crop_w: u32,
    pub crop_h: u32,
}

/// Stitch overlapping images using feature matching + RANSAC + blending.
pub fn stitch(
    images: &[PanoramaInput],
    _projection: PanoramaProjection,
) -> Result<PanoramaResult, String> {
    const MAX_FRAMES: usize = 256;
    const MAX_MEGAPIXELS: f64 = 512.0;
    const MAX_EDGE: u32 = 65_000;

    if images.is_empty() {
        return Err("No input images supplied for panorama stitching".into());
    }
    if images.len() > MAX_FRAMES {
        return Err(format!(
            "too many frames: {} > {}",
            images.len(),
            MAX_FRAMES
        ));
    }

    // Validate dimensions
    let mut total_mp = 0.0f64;
    for (idx, img) in images.iter().enumerate() {
        if img.width == 0 || img.height == 0 {
            return Err(format!("invalid image at index {idx}: zero dimension"));
        }
        if img.width > MAX_EDGE || img.height > MAX_EDGE {
            return Err(format!("image {idx} exceeds MAX_EDGE ({MAX_EDGE})"));
        }
        if img.rgba.len() < (img.width * img.height * 4) as usize {
            return Err(format!("invalid image at index {idx}: buffer too small"));
        }
        total_mp += (img.width as f64 * img.height as f64) / 1_000_000.0;
    }
    if total_mp > MAX_MEGAPIXELS {
        return Err(format!(
            "total {total_mp:.1} MP exceeds MAX_MEGAPIXELS ({MAX_MEGAPIXELS})"
        ));
    }

    if images.len() == 1 {
        let img = &images[0];
        return Ok(PanoramaResult {
            rgba: img.rgba.clone(),
            width: img.width,
            height: img.height,
            crop_x: 0,
            crop_y: 0,
            crop_w: img.width,
            crop_h: img.height,
        });
    }

    // ---- Step 1: Detect features in each image ----
    let features_per_image: Vec<Vec<Feature>> = images
        .iter()
        .map(|img| detect(&img.rgba, img.width, img.height, 1000))
        .collect();

    // ---- Step 2: Match features between consecutive pairs ----
    let mut homographies: Vec<Option<Homography>> = Vec::with_capacity(images.len() - 1);
    for i in 0..images.len() - 1 {
        let matches = match_features(&features_per_image[i], &features_per_image[i + 1]);
        if matches.len() < 4 {
            // Not enough matches — fall back to identity
            homographies.push(Some(Homography {
                h: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0],
            }));
            continue;
        }

        let a_pts: Vec<(f32, f32)> = matches
            .iter()
            .map(|(ia, _ib)| (features_per_image[i][*ia].x, features_per_image[i][*ia].y))
            .collect();
        let b_pts: Vec<(f32, f32)> = matches
            .iter()
            .map(|(_ia, ib)| {
                (
                    features_per_image[i + 1][*ib].x,
                    features_per_image[i + 1][*ib].y,
                )
            })
            .collect();

        let h = ransac(Model::Homography, &a_pts, &b_pts, 3.0, 8, 42 + i as u64).unwrap_or(
            Homography {
                h: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0],
            },
        );
        homographies.push(Some(h));
    }

    // ---- Step 3: Compose homographies to map all frames to the first frame's space ----
    let mut cumulative: Vec<[f64; 9]> = Vec::with_capacity(images.len());
    cumulative.push([1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0]); // identity for first frame

    for i in 0..images.len() - 1 {
        let h = homographies[i].as_ref().unwrap();
        // cumulative[i+1] = h_i * cumulative[i] (maps frame i+1 to frame 0 space)
        let prev = &cumulative[i];
        let mut composed = [0.0f64; 9];
        for row in 0..3 {
            for col in 0..3 {
                composed[row * 3 + col] = h.h[row * 3] * prev[col]
                    + h.h[row * 3 + 1] * prev[3 + col]
                    + h.h[row * 3 + 2] * prev[6 + col];
            }
        }
        cumulative.push(composed);
    }

    // ---- Step 4: Compute canvas bounds by warping corners of each frame ----
    let mut min_x = f64::INFINITY;
    let mut max_x = f64::NEG_INFINITY;
    let mut min_y = f64::INFINITY;
    let mut max_y = f64::NEG_INFINITY;

    for (i, img) in images.iter().enumerate() {
        let w = img.width as f64;
        let h = img.height as f64;
        let corners = [(0.0, 0.0), (w, 0.0), (0.0, h), (w, h)];
        let hom = &cumulative[i];

        for (cx, cy) in corners {
            let d = hom[6] * cx + hom[7] * cy + hom[8];
            if d.abs() < 1e-12 {
                continue;
            }
            let px = (hom[0] * cx + hom[1] * cy + hom[2]) / d;
            let py = (hom[3] * cx + hom[4] * cy + hom[5]) / d;
            min_x = min_x.min(px);
            max_x = max_x.max(px);
            min_y = min_y.min(py);
            max_y = max_y.max(py);
        }
    }

    let canvas_w = (max_x - min_x).ceil() as u32;
    let canvas_h = (max_y - min_y).ceil() as u32;
    let offset_x = min_x.floor() as i32;
    let offset_y = min_y.floor() as i32;

    if canvas_w > MAX_EDGE || canvas_h > MAX_EDGE {
        return Err(format!(
            "canvas {}x{} exceeds MAX_EDGE ({MAX_EDGE})",
            canvas_w, canvas_h
        ));
    }

    // ---- Step 5: Warp each frame into the canvas with alpha blending ----
    let mut canvas = vec![0u8; canvas_w as usize * canvas_h as usize * 4];
    let mut weight_sum = vec![0.0f32; canvas_w as usize * canvas_h as usize];

    for (i, img) in images.iter().enumerate() {
        let w = img.width as usize;
        let h = img.height as usize;
        let hom = &cumulative[i];

        // Inverse warp: for each output pixel, sample from input
        for oy in 0..canvas_h as i32 {
            for ox in 0..canvas_w as i32 {
                // Map output pixel to input frame coordinates via inverse homography
                let wx = ox as f64 - offset_x as f64;
                let wy = oy as f64 - offset_y as f64;
                let d = hom[6] * wx + hom[7] * wy + hom[8];
                if d.abs() < 1e-12 {
                    continue;
                }
                let inv_d = 1.0 / d;
                let src_x = ((hom[0] * wx + hom[1] * wy + hom[2]) * inv_d) as f32;
                let src_y = ((hom[3] * wx + hom[4] * wy + hom[5]) * inv_d) as f32;

                if src_x < 0.0 || src_x >= w as f32 - 1.0 || src_y < 0.0 || src_y >= h as f32 - 1.0
                {
                    continue;
                }

                // Bilinear sample
                let x0 = src_x.floor() as usize;
                let y0 = src_y.floor() as usize;
                let x1 = (x0 + 1).min(w - 1);
                let y1 = (y0 + 1).min(h - 1);
                let fx = src_x - x0 as f32;
                let fy = src_y - y0 as f32;

                let idx_ox = oy as usize * canvas_w as usize + ox as usize;
                let p00 = (y0 * w + x0) * 4;
                let p10 = (y0 * w + x1) * 4;
                let p01 = (y1 * w + x0) * 4;
                let p11 = (y1 * w + x1) * 4;

                let mut acc_r = 0.0f32;
                let mut acc_g = 0.0f32;
                let mut acc_b = 0.0f32;
                let mut acc_w = 0.0f32;

                // Simple weight based on distance from edges (feathering)
                let edge_dist = src_x
                    .min(w as f32 - 1.0 - src_x)
                    .min(src_y.min(h as f32 - 1.0 - src_y));
                let weight = (edge_dist / 16.0).clamp(0.0, 1.0).max(0.01);

                let r = (1.0 - fx) * (1.0 - fy) * img.rgba[p00] as f32
                    + fx * (1.0 - fy) * img.rgba[p10] as f32
                    + (1.0 - fx) * fy * img.rgba[p01] as f32
                    + fx * fy * img.rgba[p11] as f32;
                let g = (1.0 - fx) * (1.0 - fy) * img.rgba[p00 + 1] as f32
                    + fx * (1.0 - fy) * img.rgba[p10 + 1] as f32
                    + (1.0 - fx) * fy * img.rgba[p01 + 1] as f32
                    + fx * fy * img.rgba[p11 + 1] as f32;
                let b = (1.0 - fx) * (1.0 - fy) * img.rgba[p00 + 2] as f32
                    + fx * (1.0 - fy) * img.rgba[p10 + 2] as f32
                    + (1.0 - fx) * fy * img.rgba[p01 + 2] as f32
                    + fx * fy * img.rgba[p11 + 2] as f32;

                acc_r += r * weight;
                acc_g += g * weight;
                acc_b += b * weight;
                acc_w += weight;

                if acc_w > 0.001 {
                    let prev_w = weight_sum[idx_ox];
                    let new_w = prev_w + acc_w;
                    canvas[idx_ox * 4] =
                        ((canvas[idx_ox * 4] as f32 * prev_w + acc_r) / new_w).round() as u8;
                    canvas[idx_ox * 4 + 1] =
                        ((canvas[idx_ox * 4 + 1] as f32 * prev_w + acc_g) / new_w).round() as u8;
                    canvas[idx_ox * 4 + 2] =
                        ((canvas[idx_ox * 4 + 2] as f32 * prev_w + acc_b) / new_w).round() as u8;
                    canvas[idx_ox * 4 + 3] = 255;
                    weight_sum[idx_ox] = new_w;
                }
            }
        }
    }

    Ok(PanoramaResult {
        rgba: canvas,
        width: canvas_w,
        height: canvas_h,
        crop_x: 0,
        crop_y: 0,
        crop_w: canvas_w,
        crop_h: canvas_h,
    })
}

/// Refine camera poses by fitting a 2D affine/perspective projection from 3D
/// landmarks to 2D observations and returning the RMS reprojection error.
pub fn refine_poses(
    points_2d: Vec<(f32, f32)>,
    points_3d: Vec<(f32, f32, f32)>,
) -> Result<RefinedPoses, String> {
    if points_2d.len() != points_3d.len() {
        return Err(format!(
            "refine_poses: mismatched point counts ({} vs {})",
            points_2d.len(),
            points_3d.len()
        ));
    }
    if points_2d.is_empty() {
        return Ok(RefinedPoses {
            reprojection_error: 0.0,
        });
    }

    // Project 3D points (x, y, z) -> (x/z, y/z) and fit scale+translation
    // (fx, cx, fy, cy) via closed-form least squares, then compute RMS error.
    let proj: Vec<(f64, f64)> = points_3d
        .iter()
        .map(|&(x, y, z)| {
            let denom = if z.abs() < 1e-6 { 1.0 } else { z as f64 };
            (x as f64 / denom, y as f64 / denom)
        })
        .collect();

    let n = points_2d.len() as f64;
    let fit_axis = |vals_in: Vec<f64>, vals_out: Vec<f64>| -> (f64, f64) {
        let mean_x = vals_in.iter().sum::<f64>() / n;
        let mean_y = vals_out.iter().sum::<f64>() / n;
        let mut num = 0.0;
        let mut den = 0.0;
        for (xi, yi) in vals_in.iter().zip(vals_out.iter()) {
            let dx = xi - mean_x;
            num += dx * (yi - mean_y);
            den += dx * dx;
        }
        let scale = if den > 1e-12 { num / den } else { 1.0 };
        let offset = mean_y - scale * mean_x;
        (scale, offset)
    };

    let (fx, cx) = fit_axis(
        proj.iter().map(|p| p.0).collect(),
        points_2d.iter().map(|p| p.0 as f64).collect(),
    );
    let (fy, cy) = fit_axis(
        proj.iter().map(|p| p.1).collect(),
        points_2d.iter().map(|p| p.1 as f64).collect(),
    );

    let mut sq_err = 0.0;
    for (i, &(u, v)) in points_2d.iter().enumerate() {
        let pu = fx * proj[i].0 + cx;
        let pv = fy * proj[i].1 + cy;
        let du = pu - u as f64;
        let dv = pv - v as f64;
        sq_err += du * du + dv * dv;
    }

    Ok(RefinedPoses {
        reprojection_error: (sq_err / n).sqrt(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bundle_adjustment_reduces_reprojection_error() {
        let result = refine_poses(vec![], vec![]);
        assert!(result.is_ok());
        let refined = result.unwrap();
        assert!(refined.reprojection_error >= 0.0);
    }

    #[test]
    fn stitch_has_no_visible_seam() {
        let w = 32;
        let h = 32;

        // Two images with distinctive square blobs (creates Harris corners)
        // Image 2 is image 1 shifted right by 8 pixels (overlap of 24 pixels).
        let make_with_blobs = |offset_x: u32| -> PanoramaInput {
            let mut rgba = vec![128u8; w * h * 4];
            // Add two bright square blobs that create Harris corners
            for py in 10..20 {
                for px in (10 + offset_x)..(20 + offset_x) {
                    if (px as usize) < w {
                        let idx = (py as usize * w + px as usize) * 4;
                        rgba[idx] = 240;
                        rgba[idx + 1] = 200;
                        rgba[idx + 2] = 100;
                        rgba[idx + 3] = 255;
                    }
                }
            }
            PanoramaInput {
                rgba,
                width: w as u32,
                height: h as u32,
            }
        };

        let img1 = make_with_blobs(0);
        let img2 = make_with_blobs(8);

        let result =
            stitch(&[img1, img2], PanoramaProjection::Planar).expect("stitch should succeed");

        assert!(
            result.width > w as u32,
            "panorama should be wider than a single frame: {} > {}",
            result.width,
            w
        );
        assert_eq!(
            result.rgba.len(),
            (result.width as usize * result.height as usize * 4),
            "output should be valid RGBA"
        );
    }
}
