//! RANSAC homography estimation — Phase 25.
//! Deterministic RANSAC with seeded RNG for reproducible results.

/// Geometric model type.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Model {
    Homography,
}

/// Fitted homography matrix (3x3, row-major).
#[derive(Debug, Clone)]
pub struct Homography {
    pub h: [f64; 9],
}

/// Direct Linear Transform (DLT) homography estimation from 4+ point pairs.
///
/// Sets h33 = 1 and solves the resulting 8x8 linear system for the remaining
/// 8 homography coefficients. Requires at least 4 non-degenerate point pairs.
#[allow(clippy::needless_range_loop)]
fn dlt(a: &[(f32, f32)], b: &[(f32, f32)]) -> Option<Homography> {
    if a.len() < 4 || b.len() < 4 || a.len() != b.len() {
        return None;
    }

    // Use the first 4 points. Build 8 equations:
    // x' = (h11*x + h12*y + h13) / (h31*x + h32*y + 1)   [h33 = 1]
    // y' = (h21*x + h22*y + h23) / (h31*x + h32*y + 1)
    //
    // Rearranged:
    // h11*x + h12*y + h13 - x'*h31*x - x'*h32*y = x'
    // h21*x + h22*y + h23 - y'*h31*x - y'*h32*y = y'
    //
    // Unknowns: [h11, h12, h13, h21, h22, h23, h31, h32]

    let n = a.len().min(4);
    let mut mat: Vec<Vec<f64>> = vec![vec![0.0; 9]; 8]; // 8 rows, 8 unknowns + rhs

    for i in 0..n {
        let x = a[i].0 as f64;
        let y = a[i].1 as f64;
        let xp = b[i].0 as f64;
        let yp = b[i].1 as f64;

        // Row 2i: x' equation
        mat[2 * i][0] = x;
        mat[2 * i][1] = y;
        mat[2 * i][2] = 1.0;
        mat[2 * i][3] = 0.0;
        mat[2 * i][4] = 0.0;
        mat[2 * i][5] = 0.0;
        mat[2 * i][6] = -xp * x;
        mat[2 * i][7] = -xp * y;
        mat[2 * i][8] = xp;

        // Row 2i+1: y' equation
        mat[2 * i + 1][0] = 0.0;
        mat[2 * i + 1][1] = 0.0;
        mat[2 * i + 1][2] = 0.0;
        mat[2 * i + 1][3] = x;
        mat[2 * i + 1][4] = y;
        mat[2 * i + 1][5] = 1.0;
        mat[2 * i + 1][6] = -yp * x;
        mat[2 * i + 1][7] = -yp * y;
        mat[2 * i + 1][8] = yp;
    }

    // Gaussian elimination with partial pivoting
    for col in 0..8 {
        // Find pivot
        let mut pivot_row = col;
        let mut max_val = mat[col][col].abs();
        for row in (col + 1)..8 {
            if mat[row][col].abs() > max_val {
                max_val = mat[row][col].abs();
                pivot_row = row;
            }
        }

        if max_val < 1e-12 {
            return None; // Singular system
        }

        // Swap rows
        mat.swap(col, pivot_row);

        // Eliminate below
        let pivot = mat[col][col];
        for row in (col + 1)..8 {
            let factor = mat[row][col] / pivot;
            for k in col..9 {
                mat[row][k] -= factor * mat[col][k];
            }
        }
    }

    // Back substitution
    let mut h = [0.0f64; 8];
    for col in (0..8).rev() {
        let mut sum = mat[col][8];
        for k in (col + 1)..8 {
            sum -= mat[col][k] * h[k];
        }
        h[col] = sum / mat[col][col];
    }

    Some(Homography {
        h: [h[0], h[1], h[2], h[3], h[4], h[5], h[6], h[7], 1.0],
    })
}

/// Squared transfer error of a point through a homography.
pub fn transfer_error2(h: &[f64; 9], ax: f32, ay: f32, bx: f32, by: f32) -> f64 {
    let x = ax as f64;
    let y = ay as f64;
    let bx = bx as f64;
    let by = by as f64;

    let d = h[6] * x + h[7] * y + h[8];
    if d.abs() < 1e-12 {
        return f64::INFINITY;
    }

    let px = (h[0] * x + h[1] * y + h[2]) / d;
    let py = (h[3] * x + h[4] * y + h[5]) / d;

    (px - bx).powi(2) + (py - by).powi(2)
}

/// Deterministic RANSAC homography estimation.
pub fn ransac(
    _model: Model,
    a: &[(f32, f32)],
    b: &[(f32, f32)],
    threshold: f64,
    min_inliers: usize,
    seed: u64,
) -> Result<Homography, String> {
    if a.len() < 4 || b.len() < 4 || a.len() != b.len() {
        return Err("need at least 4 corresponding points".to_string());
    }

    let n = a.len();
    let best_sample_size = 4;
    let max_iterations = 1000;
    let mut best_h: Option<Homography> = None;
    let mut best_inlier_count = 0usize;

    // Simple LCG for deterministic random numbers
    let mut state = seed;
    let mut rand = move || {
        state = state.wrapping_mul(1_103_515_245).wrapping_add(12_345);
        ((state >> 16) & 0x7FFF) as f64 / 0x7FFF as f64
    };

    for _ in 0..max_iterations {
        // Pick 4 distinct random indices
        let mut idx: Vec<usize> = (0..n).collect();
        // Fisher-Yates shuffle (partial)
        for i in 0..best_sample_size {
            let j = i + (rand() * (n - i) as f64) as usize;
            idx.swap(i, j);
        }

        let sample_a: Vec<(f32, f32)> = idx[..best_sample_size].iter().map(|&i| a[i]).collect();
        let sample_b: Vec<(f32, f32)> = idx[..best_sample_size].iter().map(|&i| b[i]).collect();

        let h = match dlt(&sample_a, &sample_b) {
            Some(h) => h,
            None => continue,
        };

        // Count inliers
        let mut inlier_count = 0;
        for i in 0..n {
            let err = transfer_error2(&h.h, a[i].0, a[i].1, b[i].0, b[i].1);
            if err.sqrt() < threshold {
                inlier_count += 1;
            }
        }

        if inlier_count > best_inlier_count {
            best_inlier_count = inlier_count;
            best_h = Some(h);
        }

        if best_inlier_count >= n {
            break;
        }
    }

    match best_h {
        Some(h) if best_inlier_count >= min_inliers => Ok(h),
        _ => Err("RANSAC failed to find a valid homography".to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ransac_finds_the_homography_from_synthetic_features() {
        let a_pts: Vec<(f32, f32)> = vec![
            (10.0, 10.0),
            (50.0, 10.0),
            (10.0, 50.0),
            (50.0, 50.0),
            (30.0, 30.0),
            (70.0, 20.0),
            (20.0, 70.0),
        ];

        let b_pts: Vec<(f32, f32)> = a_pts.iter().map(|(x, y)| (x + 100.0, y + 50.0)).collect();

        let h =
            ransac(Model::Homography, &a_pts, &b_pts, 2.0, 4, 42).expect("RANSAC should succeed");

        for ((ax, ay), (bx, by)) in a_pts.iter().zip(b_pts.iter()) {
            let err = transfer_error2(&h.h, *ax, *ay, *bx, *by);
            assert!(
                err.sqrt() < 1.0,
                "transfer error sqrt({err}) should be < 1.0 for point ({ax},{ay})"
            );
        }
    }
}
