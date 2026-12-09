//! People Workflow bridge surface (Phase 21).
//! JSON over the FRB, called from Dart.

use crate::faces::{cluster, lock_catalog, FaceEmbedding};
use serde_json;

/// Detect faces in an RGBA image using YuNet. Input JSON: `{"rgba":[...],"width":W,"height":H}`.
/// Output JSON: array of `{x,y,w,h,score,cx,cy,rx,ry}` normalized face detections.
pub fn people_detect_faces_json(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid detect_faces payload: {e}"))?;
    let rgba = v["rgba"]
        .as_array()
        .ok_or_else(|| "rgba array required".to_string())?
        .iter()
        .map(|x| x.as_u64().unwrap_or(0) as u8)
        .collect::<Vec<u8>>();
    let width = v["width"]
        .as_u64()
        .ok_or_else(|| "width required".to_string())? as u32;
    let height = v["height"]
        .as_u64()
        .ok_or_else(|| "height required".to_string())? as u32;
    let faces = crate::api::mask::detect_faces(rgba, width, height);
    let out: Vec<serde_json::Value> = faces
        .iter()
        .map(|f| {
            serde_json::json!({
                "x": f.x, "y": f.y, "w": f.w, "h": f.h,
                "score": f.score,
                "cx": f.cx, "cy": f.cy, "rx": f.rx, "ry": f.ry,
            })
        })
        .collect();
    Ok(serde_json::to_string(&out).unwrap())
}

/// Cluster face embeddings into people. Input JSON: array of `{face_id,photo_id,vector:[...],bbox:[...]}` plus threshold.
/// Output JSON: array of `{id, members:[face_id,...]}`.
pub fn people_cluster_json(embeddings_json: &str, threshold: f32) -> Result<String, String> {
    let input: Vec<FaceEmbedding> =
        serde_json::from_str(embeddings_json).map_err(|e| format!("invalid embeddings: {e}"))?;
    let clusters = cluster(&input, threshold);
    let out: Vec<serde_json::Value> = clusters
        .iter()
        .map(|c| {
            serde_json::json!({
                "id": c.id,
                "members": c.members,
            })
        })
        .collect();
    Ok(serde_json::to_string(&out).unwrap())
}

/// Create a named person. Output JSON: `{"id":u64}`.
pub fn people_create_person_json(name: &str) -> Result<String, String> {
    let mut cat = lock_catalog();
    let id = cat.create_person(name.to_string(), None);
    Ok(serde_json::json!({ "id": id }).to_string())
}

/// List all people. Output JSON: array of `{id,name,member_count}`.
pub fn people_list_json() -> Result<String, String> {
    let cat = lock_catalog();
    let out: Vec<serde_json::Value> = cat
        .all_people()
        .into_iter()
        .map(|p| {
            serde_json::json!({
                "id": p.id,
                "name": p.name,
                "member_count": p.member_faces.len(),
            })
        })
        .collect();
    Ok(serde_json::to_string(&out).unwrap())
}
