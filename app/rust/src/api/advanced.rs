//! Bridge re-exports for [`crate::advanced`] utilities (Gap D4).

/// Returns the deterministic 64-bit hash for key develop controls.
pub fn settings_hash64(exposure: f32, contrast: f32, treatment: String) -> u64 {
    let json =
        format!(r#"{{"exposure":{exposure},"contrast":{contrast},"treatment":"{treatment}"}}"#);
    crate::advanced::settings_hash64(json)
}

/// Computes an 8-band auto black-and-white mix for an RGBA8 frame.
pub fn auto_bw_mix(rgba: Vec<u8>, width: u32, height: u32) -> Vec<f32> {
    crate::advanced::auto_bw_mix(&rgba, width as usize, height as usize).to_vec()
}

fn to_pv(v: u8) -> crate::advanced::ProcessVersion {
    match v {
        1 => crate::advanced::ProcessVersion::V1,
        2 => crate::advanced::ProcessVersion::V2,
        3 => crate::advanced::ProcessVersion::V3,
        4 => crate::advanced::ProcessVersion::V4,
        5 => crate::advanced::ProcessVersion::V5,
        6 => crate::advanced::ProcessVersion::V6,
        _ => crate::advanced::ProcessVersion::V7,
    }
}

/// Migrates a process version number (e.g. `2` → `7`).
pub fn migrate_process_version(from_version: u8, to_version: u8) -> u8 {
    crate::advanced::migrate_process(
        to_pv(from_version),
        to_pv(to_version),
        &mut std::collections::HashMap::new(),
    ) as u8
}

/// Bridge result for a parsed `.cube` 3D LUT file.
#[derive(Clone, Debug, PartialEq)]
pub struct ParsedCubeLut {
    pub size: u32,
    pub rgb_triples: Vec<f32>,
}

/// Bridge result for a parsed `.dcp` camera profile.
#[derive(Clone, Debug, PartialEq)]
pub struct ParsedDcpProfile {
    pub name: String,
    pub color_matrix: Vec<f32>,
}

/// Parses a `.cube` 3D LUT text file into a flattened RGB float list.
pub fn parse_cube_lut(text: String) -> Result<ParsedCubeLut, String> {
    let (size, entries) = crate::advanced::parse_cube_lut(&text)?;
    let mut rgb_triples = Vec::with_capacity(entries.len() * 3);
    for [r, g, b] in entries {
        rgb_triples.push(r);
        rgb_triples.push(g);
        rgb_triples.push(b);
    }
    Ok(ParsedCubeLut { size, rgb_triples })
}

/// Parses a binary `.dcp` camera profile header or JSON descriptor.
pub fn parse_dcp_profile(bytes: Vec<u8>) -> Result<ParsedDcpProfile, String> {
    let p = crate::advanced::parse_dcp_profile(&bytes)?;
    Ok(ParsedDcpProfile {
        name: p.name,
        color_matrix: p.color_matrix.to_vec(),
    })
}

/// Probes an ISO-BMFF HEIF/HEIC container (Phase 30) and returns JSON `{width, height, orientation}`.
pub fn heif_probe(bytes: Vec<u8>) -> Result<String, String> {
    let info = crate::decode::heif::probe_heif(&bytes)?;
    Ok(serde_json::json!({
        "width": info.width,
        "height": info.height,
        "orientation": info.orientation,
    })
    .to_string())
}

/// Blends two RGBA8 frames using double-exposure compositing (Phase 30).
pub fn blend_double_exposure(
    base: Vec<u8>,
    overlay: Vec<u8>,
    width: u32,
    height: u32,
    opacity: f32,
    mode: u32,
) -> Result<Vec<u8>, String> {
    crate::double_exposure::blend_frames(
        &base,
        &overlay,
        width,
        height,
        opacity,
        crate::double_exposure::BlendMode::from_index(mode),
    )
}

/// Attaches a double-exposure overlay to resident preview/export handle `handle`.
#[allow(clippy::too_many_arguments)]
pub fn set_double_exposure(
    handle: u64,
    overlay_rgba: Vec<u8>,
    overlay_w: u32,
    overlay_h: u32,
    blend_mode: u32,
    opacity: f32,
    scale: f32,
    offset_x: f32,
    offset_y: f32,
) -> Result<(), String> {
    crate::preview::set_double_exposure(
        handle,
        overlay_rgba,
        overlay_w,
        overlay_h,
        blend_mode,
        opacity,
        scale,
        offset_x,
        offset_y,
    )
}

/// Clears any double-exposure overlay attached to `handle`.
pub fn clear_double_exposure(handle: u64) {
    crate::preview::clear_double_exposure(handle);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_cube_and_dcp_roundtrip_and_reject_invalid() {
        let mut cube = String::from("LUT_3D_SIZE 2\n");
        for b in 0..2 {
            for g in 0..2 {
                for r in 0..2 {
                    cube.push_str(&format!("{r}.0 {g}.0 {b}.0\n"));
                }
            }
        }
        let parsed = parse_cube_lut(cube).expect("valid cube");
        assert_eq!(parsed.size, 2);
        assert_eq!(parsed.rgb_triples.len(), 24);
        assert!(parse_cube_lut("not a cube".into()).is_err());

        let dcp = parse_dcp_profile(b"II*\x00\x08\x00\x00\x00".to_vec()).expect("valid dcp");
        assert!(!dcp.name.is_empty());
        assert_eq!(dcp.color_matrix.len(), 9);
        assert!(parse_dcp_profile(b"BAD".to_vec()).is_err());
    }
}
