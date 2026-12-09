//! Bridge re-exports for [`crate::export_options`] (Gap D4).

/// Validates a JSON-encoded `ExportOptions` payload.
pub fn validate_export_options_json(options_json: String) -> Result<(), String> {
    let val: serde_json::Value =
        serde_json::from_str(&options_json).map_err(|e| format!("invalid JSON: {e}"))?;
    crate::export_options::ExportOptions::from_params(&val).map(|_| ())
}

/// Lists supported export format identifiers.
pub fn list_export_formats() -> Vec<String> {
    vec![
        "jpeg",
        "png",
        "tiff",
        "tiff16",
        "psd",
        "webp",
        "avif",
        "heic",
        "jxl",
        "dng",
        "rendereddng",
        "original",
    ]
    .into_iter()
    .map(String::from)
    .collect()
}
