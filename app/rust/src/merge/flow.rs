//! Optical flow refinement module — placeholder stubs for Phase 25 (Red).

/// Estimate optical flow between two images — stub.
pub fn estimate(_a: &[u8], _b: &[u8], _w: u32, _h: u32) -> Result<Vec<f32>, String> {
    Ok(vec![])
}

/// Warp an image by a flow field — stub.
pub fn warp(_rgba: &[u8], _flow: &[f32], _w: u32, _h: u32) -> Result<Vec<u8>, String> {
    Ok(vec![])
}
