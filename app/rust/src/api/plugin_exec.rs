//! Flutter Rust Bridge API for modular plugin execution (`formula`, `upscale`,
//! `inpaint`, and declarative `rustPipeline` ONNX execution).

use std::collections::HashMap;

/// Returned image buffer with potentially updated dimensions (e.g. from
/// `upscale` or `expand` canvas plugins).
pub struct PluginImageResult {
    pub rgba: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

/// Evaluates a `PluginKind.formula` math expression across an RGBA8 image in
/// parallel using Rust + Rayon.
pub fn plugin_eval_formula(
    mut rgba: Vec<u8>,
    width: u32,
    height: u32,
    expr: String,
    params_json: String,
) -> Result<Vec<u8>, String> {
    let params: HashMap<String, f32> = if params_json.trim().is_empty() {
        HashMap::new()
    } else {
        serde_json::from_str(&params_json)
            .map_err(|e| format!("Invalid plugin formula params JSON: {e}"))?
    };
    crate::formula::apply_formula_rgba(&mut rgba, width as usize, height as usize, &expr, &params)?;
    Ok(rgba)
}

/// Runs the active `"upscale"` ONNX plugin (e.g. Real-ESRGAN Compact).
pub fn plugin_upscale(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    scale: u32,
) -> Result<PluginImageResult, String> {
    let (out, out_w, out_h) =
        crate::ml::try_neural_upscale(&rgba, width as usize, height as usize, scale)?;
    Ok(PluginImageResult {
        rgba: out,
        width: out_w as u32,
        height: out_h as u32,
    })
}

/// Runs the active `"inpaint"` ONNX plugin (e.g. LaMa) over `mask`, falling
/// back to PatchMatch inpainting if no ONNX inpaint model is active.
pub fn plugin_inpaint(
    rgba: Vec<u8>,
    mask: Vec<u8>,
    width: u32,
    height: u32,
) -> Result<Vec<u8>, String> {
    let w = width as usize;
    let h = height as usize;
    crate::validate::validate_rgba(&rgba, width, height)?;
    if mask.len() < w * h {
        return Err("Inpaint mask smaller than image dimensions".into());
    }
    match crate::ml::try_neural_inpaint(&rgba, &mask, w, h) {
        Ok(out) => Ok(out),
        Err(_) => Ok(crate::inpaint::complete(&rgba, &mask, w, h)),
    }
}

/// Runs a declarative `RustPipelineSpec` JSON against any ONNX model path.
pub fn plugin_run_pipeline(
    rgba: Vec<u8>,
    width: u32,
    height: u32,
    model_path: String,
    spec_json: String,
    params_json: String,
) -> Result<PluginImageResult, String> {
    let (out, out_w, out_h) = crate::plugin_pipeline::execute_rust_pipeline(
        &rgba,
        width as usize,
        height as usize,
        &model_path,
        &spec_json,
        &params_json,
    )?;
    Ok(PluginImageResult {
        rgba: out,
        width: out_w,
        height: out_h,
    })
}

/// Registers active `PluginKind.formula` entries for automatic live preview
/// and full-res export evaluation.
pub fn plugin_set_active_formulas(formulas_json: String) -> Result<u32, String> {
    let count = crate::formula::set_active_formulas(&formulas_json)?;
    Ok(count as u32)
}
