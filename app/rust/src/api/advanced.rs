//! Bridge re-exports for [`crate::advanced`] utilities (Gap D4).

/// Returns the deterministic 64-bit hash for key develop controls.
pub fn settings_hash64(exposure: f32, contrast: f32, treatment: String) -> u64 {
    let pairs = [
        ("exposure".to_string(), exposure as f64),
        ("contrast".to_string(), contrast as f64),
        ("bw".to_string(), if treatment == "bw" { 1.0 } else { 0.0 }),
    ];
    crate::advanced::settings_hash64(&pairs)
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
    crate::advanced::migrate_process(to_pv(from_version), to_pv(to_version)) as u8
}
