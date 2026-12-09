//! People Workflow — face detection → alignment → embedding → clustering →
//! named people masks (Phase 21).
//!
//! Detection (YuNet) and recognition (embedding) are separate stages with
//! separate models. A user can have detection without ever installing a
//! recognition model. People are a catalogue of identities, not a new mask
//! primitive: the mask pipeline stays unaware of faces.

pub mod catalog;
pub use catalog::{lock_catalog, FaceEmbedding, PeopleCatalog, Person};

use std::collections::HashMap;

#[cfg(feature = "ai")]
use crate::ort_runtime::run_f32;

/// Cosine similarity between two vectors, in [-1, 1].
pub fn cosine(a: &[f32], b: &[f32]) -> f32 {
    if a.len() != b.len() || a.is_empty() {
        return 0.0;
    }
    let mut dot: f32 = 0.0;
    let mut na: f32 = 0.0;
    let mut nb: f32 = 0.0;
    for (x, y) in a.iter().zip(b.iter()) {
        dot += x * y;
        na += x * x;
        nb += y * y;
    }
    let denom = na.sqrt() * nb.sqrt();
    if denom < 1e-8 {
        return 0.0;
    }
    dot / denom
}

/// Rank candidates by cosine similarity to the query, descending.
pub fn rank<'a>(query: &[f32], candidates: &'a [(String, Vec<f32>)]) -> Vec<(&'a str, f32)> {
    let mut scored: Vec<(&str, f32)> = candidates
        .iter()
        .map(|(id, vec)| (id.as_str(), cosine(query, vec)))
        .collect();
    scored.sort_by(|a, b| b.1.partial_cmp(&a.1).unwrap_or(std::cmp::Ordering::Equal));
    scored
}

/// Person score: mean of the top two match similarities.
pub fn person_score(ranked: &[(&str, f32)]) -> f32 {
    if ranked.is_empty() {
        return 0.0;
    }
    let n = ranked.len().min(2);
    ranked.iter().take(n).map(|(_, s)| s).sum::<f32>() / n as f32
}

/// Suggest a person id when the top match clears both threshold and margin
/// over the runner-up.
pub fn suggest(ranked: &[(String, f32)], threshold: f32, margin: f32) -> Option<String> {
    let first = ranked.first()?;
    if first.1 < threshold {
        return None;
    }
    let second = ranked.get(1).map(|(_, s)| *s).unwrap_or(0.0);
    if first.1 - second < margin {
        return None;
    }
    Some(first.0.clone())
}

/// One cluster of embeddings assigned to a stable person id.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Cluster {
    pub id: u64,
    pub members: Vec<u64>,
}

/// Agglomerative clustering over cosine distance. Cluster ids are derived
/// from the sorted member face ids so they stay stable across runs.
pub fn cluster(embeddings: &[FaceEmbedding], threshold: f32) -> Vec<Cluster> {
    let n = embeddings.len();
    if n == 0 {
        return Vec::new();
    }
    // Union-find over face indices.
    let mut parent: Vec<usize> = (0..n).collect();
    fn find(parent: &mut Vec<usize>, x: usize) -> usize {
        if parent[x] != x {
            parent[x] = find(parent, parent[x]);
        }
        parent[x]
    }
    fn union(parent: &mut Vec<usize>, a: usize, b: usize) {
        let ra = find(parent, a);
        let rb = find(parent, b);
        if ra != rb {
            parent[rb] = ra;
        }
    }
    for i in 0..n {
        for j in (i + 1)..n {
            if cosine(&embeddings[i].vector, &embeddings[j].vector) >= threshold {
                union(&mut parent, i, j);
            }
        }
    }
    let mut groups: HashMap<usize, Vec<usize>> = HashMap::new();
    for i in 0..n {
        groups.entry(find(&mut parent, i)).or_default().push(i);
    }
    let mut clusters: Vec<Cluster> = groups
        .into_values()
        .map(|members| {
            let mut face_ids: Vec<u64> = members.iter().map(|&i| embeddings[i].face_id).collect();
            face_ids.sort_unstable();
            let id = face_ids[0]; // stable: derived from minimum member face id
            Cluster {
                id,
                members: face_ids,
            }
        })
        .collect();
    clusters.sort_by_key(|c| c.id);
    clusters
}

/// Warp five facial landmarks to the 112×112 ArcFace template using a
/// similarity transform (rotation + uniform scale + translation).
pub fn align_to_template(src: &[(f32, f32); 5]) -> [(f32, f32); 5] {
    // ArcFace 112x112 template (right eye, left eye, nose, right mouth, left mouth).
    const DST: [(f32, f32); 5] = [
        (38.2946, 51.6963),
        (73.5318, 51.5014),
        (56.0252, 71.7366),
        (41.5493, 92.3655),
        (70.7299, 92.2041),
    ];
    // Estimate similarity transform: dst = s * R(src - centroid_src) + centroid_dst
    let scx = src.iter().map(|(x, _)| x).sum::<f32>() / 5.0;
    let scy = src.iter().map(|(_, y)| y).sum::<f32>() / 5.0;
    let dcx = DST.iter().map(|(x, _)| x).sum::<f32>() / 5.0;
    let dcy = DST.iter().map(|(_, y)| y).sum::<f32>() / 5.0;
    // Covariance for rotation estimation (Kabsch-like).
    let mut cov_xx: f32 = 0.0;
    let mut cov_xy: f32 = 0.0;
    let mut cov_yx: f32 = 0.0;
    let mut cov_yy: f32 = 0.0;
    let mut var_xx: f32 = 0.0;
    let mut var_yy: f32 = 0.0;
    for i in 0..5 {
        let sx = src[i].0 - scx;
        let sy = src[i].1 - scy;
        let dx = DST[i].0 - dcx;
        let dy = DST[i].1 - dcy;
        cov_xx += sx * dx;
        cov_xy += sx * dy;
        cov_yx += sy * dx;
        cov_yy += sy * dy;
        var_xx += sx * sx;
        var_yy += sy * sy;
    }
    // Similarity rotation angle from cross-covariance.
    let angle = (cov_yx - cov_xy).atan2(cov_xx + cov_yy);
    let scale = ((cov_xx + cov_yy) / (var_xx + var_yy).max(1e-8))
        .sqrt()
        .max(0.01);
    let cos = angle.cos();
    let sin = angle.sin();
    let mut out = [(0.0, 0.0); 5];
    for i in 0..5 {
        let sx = src[i].0 - scx;
        let sy = src[i].1 - scy;
        let rx = scale * (cos * sx - sin * sy) + dcx;
        let ry = scale * (sin * sx + cos * sy) + dcy;
        out[i] = (rx.clamp(0.0, 112.0), ry.clamp(0.0, 112.0));
    }
    out
}

/// Run an embedding ONNX model and return the feature vector.
#[cfg(feature = "ai")]
pub fn embed_with_model(model: &[u8], input: &[f32], shape: &[usize]) -> Result<Vec<f32>, String> {
    run_f32(model, input, shape)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn cluster_empty_returns_no_clusters() {
        assert!(cluster(&[], 0.9).is_empty());
    }

    #[test]
    fn align_keeps_points_in_template() {
        let src = [
            (50.0, 50.0),
            (70.0, 50.0),
            (60.0, 70.0),
            (55.0, 90.0),
            (65.0, 90.0),
        ];
        let out = align_to_template(&src);
        for (x, y) in out {
            assert!((0.0..=112.0).contains(&x));
            assert!((0.0..=112.0).contains(&y));
        }
    }
}

/// Bridge surface (JSON over the FRB) is provided by [`crate::api::faces`].
#[cfg(test)]
#[path = "faces/people_test.rs"]
mod people_test;
