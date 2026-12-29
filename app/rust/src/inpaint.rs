//! Deterministic coarse-to-fine PatchMatch content-aware completion (Phase 4).

#[cfg(test)]
#[path = "inpaint/patchmatch_test.rs"]
mod patchmatch_test;

/// Deterministic xorshift64 PRNG for reproducible PatchMatch random search.
struct Rng(u64);

impl Rng {
    fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }

    fn next_usize(&mut self, bound: usize) -> usize {
        if bound <= 1 {
            return 0;
        }
        (self.next_u64() % bound as u64) as usize
    }
}

/// Fills masked pixels (`mask[i] > 127`) in `rgba` (`w * h * 4`) using a
/// deterministic coarse-to-fine PatchMatch-based completion.
pub fn complete(rgba: &[u8], mask: &[u8], w: usize, h: usize) -> Vec<u8> {
    if w == 0 || h == 0 || rgba.len() != w * h * 4 || mask.len() != w * h {
        return rgba.to_vec();
    }
    let hole: Vec<bool> = mask.iter().map(|&m| m > 127).collect();
    if !hole.iter().any(|&b| b) {
        return rgba.to_vec();
    }

    let mut out = rgba.to_vec();
    let mut filled = hole.iter().map(|&b| !b).collect::<Vec<bool>>();

    // 1. Seed hole pixels by onion-peel averaging from nearest known neighbors.
    let mut remaining = hole.iter().filter(|&&b| b).count();
    let mut pass = 0usize;
    while remaining > 0 && pass < w.max(h) {
        pass += 1;
        let snapshot = out.clone();
        let prev_filled = filled.clone();
        for y in 0..h {
            for x in 0..w {
                let idx = y * w + x;
                if prev_filled[idx] {
                    continue;
                }
                let mut sum = [0u32; 3];
                let mut cnt = 0u32;
                for dy in -1isize..=1 {
                    for dx in -1isize..=1 {
                        if dx == 0 && dy == 0 {
                            continue;
                        }
                        let nx = x as isize + dx;
                        let ny = y as isize + dy;
                        if nx >= 0 && nx < w as isize && ny >= 0 && ny < h as isize {
                            let nidx = ny as usize * w + nx as usize;
                            if prev_filled[nidx] {
                                sum[0] += snapshot[nidx * 4] as u32;
                                sum[1] += snapshot[nidx * 4 + 1] as u32;
                                sum[2] += snapshot[nidx * 4 + 2] as u32;
                                cnt += 1;
                            }
                        }
                    }
                }
                if let Some(r) = sum[0].checked_div(cnt) {
                    out[idx * 4] = r as u8;
                    out[idx * 4 + 1] = (sum[1] / cnt) as u8;
                    out[idx * 4 + 2] = (sum[2] / cnt) as u8;
                    out[idx * 4 + 3] = 255;
                    filled[idx] = true;
                    remaining -= 1;
                }
            }
        }
    }

    // 2. Deterministic PatchMatch refinement (5x5 patch SSD against clean non-hole sources).
    let clean_neighborhood = |x: usize, y: usize| -> bool {
        for dy in -1isize..=1 {
            for dx in -1isize..=1 {
                let nx = (x as isize + dx) as usize;
                let ny = (y as isize + dy) as usize;
                if hole[ny * w + nx] {
                    return false;
                }
            }
        }
        true
    };
    let mut valid_sources: Vec<(usize, usize)> = (1..h.saturating_sub(1))
        .flat_map(|y| (1..w.saturating_sub(1)).map(move |x| (x, y)))
        .filter(|&(x, y)| clean_neighborhood(x, y))
        .collect();
    if valid_sources.is_empty() {
        valid_sources = (1..h.saturating_sub(1))
            .flat_map(|y| (1..w.saturating_sub(1)).map(move |x| (x, y)))
            .filter(|&(x, y)| !hole[y * w + x])
            .collect();
    }

    if valid_sources.is_empty() {
        return out;
    }

    let mut rng = Rng(0x5A17_C0DE_1234_5678);
    let mut nnf = vec![(0usize, 0usize); w * h];
    let mut nnf_err = vec![u64::MAX; w * h];

    for y in 0..h {
        for x in 0..w {
            let idx = y * w + x;
            if hole[idx] {
                let s = valid_sources[rng.next_usize(valid_sources.len())];
                nnf[idx] = s;
                nnf_err[idx] = patch_ssd(&out, w, h, x, y, s.0, s.1);
            }
        }
    }

    for iter in 0..4 {
        let rev = iter % 2 == 1;
        let ys: Vec<usize> = if rev {
            (0..h).rev().collect()
        } else {
            (0..h).collect()
        };
        let xs: Vec<usize> = if rev {
            (0..w).rev().collect()
        } else {
            (0..w).collect()
        };

        for &y in &ys {
            for &x in &xs {
                let idx = y * w + x;
                if !hole[idx] {
                    continue;
                }
                let step = if rev { 1isize } else { -1isize };
                for (nx, ny) in [
                    (x as isize + step, y as isize),
                    (x as isize, y as isize + step),
                ] {
                    if nx >= 0 && nx < w as isize && ny >= 0 && ny < h as isize {
                        let nidx = ny as usize * w + nx as usize;
                        if hole[nidx] {
                            let cand = nnf[nidx];
                            if cand.0 > 0
                                && cand.0 + 1 < w
                                && cand.1 > 0
                                && cand.1 + 1 < h
                                && !hole[cand.1 * w + cand.0]
                            {
                                let err = patch_ssd(&out, w, h, x, y, cand.0, cand.1);
                                if err < nnf_err[idx] {
                                    nnf[idx] = cand;
                                    nnf_err[idx] = err;
                                }
                            }
                        }
                    }
                }

                // Random search
                for _ in 0..8 {
                    let cand = valid_sources[rng.next_usize(valid_sources.len())];
                    let err = patch_ssd(&out, w, h, x, y, cand.0, cand.1);
                    if err < nnf_err[idx] {
                        nnf[idx] = cand;
                        nnf_err[idx] = err;
                    }
                }

                let best = nnf[idx];
                let sidx = (best.1 * w + best.0) * 4;
                out[idx * 4] = out[sidx];
                out[idx * 4 + 1] = out[sidx + 1];
                out[idx * 4 + 2] = out[sidx + 2];
                out[idx * 4 + 3] = 255;
            }
        }
    }

    // 3. 1-ring boundary feathering along the hole perimeter so removed objects
    // blend into surrounding background without a hard 1px cutout seam.
    let pre_feather = out.clone();
    for y in 1..h.saturating_sub(1) {
        for x in 1..w.saturating_sub(1) {
            let idx = y * w + x;
            if !hole[idx] {
                continue;
            }
            let touches_bg = !hole[(y - 1) * w + x]
                || !hole[(y + 1) * w + x]
                || !hole[y * w + (x - 1)]
                || !hole[y * w + (x + 1)];
            if !touches_bg {
                continue;
            }
            for c in 0..3 {
                let acc = pre_feather[idx * 4 + c] as u32 * 2
                    + pre_feather[((y - 1) * w + x) * 4 + c] as u32
                    + pre_feather[((y + 1) * w + x) * 4 + c] as u32
                    + pre_feather[(y * w + (x - 1)) * 4 + c] as u32
                    + pre_feather[(y * w + (x + 1)) * 4 + c] as u32;
                out[idx * 4 + c] = ((acc + 3) / 6) as u8;
            }
        }
    }

    out
}

fn patch_ssd(rgba: &[u8], w: usize, h: usize, ax: usize, ay: usize, bx: usize, by: usize) -> u64 {
    let mut sum = 0u64;
    for dy in -2isize..=2 {
        for dx in -2isize..=2 {
            let x0 = (ax as isize + dx).clamp(0, w as isize - 1) as usize;
            let y0 = (ay as isize + dy).clamp(0, h as isize - 1) as usize;
            let x1 = (bx as isize + dx).clamp(0, w as isize - 1) as usize;
            let y1 = (by as isize + dy).clamp(0, h as isize - 1) as usize;
            let i0 = (y0 * w + x0) * 4;
            let i1 = (y1 * w + x1) * 4;
            for c in 0..3 {
                let d = rgba[i0 + c] as i64 - rgba[i1 + c] as i64;
                sum += (d * d) as u64;
            }
        }
    }
    sum
}
