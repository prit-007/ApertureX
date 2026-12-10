//! Denoise Model Manager bridge API (Phase 26).
//!
//! Exposes the denoiser registry and tile runner to Dart via JSON over FRB.

use crate::nr::bm3d::bm3d_denoise;
use crate::nr::manifest::{DenoiserManifest, Domain, Gain, Licence};
use crate::nr::product::{DenoiseProduct, ProductCache};
use crate::nr::registry::DenoiserRegistry;
use crate::nr::tile_runner::{tile_weight, Grid};
use serde_json;

static REGISTRY: std::sync::Mutex<Option<DenoiserRegistry>> = std::sync::Mutex::new(None);
static CACHE: std::sync::Mutex<Option<ProductCache>> = std::sync::Mutex::new(None);

fn registry() -> std::sync::MutexGuard<'static, Option<DenoiserRegistry>> {
    REGISTRY.lock().unwrap_or_else(|e| e.into_inner())
}

fn cache() -> std::sync::MutexGuard<'static, Option<ProductCache>> {
    CACHE.lock().unwrap_or_else(|e| e.into_inner())
}

/// List all registered denoiser models with their metadata.
/// Output JSON: array of {id, name, version, domain, gain, licence, speed, tile, overlap}
pub fn denoise_models_list(_payload: &str) -> Result<String, String> {
    let reg = registry();
    let reg = reg
        .as_ref()
        .ok_or_else(|| "registry not initialized".to_string())?;
    let models: Vec<serde_json::Value> = reg
        .ids()
        .iter()
        .filter_map(|id| reg.get(id))
        .map(|entry| {
            let m = &entry.manifest;
            serde_json::json!({
                "id": m.id,
                "name": m.name,
                "version": m.version,
                "domain": match m.domain { Domain::Bayer => "bayer", Domain::Rgb => "rgb", Domain::HalfFloat => "half_float" },
                "gain": match m.gain { Gain::Linear => "linear", Gain::Log => "log" },
                "licence": match m.licence { Licence::Commercial => "commercial", Licence::NonCommercial => "non_commercial", Licence::OpenSource => "open_source" },
                "speed": m.speed,
                "tile": m.tile,
                "overlap": m.overlap,
            })
        })
        .collect();
    Ok(serde_json::json!(models).to_string())
}

/// Register a denoiser model from a JSON manifest.
/// Input JSON: the full DenoiserManifest JSON + optional "model_bytes" (base64).
/// Output JSON: {ok: true} or {error: "..."}
pub fn denoise_model_register(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid register payload: {e}"))?;
    let manifest_json = serde_json::to_string(&v).map_err(|e| e.to_string())?;
    let manifest: DenoiserManifest =
        serde_json::from_str(&manifest_json).map_err(|e| format!("invalid manifest: {e}"))?;

    let mut reg = registry();
    let reg = reg
        .as_mut()
        .ok_or_else(|| "registry not initialized".to_string())?;
    reg.register(manifest, None).map_err(|e| e.to_string())?;
    Ok(serde_json::json!({"ok": true}).to_string())
}

/// Initialize the registry with the builtin classical denoiser.
pub fn denoise_registry_init(_payload: &str) -> Result<String, String> {
    let mut reg = registry();
    if reg.is_some() {
        return Ok(serde_json::json!({"ok": true, "already": true}).to_string());
    }
    let mut new_reg = DenoiserRegistry::new();
    let manifest = crate::nr::registry::builtin_classical_manifest();
    new_reg
        .register(manifest, None)
        .map_err(|e| e.to_string())?;
    *reg = Some(new_reg);

    let mut cache = cache();
    *cache = Some(ProductCache::new());

    Ok(serde_json::json!({"ok": true}).to_string())
}

/// Select the default denoiser model by id.
/// Input JSON: {id: "..."}
/// Output JSON: {ok: true} or {error: "..."}
pub fn denoise_model_select(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid select payload: {e}"))?;
    let id = v["id"].as_str().ok_or_else(|| "id required".to_string())?;
    let mut reg = registry();
    let reg = reg
        .as_mut()
        .ok_or_else(|| "registry not initialized".to_string())?;
    reg.set_default(id).map_err(|e| e.to_string())?;
    Ok(serde_json::json!({"ok": true}).to_string())
}

/// Run denoise on an image.
/// Input JSON: {rgba: [u8], w, h, model_id, amount}
/// Output JSON: {rgba: [u8], noise_estimate}
pub fn denoise_run(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid run payload: {e}"))?;
    let rgba = v["rgba"]
        .as_array()
        .ok_or_else(|| "rgba array required".to_string())?
        .iter()
        .map(|x| x.as_u64().unwrap_or(0) as u8)
        .collect::<Vec<u8>>();
    let w = v["w"].as_u64().ok_or_else(|| "w required".to_string())? as usize;
    let h = v["h"].as_u64().ok_or_else(|| "h required".to_string())? as usize;
    let model_id = v["model_id"]
        .as_str()
        .ok_or_else(|| "model_id required".to_string())?;
    let amount = v["amount"].as_f64().unwrap_or(0.5) as f32;

    if rgba.len() != w * h * 4 {
        return Err("rgba length does not match w*h*4".to_string());
    }

    let reg = registry();
    let reg = reg
        .as_ref()
        .ok_or_else(|| "registry not initialized".to_string())?;
    let entry = reg
        .get(model_id)
        .ok_or_else(|| format!("model '{model_id}' not found"))?;

    // Use BM3D CPU runner for all models (ONNX runner would be similar)
    let result = bm3d_denoise(
        &rgba,
        w,
        h,
        entry.manifest.domain,
        entry.manifest.gain,
        amount,
    )?;

    // Cache the result
    let mut content_hash = [0u8; 32];
    for (i, byte) in rgba.iter().enumerate().take(32) {
        content_hash[i] = *byte;
    }
    let settings_hash = (amount.to_bits() as u64)
        .wrapping_mul(31)
        .wrapping_add(model_id.len() as u64);
    let product = DenoiseProduct {
        content_hash,
        settings_hash,
        width: w as u32,
        height: h as u32,
        rgba: result.rgba.clone(),
    };
    let mut cache = cache();
    if let Some(ref mut c) = *cache {
        c.insert(product);
    }

    Ok(serde_json::json!({
        "rgba": result.rgba.iter().map(|&b| b as u64).collect::<Vec<_>>(),
        "noise_estimate": result.noise_estimate,
    })
    .to_string())
}

/// Get denoise product cache status.
/// Output JSON: {len, is_empty}
pub fn denoise_product_status(_payload: &str) -> Result<String, String> {
    let cache = cache();
    let cache = cache
        .as_ref()
        .ok_or_else(|| "cache not initialized".to_string())?;
    Ok(serde_json::json!({
        "len": cache.len(),
        "is_empty": cache.is_empty(),
    })
    .to_string())
}

/// Compute tile grid for an image.
/// Input JSON: {w, h, tile_w, tile_h, overlap}
/// Output JSON: {cols, rows, count, starts: [[x,y], ...]}
pub fn denoise_tile_grid(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid grid payload: {e}"))?;
    let w = v["w"].as_u64().unwrap_or(64) as u32;
    let h = v["h"].as_u64().unwrap_or(64) as u32;
    let tile_w = v["tile_w"].as_u64().unwrap_or(32) as u32;
    let tile_h = v["tile_h"].as_u64().unwrap_or(32) as u32;
    let overlap = v["overlap"].as_u64().unwrap_or(8) as u32;

    let cols = ((w as f32) / (tile_w as f32 - overlap as f32)).ceil() as u32;
    let rows = ((h as f32) / (tile_h as f32 - overlap as f32)).ceil() as u32;
    let grid = Grid {
        tile_w,
        tile_h,
        overlap,
        cols,
        rows,
    };
    let starts = crate::nr::tile_runner::starts(grid, w, h);

    Ok(serde_json::json!({
        "cols": cols,
        "rows": rows,
        "count": starts.len(),
        "starts": starts.iter().map(|(x, y)| serde_json::json!([x, y])).collect::<Vec<_>>(),
    })
    .to_string())
}

/// Get tile weight for a pixel.
/// Input JSON: {grid: {tile_w, tile_h, overlap, cols, rows}, tile_idx, px, py, w, h}
/// Output JSON: {weight}
pub fn denoise_tile_weight(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid weight payload: {e}"))?;
    let grid = Grid {
        tile_w: v["grid"]["tile_w"].as_u64().unwrap_or(32) as u32,
        tile_h: v["grid"]["tile_h"].as_u64().unwrap_or(32) as u32,
        overlap: v["grid"]["overlap"].as_u64().unwrap_or(8) as u32,
        cols: v["grid"]["cols"].as_u64().unwrap_or(2) as u32,
        rows: v["grid"]["rows"].as_u64().unwrap_or(2) as u32,
    };
    let tile_idx = v["tile_idx"].as_u64().unwrap_or(0) as usize;
    let px = v["px"].as_u64().unwrap_or(0) as u32;
    let py = v["py"].as_u64().unwrap_or(0) as u32;
    let w = v["w"].as_u64().unwrap_or(64) as u32;
    let h = v["h"].as_u64().unwrap_or(64) as u32;

    let weight = tile_weight(grid, tile_idx, px, py, w, h);
    Ok(serde_json::json!({"weight": weight}).to_string())
}
