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
            if s.xmp_prefs.auto_write {
                if let Some(id) = s.active_photo {
                    let data = crate::advanced::XmpSidecarData {
                        exposure: *s.controls.get("exposure").unwrap_or(&0.0) as f32,
                        contrast: *s.controls.get("contrast").unwrap_or(&0.0) as f32,
                        process_version: s.process_version,
                        ..Default::default()
                    };
                    let xml = crate::advanced::write_xmp_sidecar(&data);
                    let path = std::env::temp_dir().join(format!("aperturex_{id}.xmp"));
                    let _ = std::fs::write(path, xml);
                }
            }
            Ok(serde_json::json!({ "control": control, "value": value }))
        }
        "develop.beforeAfter" => {
            let active = params["active"].as_bool().unwrap_or(true);
            let mut s = lock_session();
            if active && s.before_controls.is_none() {
                s.before_controls = Some(s.controls.clone());
            } else if !active {
                s.before_controls = None;
            }
            Ok(serde_json::json!({ "active": active }))
        }
        "develop.extractGroups" => {
            let s = lock_session();
            Ok(serde_json::json!({ "controls": s.controls }))
        }
        "develop.applyPartial" => {
            let mut s = lock_session();
            if let Some(obj) = params["controls"].as_object() {
                for (k, v) in obj {
                    if let Some(num) = v.as_f64() {
                        s.controls.insert(k.clone(), num);
                    }
                }
            }
            Ok(serde_json::json!({ "applied": true }))
        }
        "develop.setState" => {
            let section = params["section"].as_str().ok_or_else(|| {
                EngineError::Command("develop.setState requires `section`".into())
            })?;
            let value = params
                .get("value")
                .cloned()
                .ok_or_else(|| EngineError::Command("develop.setState requires `value`".into()))?;
            let mut s = lock_session();
            s.state.insert(section.to_string(), value.clone());
            Ok(serde_json::json!({ "section": section, "value": value }))
        }
        "develop.getState" => {
            let section = params["section"].as_str().ok_or_else(|| {
                EngineError::Command("develop.getState requires `section`".into())
            })?;
            let s = lock_session();
            let value = s
                .state
                .get(section)
                .cloned()
                .unwrap_or(serde_json::Value::Null);
            Ok(serde_json::json!({ "section": section, "value": value }))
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
        "history.setFloor" => {
            let floor = params["floor"].as_u64().unwrap_or(0) as usize;
            let mut s = lock_session();
            s.edit_floor = floor;
            Ok(serde_json::json!({ "floor": floor }))
        }
        "memory.setBudget" => {
            let mb = params["megabytes"].as_u64().unwrap_or(512) as u32;
            let prev = crate::session::set_memory_budget(mb);
            crate::preview::enforce_budget_now();
            Ok(serde_json::json!({ "previous": prev, "megabytes": mb.max(64) }))
        }
        "develop.modifiedGroups" => {
            let s = lock_session();
            let mut groups: Vec<&'static str> = Vec::new();
            let has_any = |keys: &[&str]| {
                keys.iter()
                    .any(|k| s.controls.get(*k).copied().unwrap_or(0.0).abs() > 1e-6)
            };
            if has_any(&[
                "exposure",
                "contrast",
                "highlights",
                "shadows",
                "whites",
                "blacks",
            ]) {
                groups.push("light");
            }
            if has_any(&["temperature", "tint", "saturation", "vibrance"]) {
                groups.push("color");
            }
            if has_any(&["texture", "clarity", "dehaze", "vignette", "grain"]) {
                groups.push("effects");
            }
            if has_any(&["sharpen", "denoiseLuma", "denoiseChroma", "aiDenoise"]) {
                groups.push("detail");
            }
            if s.state.contains_key("layers") {
                groups.push("masks");
            }
            if s.state.contains_key("retouchPatches") {
                groups.push("retouch");
            }
            Ok(serde_json::json!({ "groups": groups }))
        }
        "develop.pasteFromPrevious" => {
            let mut s = lock_session();
            let prev = s
                .previous_controls
                .clone()
                .ok_or_else(|| EngineError::Command("no previous photo settings".into()))?;
            if let Some(groups) = params["groups"].as_array() {
                let wanted: Vec<String> = groups
                    .iter()
                    .filter_map(|v| v.as_str().map(|x| x.to_string()))
                    .collect();
                for (k, v) in prev {
                    if wanted
                        .iter()
                        .any(|g| k.starts_with(g.as_str()) || k == g.as_str())
                    {
                        s.controls.insert(k, v);
                    }
                }
            } else {
                for (k, v) in prev {
                    s.controls.insert(k, v);
                }
            }
            Ok(serde_json::json!({ "pasted": true }))
        }
        "develop.auto" => {
            let active = lock_session().active_photo;
            let settings = if let Some(handle) = active {
                if let Ok((src, w, h, _)) = crate::preview::get_source_shared(handle) {
                    crate::advanced::auto_tone_from_rgba(&src, w as usize, h as usize)
                } else {
                    crate::advanced::AutoToneSettings::default()
                }
            } else {
                crate::advanced::AutoToneSettings::default()
            };
            serde_json::to_value(settings).map_err(|e| EngineError::Command(e.to_string()))
        }
        "develop.autoBwMix" => {
            let active = lock_session().active_photo;
            let mix = if let Some(handle) = active {
                if let Ok((src, w, h, _)) = crate::preview::get_source_shared(handle) {
                    crate::advanced::auto_bw_mix(&src, w as usize, h as usize)
                } else {
                    [0.0; 8]
                }
            } else {
                [0.0; 8]
            };
            Ok(serde_json::json!({
                "treatment": "bw",
                "bwMix": mix
            }))
        }
        "develop.treatment" => {
            let mode = params["treatment"].as_str().unwrap_or("color");
            Ok(serde_json::json!({ "treatment": mode }))
        }
        "develop.hdr" => {
            let hdr: crate::advanced::HdrEdit =
                serde_json::from_value(params.clone()).unwrap_or_default();
            let mut s = lock_session();
            s.hdr = hdr;
            serde_json::to_value(s.hdr).map_err(|e| EngineError::Command(e.to_string()))
        }
        "develop.setCurve" => {
            let channel = params["channel"].as_str().unwrap_or("master");
            let points = params["points"].clone();
            let mut s = lock_session();
            s.controls.insert(
                format!("curve.{channel}.points"),
                points.as_array().map(|a| a.len() as f64).unwrap_or(0.0),
            );
            Ok(serde_json::json!({ "channel": channel, "points": points }))
        }
        "develop.setHsl" => {
            let band = params["band"].as_u64().unwrap_or(0);
            let mut s = lock_session();
            s.controls.insert(
                format!("hsl.{band}.hue"),
                params["hue"].as_f64().unwrap_or(0.0),
            );
            s.controls.insert(
                format!("hsl.{band}.sat"),
                params["saturation"].as_f64().unwrap_or(0.0),
            );
            s.controls.insert(
                format!("hsl.{band}.lum"),
                params["luminance"].as_f64().unwrap_or(0.0),
            );
            Ok(params.clone())
        }
        "develop.setGeometry" => {
            let mut s = lock_session();
            for k in [
                "vertical",
                "horizontal",
                "aspect",
                "scale",
                "offsetX",
                "offsetY",
                "perspectiveX",
                "perspectiveY",
                "skewX",
                "skewY",
                "straighten",
                "rotation",
            ] {
                if let Some(v) = params.get(k).and_then(|v| v.as_f64()) {
                    s.controls.insert(k.to_string(), v);
                }
            }
            Ok(params.clone())
        }
        "develop.processVersion" => {
            let to = params["version"].as_u64().unwrap_or(7) as u8;
            let mut s = lock_session();
            let from = match s.process_version {
                1 => crate::advanced::ProcessVersion::V1,
                2 => crate::advanced::ProcessVersion::V2,
                3 => crate::advanced::ProcessVersion::V3,
                4 => crate::advanced::ProcessVersion::V4,
                5 => crate::advanced::ProcessVersion::V5,
                6 => crate::advanced::ProcessVersion::V6,
                _ => crate::advanced::ProcessVersion::V7,
            };
            let to_v = match to {
                1 => crate::advanced::ProcessVersion::V1,
                2 => crate::advanced::ProcessVersion::V2,
                3 => crate::advanced::ProcessVersion::V3,
                4 => crate::advanced::ProcessVersion::V4,
                5 => crate::advanced::ProcessVersion::V5,
                6 => crate::advanced::ProcessVersion::V6,
                _ => crate::advanced::ProcessVersion::V7,
            };
            s.process_version = crate::advanced::migrate_process(from, to_v, &mut s.controls) as u8;
            Ok(serde_json::json!({ "processVersion": s.process_version }))
        }
        "xmp.prefs" => {
            let mut s = lock_session();
            if let Some(auto_write) = params.get("autoWrite").and_then(|v| v.as_bool()) {
                s.xmp_prefs.auto_write = auto_write;
            }
            Ok(serde_json::json!({ "autoWrite": s.xmp_prefs.auto_write }))
        }
        "develop.xmp.write" => {
            let path = params["path"]
                .as_str()
                .ok_or_else(|| EngineError::Command("develop.xmp.write requires `path`".into()))?;
            let data: crate::advanced::XmpSidecarData =
                serde_json::from_value(params["data"].clone()).unwrap_or_default();
            let xml = crate::advanced::write_xmp_sidecar(&data);
            std::fs::write(path, xml).map_err(|e| EngineError::Library(e.to_string()))?;
            Ok(serde_json::json!({ "path": path }))
        }
        "develop.xmp.read" => {
            let path = params["path"]
                .as_str()
                .ok_or_else(|| EngineError::Command("develop.xmp.read requires `path`".into()))?;
            let xml =
                std::fs::read_to_string(path).map_err(|e| EngineError::Library(e.to_string()))?;
            let data = crate::advanced::read_xmp_sidecar(&xml).map_err(EngineError::Command)?;
            serde_json::to_value(data).map_err(|e| EngineError::Command(e.to_string()))
        }
        "develop.before.capture" => {
            let mut s = lock_session();
            s.before_controls = Some(s.controls.clone());
            Ok(serde_json::json!({ "captured": true }))
        }
        "develop.before.apply" => {
            let mut s = lock_session();
            if let Some(before) = s.before_controls.clone() {
                s.controls = before;
            }
            Ok(serde_json::json!({ "applied": s.before_controls.is_some() }))
        }
        "develop.copySettings" => {
            let mut s = lock_session();
            s.copied_controls = Some(s.controls.clone());
            Ok(serde_json::json!({ "copied": true }))
        }
        "develop.pasteSettings" => {
            let mut s = lock_session();
            if let Some(copied) = s.copied_controls.clone() {
                if let Some(groups) = params["groups"].as_array() {
                    let groups: Vec<String> = groups
                        .iter()
                        .filter_map(|v| v.as_str().map(|s| s.to_string()))
                        .collect();
                    for (k, v) in copied {
                        if groups
                            .iter()
                            .any(|g| k.starts_with(g.as_str()) || k == g.as_str())
                        {
                            s.controls.insert(k, v);
                        }
                    }
                } else {
                    s.controls = copied;
                }
                Ok(serde_json::json!({ "pasted": true }))
            } else {
                Err(EngineError::Command("no copied settings".into()))
            }
        }
        "develop.lut.importCube" => {
            let path = params["path"].as_str().ok_or_else(|| {
                EngineError::Command("develop.lut.importCube requires `path`".into())
            })?;
            let text =
                std::fs::read_to_string(path).map_err(|e| EngineError::Library(e.to_string()))?;
            let (size, entries) =
                crate::advanced::parse_cube_lut(&text).map_err(EngineError::Command)?;
            let flat: Vec<f32> = entries.into_iter().flatten().collect();
            Ok(serde_json::json!({ "size": size, "entries": flat.len(), "rgb": flat }))
        }
        "mask.effects" => {
            let s = lock_session();
            serde_json::to_value(&s.mask_effects).map_err(|e| EngineError::Command(e.to_string()))
        }
        "mask.saveEffect" => {
            let effect: crate::mask_effects::MaskEffect = serde_json::from_value(params.clone())
                .map_err(|e| EngineError::Command(format!("mask.saveEffect: {e}")))?;
            let mut s = lock_session();
            s.mask_effects.retain(|e| e.name != effect.name);
            s.mask_effects.push(effect.clone());
            Ok(serde_json::json!({ "name": effect.name }))
        }
        "mask.deleteEffect" => {
            let name = params["name"]
                .as_str()
                .ok_or_else(|| EngineError::Command("mask.deleteEffect requires `name`".into()))?;
            let mut s = lock_session();
            s.mask_effects.retain(|e| e.name != name);
            Ok(serde_json::json!({ "deleted": name }))
        }
        "mask.favoriteEffect" => {
            let name = params["name"].as_str().ok_or_else(|| {
                EngineError::Command("mask.favoriteEffect requires `name`".into())
            })?;
            let fav = params["favorite"].as_bool().unwrap_or(true);
            let mut s = lock_session();
            if let Some(e) = s.mask_effects.iter_mut().find(|e| e.name == name) {
                e.favorite = fav;
            }
            Ok(serde_json::json!({ "name": name, "favorite": fav }))
        }
        "mask.renameEffect" => {
            let from = params["from"].as_str().unwrap_or("");
            let to = params["to"].as_str().unwrap_or("");
            let mut s = lock_session();
            if let Some(e) = s.mask_effects.iter_mut().find(|e| e.name == from) {
                e.name = to.to_string();
            }
            Ok(serde_json::json!({ "name": to }))
        }
        "mask.setEffectGroup" => {
            let name = params["name"].as_str().unwrap_or("");
            let group = params["group"].as_str().unwrap_or("");
            let mut s = lock_session();
            if let Some(e) = s.mask_effects.iter_mut().find(|e| e.name == name) {
                e.group = group.to_string();
            }
            Ok(serde_json::json!({ "name": name, "group": group }))
        }
        "mask.applyEffect" => {
            let name = params["name"].as_str().unwrap_or("");
            let tool = params["tool"].as_str().unwrap_or("brush");
            let mut s = lock_session();
            let found = s.mask_effects.iter().find(|e| e.name == name).cloned();
            if let Some(effect) = found {
                s.tool_effects.insert(tool.to_string(), effect.name.clone());
                serde_json::to_value(effect).map_err(|e| EngineError::Command(e.to_string()))
            } else {
                Err(EngineError::Command(format!(
                    "unknown mask effect `{name}`"
                )))
            }
        }
        "mask.updateEffect" => {
            let effect: crate::mask_effects::MaskEffect = serde_json::from_value(params.clone())
                .map_err(|e| EngineError::Command(format!("mask.updateEffect: {e}")))?;
            let mut s = lock_session();
            if let Some(slot) = s.mask_effects.iter_mut().find(|e| e.name == effect.name) {
                *slot = effect.clone();
            } else {
                s.mask_effects.push(effect.clone());
            }
            Ok(serde_json::json!({ "name": effect.name }))
        }
        "mask.duplicateEffect" => {
            let name = params["name"].as_str().unwrap_or("");
            let mut s = lock_session();
            if let Some(orig) = s.mask_effects.iter().find(|e| e.name == name).cloned() {
                let mut copy = orig;
                copy.name = format!("{} Copy", copy.name);
                let new_name = copy.name.clone();
                s.mask_effects.push(copy);
                Ok(serde_json::json!({ "name": new_name }))
            } else {
                Err(EngineError::Command(format!(
                    "unknown mask effect `{name}`"
                )))
            }
        }
        "mask.toolEffect" => {
            let tool = params["tool"].as_str().unwrap_or("brush");
            let s = lock_session();
            let name = s.tool_effects.get(tool).cloned();
            Ok(serde_json::json!({ "tool": tool, "effect": name }))
        }
        "mask.effect.export" => {
            let name = params["name"].as_str().unwrap_or("");
            let s = lock_session();
            let effect = s
                .mask_effects
                .iter()
                .find(|e| e.name == name)
                .cloned()
                .ok_or_else(|| EngineError::Command(format!("unknown mask effect `{name}`")))?;
            let json = effect.to_lceffect_json().map_err(EngineError::Command)?;
            Ok(serde_json::json!({ "name": name, "json": json }))
        }
        "mask.effect.import" => {
            let json = params["json"]
                .as_str()
                .ok_or_else(|| EngineError::Command("mask.effect.import requires `json`".into()))?;
            let effect = crate::mask_effects::MaskEffect::from_lceffect_json(json)
                .map_err(EngineError::Command)?;
            let mut s = lock_session();
            s.mask_effects.retain(|e| e.name != effect.name);
            let name = effect.name.clone();
            s.mask_effects.push(effect);
            Ok(serde_json::json!({ "name": name }))
        }
        "develop.redeye.apply" => {
            let spots: Vec<crate::advanced::RedEyeSpot> = serde_json::from_value(
                params
                    .get("spots")
                    .cloned()
                    .unwrap_or_else(|| serde_json::json!([])),
            )
            .unwrap_or_default();
            let (active, count) = {
                let mut s = lock_session();
                s.redeye = spots.clone();
                (s.active_photo, s.redeye.len())
            };
            if let Some(id) = active {
                let _ = crate::preview::apply_redeye_to_resident(id, &spots);
            }
            Ok(serde_json::json!({ "applied": count }))
        }
        "develop.redeye.set" => {
            let spots: Vec<crate::advanced::RedEyeSpot> = params
                .get("spots")
                .and_then(|v| serde_json::from_value(v.clone()).ok())
                .unwrap_or_default();
            let mut s = lock_session();
            s.redeye = spots;
            Ok(serde_json::json!({ "count": s.redeye.len() }))
        }
        "develop.bwMix" => {
            let mut mix = [0.0f32; 8];
            if let Some(arr) = params.get("bwMix").and_then(|v| v.as_array()) {
                for (i, slot) in mix.iter_mut().enumerate() {
                    *slot = arr
                        .get(i)
                        .and_then(|v| v.as_f64())
                        .unwrap_or(0.0)
                        .clamp(-1.0, 1.0) as f32;
                }
            }
            let mut s = lock_session();
            s.bw_mix = mix;
            Ok(serde_json::json!({ "bwMix": mix }))
        }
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

    /// The B&W mixer and red-eye commands must land in the session so the
    /// export pipeline can read them back.
    #[test]
    fn engine_execute_stores_the_bw_mix_and_redeye_spots() {
        let res = engine_execute(
            "develop.bwMix".into(),
            serde_json::json!({ "bwMix": [0.1, -0.2, 0.3, 0.0, 0.0, 0.0, 0.0, 0.0] }).to_string(),
        )
        .expect("develop.bwMix");
        let parsed: serde_json::Value = serde_json::from_str(&res).expect("valid json");
        assert!(
            (parsed["bwMix"][1].as_f64().unwrap() - (-0.2)).abs() < 1e-6,
            "the B&W mix must round-trip, got {}",
            parsed["bwMix"][1]
        );

        let res = engine_execute(
            "develop.redeye.set".into(),
            serde_json::json!({ "spots": [{ "x": 0.25, "y": 0.75, "radius": 0.03, "darken": 0.9 }] })
                .to_string(),
        )
        .expect("develop.redeye.set");
        let parsed: serde_json::Value = serde_json::from_str(&res).expect("valid json");
        assert_eq!(parsed["count"], 1);

        let session = lock_session();
        assert!((session.bw_mix[1] - (-0.2)).abs() < 1e-6);
        assert_eq!(session.redeye.len(), 1);
        assert_eq!(session.redeye[0].x, 0.25);
    }

    /// Structured edit state (layers, mask groups, …) must round-trip through
    /// the engine session.
    #[test]
    fn engine_execute_stores_structured_edit_state() {
        let payload = serde_json::json!({
            "layers": [{ "kind": 5, "mask": [0.5, 0.5] }],
            "maskGroups": []
        });
        engine_execute(
            "develop.setState".into(),
            serde_json::json!({ "section": "layers", "value": payload["layers"] }).to_string(),
        )
        .expect("develop.setState");

        let res = engine_execute(
            "develop.getState".into(),
            serde_json::json!({ "section": "layers" }).to_string(),
        )
        .expect("develop.getState");
        let parsed: serde_json::Value = serde_json::from_str(&res).expect("valid json");
        assert_eq!(parsed["value"][0]["kind"], 5);
        assert_eq!(lock_session().state["layers"][0]["kind"], 5);
    }

    /// The sidecar preference must be remembered by the engine session.
    #[test]
    fn engine_execute_xmp_prefs_remembers_the_auto_write_flag() {
        let res = engine_execute(
            "xmp.prefs".into(),
            serde_json::json!({ "autoWrite": false }).to_string(),
        )
        .expect("xmp.prefs");
        let parsed: serde_json::Value = serde_json::from_str(&res).expect("valid json");
        assert_eq!(parsed["autoWrite"], false);
        assert!(!lock_session().xmp_prefs.auto_write);

        engine_execute(
            "xmp.prefs".into(),
            serde_json::json!({ "autoWrite": true }).to_string(),
        )
        .expect("xmp.prefs");
        assert!(lock_session().xmp_prefs.auto_write);
    }

    #[test]
    fn engine_execute_mask_effects_round_trip() {
        engine_execute(
            "mask.saveEffect".into(),
            r#"{"name":"Warm","adjust":{}}"#.into(),
        )
        .expect("save");
        let list = engine_execute("mask.effects".into(), "{}".into()).expect("list");
        assert!(list.contains("Warm"));
        engine_execute("mask.deleteEffect".into(), r#"{"name":"Warm"}"#.into()).expect("delete");
    }

    #[test]
    fn engine_execute_paste_settings_applies_requested_groups_only() {
        {
            let mut s = lock_session();
            s.controls.insert("light.exposure".into(), 1.5);
            s.controls.insert("color.saturation".into(), 20.0);
        }
        engine_execute("develop.copySettings".into(), "{}".into()).expect("copy");
        {
            let mut s = lock_session();
            s.controls.insert("light.exposure".into(), 0.0);
            s.controls.insert("color.saturation".into(), 0.0);
        }
        engine_execute(
            "develop.pasteSettings".into(),
            r#"{"groups":["light"]}"#.into(),
        )
        .expect("paste");
        let s = lock_session();
        assert_eq!(s.controls.get("light.exposure").copied(), Some(1.5));
        assert_eq!(s.controls.get("color.saturation").copied(), Some(0.0));
    }
}
