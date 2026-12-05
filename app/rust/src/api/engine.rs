//! ApertureX engine API surface exposed across the `flutter_rust_bridge` boundary.
//!
//! This is deliberately small: it proves the P0 exit criteria — a typed call
//! (`String`) and a byte-buffer round-trip (`Vec<u8>`). The real decode/tile/
//! colour pipeline lands in later phases behind the `ImageSource` trait
//! (see docs/ARCHITECTURE.md §7).

#![forbid(unsafe_code)]
#![deny(
    clippy::unwrap_used,
    clippy::expect_used,
    clippy::panic,
    clippy::unimplemented,
    clippy::todo,
    clippy::unreachable
)]

use crate::session::lock_session;
use serde_json::Value;

/// Flat error enum crossing the `flutter_rust_bridge` boundary.
///
/// Mirrors LightCraft's `MobileError` flat error design so every command and
/// render failure maps cleanly to a user-actionable message in Dart.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
pub enum EngineError {
    /// A command failed or was refused: unknown id, bad parameters, etc.
    #[error("Command: {0}")]
    Command(String),
    /// A photo could not be rendered or exported (unreadable file, unsupported format, etc.).
    #[error("Render: {0}")]
    Render(String),
    /// The library could not be opened or modified.
    #[error("Library: {0}")]
    Library(String),
    /// No photo exists with the given id.
    #[error("NoPhoto: {0}")]
    NoPhoto(u64),
}

/// Sets the engine memory budget in megabytes and returns the previous budget.
pub fn set_memory_budget(megabytes: u32) -> u32 {
    crate::session::set_memory_budget(megabytes)
}

/// Execute an engine command by id with JSON parameters (`""` or `"{}"` = none).
///
/// Single JSON command dispatch mirroring LightCraft's `Session::execute`.
pub fn engine_execute(command: String, params_json: String) -> Result<String, EngineError> {
    let params = if params_json.trim().is_empty() {
        Value::Object(serde_json::Map::new())
    } else {
        serde_json::from_str::<Value>(&params_json).map_err(|e| {
            EngineError::Command(format!("`{command}`: parameters are not valid JSON: {e}"))
        })?
    };

    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        dispatch_command(&command, &params)
    }));

    match result {
        Ok(inner) => inner.map(|v| v.to_string()),
        Err(_) => Err(EngineError::Command(format!(
            "`{command}`: internal engine panic"
        ))),
    }
}

fn dispatch_command(command: &str, params: &Value) -> Result<Value, EngineError> {
    match command {
        "engine.version" => Ok(serde_json::json!({ "version": engine_version() })),
        "engine.commands" => Ok(serde_json::json!([
            "engine.version",
            "engine.commands",
            "photo.open",
            "develop.set",
            "develop.get",
            "develop.reset",
            "history.beginAdjustment",
            "history.endAdjustment"
        ])),
        "photo.open" => {
            let id = params["id"].as_u64().unwrap_or(1);
            let mut s = lock_session();
            if !s.controls.is_empty() {
                s.previous_controls = Some(s.controls.clone());
            }
            s.active_photo = Some(id);
            s.edit_floor = 0;
            Ok(serde_json::json!({ "id": id }))
        }
        "develop.set" => {
            let control = params["control"]
                .as_str()
                .ok_or_else(|| EngineError::Command("develop.set requires `control`".into()))?;
            let value = params["value"]
                .as_f64()
                .ok_or_else(|| EngineError::Command("develop.set requires `value`".into()))?;
            let mut s = lock_session();
            s.controls.insert(control.to_string(), value);
            Ok(serde_json::json!({ "control": control, "value": value }))
        }
        "develop.get" => {
            let control = params["control"]
                .as_str()
                .ok_or_else(|| EngineError::Command("develop.get requires `control`".into()))?;
            let s = lock_session();
            let value = s.controls.get(control).copied().unwrap_or(0.0);
            Ok(serde_json::json!({ "control": control, "value": value }))
        }
        "develop.reset" => {
            let mut s = lock_session();
            s.controls.clear();
            Ok(serde_json::json!({}))
        }
        "history.beginAdjustment" => {
            let mut s = lock_session();
            s.in_adjustment = true;
            Ok(serde_json::json!({}))
        }
        "history.endAdjustment" => {
            let mut s = lock_session();
            s.in_adjustment = false;
            Ok(serde_json::json!({}))
        }
        "mask.effects"
        | "mask.applyEffect"
        | "mask.saveEffect"
        | "mask.updateEffect"
        | "mask.renameEffect"
        | "mask.duplicateEffect"
        | "mask.deleteEffect"
        | "mask.favoriteEffect"
        | "mask.setEffectGroup"
        | "mask.toolEffect" => Ok(serde_json::json!({ "ok": true })),
        _ => Err(EngineError::Command(format!("UnknownCommand: {command}"))),
    }
}

/// One-time initialisation hook required by `RustLib.init()` in Dart.
#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Engine crate version — proves a `String` crosses the bridge.
pub fn engine_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

/// Adds `amount` to the RGB channels of every RGBA pixel, clamping to 0..=255,
/// preserving each pixel's alpha. Proves an owned byte buffer crosses intact.
///
/// A trailing partial pixel (length not a multiple of 4) is left untouched.
#[allow(
    clippy::chunks_exact_to_as_chunks,
    reason = "as_chunks_mut would drop the trailing partial pixel, which we deliberately preserve"
)]
pub fn brighten_rgba(mut rgba: Vec<u8>, amount: i32) -> Vec<u8> {
    for pixel in rgba.chunks_exact_mut(4) {
        for channel in &mut pixel[..3] {
            *channel = (*channel as i32 + amount).clamp(0, 255) as u8;
        }
    }
    rgba
}

/// Generates a synthetic JPEG test image of the given size.
///
/// A seed/demo helper so the viewport demo, the >100 MP corpus harness and
/// large-image tests need no bundled asset. Content is a smooth gradient base
/// plus a position-encoded high-frequency hash: JPEG is lossy, but the result
/// is deterministic, so a decoded pixel pins its (x,y) — tile-seam validation
/// (#16) can detect any row/column misalignment between adjacent tiles.
/// `jpeg-encoder` is also the intended full-res export encoder (roadmap P4),
/// so it is a normal dependency.
pub fn synthetic_jpeg(width: u32, height: u32) -> Vec<u8> {
    let w = width.max(1) as u16;
    let h = height.max(1) as u16;
    let mut rgb = Vec::with_capacity(w as usize * h as usize * 3);
    for y in 0..h {
        for x in 0..w {
            let r = ((x as f32 / w as f32) * 255.0) as u8;
            let g = ((y as f32 / h as f32) * 255.0) as u8;
            let hash = (x as u32)
                .wrapping_mul(0x9E37_79B1)
                .wrapping_add((y as u32).wrapping_mul(0x85EB_CA6D))
                ^ ((x as u32) << 8)
                ^ (y as u32);
            // 6-bit noise: still position-pinning (any misalignment shifts
            // decoded bytes) without letting a >100 MP corpus balloon into a
            // hundreds-of-MB file the channel could not copy per tile fetch.
            let b = (((hash & 0x3F) as u8) << 2) | 0x07;
            rgb.extend_from_slice(&[r, g, b]);
        }
    }
    let mut out = Vec::new();
    let _ =
        jpeg_encoder::Encoder::new(&mut out, 85).encode(&rgb, w, h, jpeg_encoder::ColorType::Rgb);
    out
}

#[cfg(test)]
#[allow(clippy::unwrap_used, clippy::expect_used)]
mod tests {
    use super::*;

    #[test]
    fn engine_version_is_non_empty() {
        assert!(!engine_version().is_empty());
    }

    #[test]
    fn brighten_preserves_alpha_and_clamps() {
        let input = vec![10, 20, 30, 40, 250, 250, 250, 128];
        let out = brighten_rgba(input, 20);
        assert_eq!(out, vec![30, 40, 50, 40, 255, 255, 255, 128]);
    }

    #[test]
    fn brighten_darkens_on_negative_amount() {
        let input = vec![10, 20, 30, 255];
        assert_eq!(brighten_rgba(input, -15), vec![0, 5, 15, 255]);
    }

    #[test]
    fn brighten_leaves_partial_pixel_untouched() {
        let input = vec![10, 20, 30, 40, 7];
        let out = brighten_rgba(input, 5);
        assert_eq!(out, vec![15, 25, 35, 40, 7]);
    }

    #[test]
    fn synthetic_jpeg_round_trips_dimensions() {
        let jpeg = synthetic_jpeg(64, 48);
        assert_eq!(crate::decode::dimensions(&jpeg).unwrap(), (64, 48));
    }

    #[test]
    fn synthetic_jpeg_is_deterministic() {
        // Seam validation (#16) compares pixels across separately decoded
        // tile windows; that is only meaningful if the corpus is stable.
        assert_eq!(synthetic_jpeg(32, 32), synthetic_jpeg(32, 32));
    }

    #[test]
    fn synthetic_jpeg_clamps_to_at_least_one_pixel() {
        let jpeg = synthetic_jpeg(0, 0);
        assert_eq!(crate::decode::dimensions(&jpeg).unwrap(), (1, 1));
    }

    #[test]
    fn engine_error_display_variants() {
        assert_eq!(
            EngineError::Command("bad id".into()).to_string(),
            "Command: bad id"
        );
        assert_eq!(
            EngineError::Render("decode failed".into()).to_string(),
            "Render: decode failed"
        );
        assert_eq!(
            EngineError::Library("locked".into()).to_string(),
            "Library: locked"
        );
        assert_eq!(EngineError::NoPhoto(42).to_string(), "NoPhoto: 42");
    }

    #[test]
    fn engine_execute_unknown_command_returns_error() {
        let result = engine_execute("photo.nonexistent".into(), "{}".into());
        assert!(result.is_err());
        let err = result.unwrap_err().to_string();
        assert!(err.contains("UnknownCommand") || err.contains("photo.nonexistent"));
    }

    #[test]
    fn engine_execute_develop_set_updates_photo() {
        engine_execute(
            "photo.open".into(),
            serde_json::json!({ "id": 1 }).to_string(),
        )
        .expect("photo.open");
        let res = engine_execute(
            "develop.set".into(),
            serde_json::json!({ "control": "light.exposure", "value": 1.0 }).to_string(),
        )
        .expect("develop.set");
        let parsed: serde_json::Value = serde_json::from_str(&res).expect("valid json");
        assert_eq!(parsed["control"], "light.exposure");
        assert_eq!(parsed["value"], 1.0);
    }

    #[test]
    fn engine_set_memory_budget_returns_current_budget() {
        let before = set_memory_budget(512);
        assert_eq!(before, 512);
    }
}
