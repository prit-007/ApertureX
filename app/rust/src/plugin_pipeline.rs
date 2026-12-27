//! Generic declarative ONNX pipeline executor (`RustPipelineSpec`) so any
//! unforeseen feature (e.g. AI Image Expansion / Outpainting, Relighting,
//! Super-Resolution) can be added purely via plugin JSON without Rust edits.

use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum PipelinePreOp {
    #[default]
    None,
    PadCanvas,
    Resize,
    Tile,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum TensorLayout {
    #[default]
    Nchw,
    Nhwc,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum TensorNorm {
    #[default]
    ZeroOne,
    MinusOneOne,
    Imagenet,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum InputSource {
    ImageRgb,
    ImageRgba,
    OutpaintMask,
    ControlScalar,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TensorInputBinding {
    pub name: Option<String>,
    pub source: InputSource,
    pub control_id: Option<String>,
    #[serde(default)]
    pub layout: TensorLayout,
    #[serde(default)]
    pub norm: TensorNorm,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum OutputKind {
    #[default]
    RgbaImage,
    AlphaMask,
    DepthPlane,
    DeltaRgb,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum CompositeMode {
    #[default]
    Replace,
    Blend,
    ExpandCanvas,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RustPipelineSpec {
    #[serde(default)]
    pub pre_op: PipelinePreOp,
    pub pad_control_id: Option<String>,
    pub pad_px: Option<u32>,
    pub target_width: Option<u32>,
    pub target_height: Option<u32>,
    pub inputs: Vec<TensorInputBinding>,
    #[serde(default)]
    pub output_kind: OutputKind,
    #[serde(default)]
    pub composite: CompositeMode,
    pub blend_control_id: Option<String>,
}

/// Prepared canvas + outpaint mask produced by `pre_op` before tensor packing.
#[derive(Debug, Clone)]
pub struct PreparedCanvas {
    pub rgba: Vec<u8>,
    pub width: usize,
    pub height: usize,
    /// 1.0 in newly padded/expanded regions, 0.0 in original pixels.
    pub outpaint_mask: Vec<f32>,
}

pub fn prepare_canvas(
    rgba: &[u8],
    width: usize,
    height: usize,
    spec: &RustPipelineSpec,
    params: &HashMap<String, f32>,
) -> Result<PreparedCanvas, String> {
    if width == 0 || height == 0 || rgba.len() < width * height * 4 {
        return Err("Invalid RGBA buffer for pipeline".into());
    }
    match spec.pre_op {
        PipelinePreOp::PadCanvas => {
            let pad = spec
                .pad_control_id
                .as_deref()
                .and_then(|id| params.get(id).copied())
                .map(|v| v.round().max(0.0) as usize)
                .unwrap_or_else(|| spec.pad_px.unwrap_or(64) as usize);
            let nw = width + pad * 2;
            let nh = height + pad * 2;
            let mut out = vec![0u8; nw * nh * 4];
            let mut mask = vec![1.0f32; nw * nh];
            for y in 0..height {
                for x in 0..width {
                    let src_i = (y * width + x) * 4;
                    let dst_y = y + pad;
                    let dst_x = x + pad;
                    let dst_i = (dst_y * nw + dst_x) * 4;
                    out[dst_i..dst_i + 4].copy_from_slice(&rgba[src_i..src_i + 4]);
                    mask[dst_y * nw + dst_x] = 0.0;
                }
            }
            Ok(PreparedCanvas {
                rgba: out,
                width: nw,
                height: nh,
                outpaint_mask: mask,
            })
        }
        PipelinePreOp::Resize => {
            let tw = spec.target_width.unwrap_or(width as u32).max(1) as usize;
            let th = spec.target_height.unwrap_or(height as u32).max(1) as usize;
            let resized = crate::ml::resize_rgba_bilinear(rgba, width, height, tw, th);
            Ok(PreparedCanvas {
                rgba: resized,
                width: tw,
                height: th,
                outpaint_mask: vec![0.0; tw * th],
            })
        }
        PipelinePreOp::None | PipelinePreOp::Tile => Ok(PreparedCanvas {
            rgba: rgba[..width * height * 4].to_vec(),
            width,
            height,
            outpaint_mask: vec![0.0; width * height],
        }),
    }
}

pub fn pack_tensor(
    canvas: &PreparedCanvas,
    binding: &TensorInputBinding,
    params: &HashMap<String, f32>,
) -> Result<(Vec<usize>, Vec<f32>), String> {
    let w = canvas.width;
    let h = canvas.height;
    let plane = w * h;
    match binding.source {
        InputSource::OutpaintMask => {
            let shape = match binding.layout {
                TensorLayout::Nchw => vec![1, 1, h, w],
                TensorLayout::Nhwc => vec![1, h, w, 1],
            };
            Ok((shape, canvas.outpaint_mask.clone()))
        }
        InputSource::ControlScalar => {
            let val = binding
                .control_id
                .as_deref()
                .and_then(|id| params.get(id).copied())
                .unwrap_or(0.0);
            Ok((vec![1, 1], vec![val]))
        }
        InputSource::ImageRgb | InputSource::ImageRgba => {
            let ch = if binding.source == InputSource::ImageRgba {
                4
            } else {
                3
            };
            let norm_chan = |c: u8, ci: usize| -> f32 {
                let v = c as f32 / 255.0;
                match binding.norm {
                    TensorNorm::ZeroOne => v,
                    TensorNorm::MinusOneOne => v * 2.0 - 1.0,
                    TensorNorm::Imagenet => {
                        const MEAN: [f32; 3] = [0.485, 0.456, 0.406];
                        const STD: [f32; 3] = [0.229, 0.224, 0.225];
                        if ci < 3 {
                            (v - MEAN[ci]) / STD[ci]
                        } else {
                            v
                        }
                    }
                }
            };
            let mut data = vec![0.0f32; plane * ch];
            match binding.layout {
                TensorLayout::Nchw => {
                    for i in 0..plane {
                        for c in 0..ch {
                            data[c * plane + i] = norm_chan(canvas.rgba[i * 4 + c], c);
                        }
                    }
                    Ok((vec![1, ch, h, w], data))
                }
                TensorLayout::Nhwc => {
                    for i in 0..plane {
                        for c in 0..ch {
                            data[i * ch + c] = norm_chan(canvas.rgba[i * 4 + c], c);
                        }
                    }
                    Ok((vec![1, h, w, ch], data))
                }
            }
        }
    }
}

pub fn execute_rust_pipeline(
    rgba: &[u8],
    width: usize,
    height: usize,
    model_path: &str,
    spec_json: &str,
    params_json: &str,
) -> Result<(Vec<u8>, u32, u32), String> {
    let spec: RustPipelineSpec =
        serde_json::from_str(spec_json).map_err(|e| format!("Invalid rustPipeline JSON: {e}"))?;
    if spec.inputs.is_empty() {
        return Err("rustPipeline must declare at least one input tensor".into());
    }
    let params: HashMap<String, f32> = if params_json.trim().is_empty() {
        HashMap::new()
    } else {
        serde_json::from_str(params_json).map_err(|e| format!("Invalid params JSON: {e}"))?
    };

    let canvas = prepare_canvas(rgba, width, height, &spec, &params)?;

    #[cfg(feature = "ai")]
    {
        if !std::path::Path::new(model_path).is_file() {
            return Err(format!("ONNX model not found at '{model_path}'"));
        }
        let bytes = std::fs::read(model_path)
            .map_err(|e| format!("Failed to read ONNX model '{model_path}': {e}"))?;
        let mut session = crate::ort_runtime::create_session(&bytes)?;
        let session_input_names: Vec<String> = session
            .inputs()
            .iter()
            .map(|i| i.name().to_string())
            .collect();

        let mut ort_inputs: Vec<(String, ort::value::DynValue)> = Vec::new();
        for (idx, binding) in spec.inputs.iter().enumerate() {
            let (shape, data) = pack_tensor(&canvas, binding, &params)?;
            let name = binding
                .name
                .clone()
                .or_else(|| session_input_names.get(idx).cloned())
                .unwrap_or_else(|| format!("input_{idx}"));
            let tensor = ort::value::Tensor::from_array((shape, data.into_boxed_slice()))
                .map_err(|e| e.to_string())?;
            ort_inputs.push((name, tensor.into_dyn()));
        }

        let outputs = session.run(ort_inputs).map_err(|e| e.to_string())?;
        let (_, val) = outputs
            .iter()
            .next()
            .ok_or("No output tensor returned by ONNX model")?;
        let (shape, data) = val.try_extract_tensor::<f32>().map_err(|e| e.to_string())?;

        let out_h = shape.get(2).copied().unwrap_or(canvas.height as i64).max(1) as usize;
        let out_w = shape.get(3).copied().unwrap_or(canvas.width as i64).max(1) as usize;
        let plane = out_w * out_h;
        let mut out_rgba = vec![255u8; plane * 4];

        match spec.output_kind {
            OutputKind::RgbaImage | OutputKind::DeltaRgb => {
                if data.len() < plane * 3 {
                    return Err("Output image tensor smaller than expected".into());
                }
                let max_v = data.iter().copied().fold(0.0f32, f32::max);
                let min_v = data.iter().copied().fold(0.0f32, f32::min);
                let is_minus_one = min_v < -0.05 && max_v <= 1.5;
                let scale_255 = if max_v > 2.0 { 1.0 } else { 255.0 };
                for i in 0..plane {
                    let mut r = data[i];
                    let mut g = data[plane + i];
                    let mut b = data[plane * 2 + i];
                    if is_minus_one {
                        r = (r + 1.0) * 0.5;
                        g = (g + 1.0) * 0.5;
                        b = (b + 1.0) * 0.5;
                    }
                    out_rgba[i * 4] = (r * scale_255).round().clamp(0.0, 255.0) as u8;
                    out_rgba[i * 4 + 1] = (g * scale_255).round().clamp(0.0, 255.0) as u8;
                    out_rgba[i * 4 + 2] = (b * scale_255).round().clamp(0.0, 255.0) as u8;
                }
            }
            OutputKind::AlphaMask | OutputKind::DepthPlane => {
                if data.len() < plane {
                    return Err("Output mask/depth tensor smaller than expected".into());
                }
                for i in 0..plane {
                    let v = (data[i].clamp(0.0, 1.0) * 255.0).round() as u8;
                    out_rgba[i * 4] = v;
                    out_rgba[i * 4 + 1] = v;
                    out_rgba[i * 4 + 2] = v;
                }
            }
        }

        if spec.composite == CompositeMode::Blend && out_w == canvas.width && out_h == canvas.height
        {
            let blend = spec
                .blend_control_id
                .as_deref()
                .and_then(|id| params.get(id).copied())
                .unwrap_or(1.0)
                .clamp(0.0, 1.0);
            for i in 0..plane {
                for c in 0..3 {
                    let orig = canvas.rgba[i * 4 + c] as f32;
                    let next = out_rgba[i * 4 + c] as f32;
                    out_rgba[i * 4 + c] = (orig * (1.0 - blend) + next * blend)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                }
            }
        }

        return Ok((out_rgba, out_w as u32, out_h as u32));
    }

    #[cfg(not(feature = "ai"))]
    {
        let _ = (model_path, canvas);
        Err("ONNX runtime ('ai' feature) is not enabled in this build".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pad_canvas_prepares_expanded_dims_and_outpaint_mask() {
        let src = vec![200u8; 4 * 4 * 4];
        let spec = RustPipelineSpec {
            pre_op: PipelinePreOp::PadCanvas,
            pad_control_id: Some("expand_px".into()),
            pad_px: Some(4),
            target_width: None,
            target_height: None,
            inputs: vec![
                TensorInputBinding {
                    name: Some("image".into()),
                    source: InputSource::ImageRgb,
                    control_id: None,
                    layout: TensorLayout::Nchw,
                    norm: TensorNorm::MinusOneOne,
                },
                TensorInputBinding {
                    name: Some("mask".into()),
                    source: InputSource::OutpaintMask,
                    control_id: None,
                    layout: TensorLayout::Nchw,
                    norm: TensorNorm::ZeroOne,
                },
            ],
            output_kind: OutputKind::RgbaImage,
            composite: CompositeMode::ExpandCanvas,
            blend_control_id: None,
        };
        let mut params = HashMap::new();
        params.insert("expand_px".into(), 2.0);

        let canvas = prepare_canvas(&src, 4, 4, &spec, &params).unwrap();
        assert_eq!(canvas.width, 8);
        assert_eq!(canvas.height, 8);
        // Corner pixel is outside original image -> outpaint_mask == 1.0
        assert_eq!(canvas.outpaint_mask[0], 1.0);
        // Center pixel (2,2) is inside original image -> outpaint_mask == 0.0
        assert_eq!(canvas.outpaint_mask[2 * 8 + 2], 0.0);

        let (img_shape, img_data) = pack_tensor(&canvas, &spec.inputs[0], &params).unwrap();
        assert_eq!(img_shape, vec![1, 3, 8, 8]);
        assert_eq!(img_data.len(), 3 * 8 * 8);
        // Corner is 0 -> normalized [-1, 1] => -1.0
        assert!((img_data[0] - (-1.0)).abs() < 1e-5);
    }

    #[test]
    fn rejects_empty_inputs_pipeline_json() {
        let src = vec![128u8; 4 * 4 * 4];
        let bad_json = r#"{"preOp":"none","inputs":[]}"#;
        let err = execute_rust_pipeline(&src, 4, 4, "missing.onnx", bad_json, "{}").unwrap_err();
        assert!(err.contains("at least one input tensor"));
    }
}
