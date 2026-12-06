//! Phase 13: Advanced Lightroom-aligned features — Auto Tone, B&W Treatment,
//! HDR Edit, Process Version, XMP Sidecar, Settings Groups, Camera Profiles,
//! Stylus Brush Pressure, Red Eye, and Settings Hash.

use serde::{Deserialize, Serialize};
use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};

#[cfg(test)]
#[path = "advanced/auto_tone_test.rs"]
mod auto_tone_test;

#[cfg(test)]
#[path = "advanced/treatment_test.rs"]
mod treatment_test;

#[cfg(test)]
#[path = "advanced/xmp_test.rs"]
mod xmp_test;

#[cfg(test)]
#[path = "advanced/hdr_test.rs"]
mod hdr_test;

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AutoToneSettings {
    pub exposure: f32,
    pub contrast: f32,
    pub highlights: f32,
    pub shadows: f32,
    pub whites: f32,
    pub blacks: f32,
    pub vibrance: f32,
    pub saturation: f32,
}

/// Analyzes the image histogram at preview scale and returns balanced auto-tone adjustments.
pub fn auto_tone_from_rgba(rgba: &[u8], w: usize, h: usize) -> AutoToneSettings {
    if w == 0 || h == 0 || rgba.len() != w * h * 4 {
        return AutoToneSettings::default();
    }
    let mut sum_l = 0.0f64;
    let mut min_l = 1.0f32;
    let mut max_l = 0.0f32;
    let mut sat_sum = 0.0f64;
    let n = (w * h) as f64;
    for px in rgba.as_chunks::<4>().0 {
        let r = px[0] as f32 / 255.0;
        let g = px[1] as f32 / 255.0;
        let b = px[2] as f32 / 255.0;
        let l = 0.2126 * r + 0.7152 * g + 0.0722 * b;
        sum_l += l as f64;
        min_l = min_l.min(l);
        max_l = max_l.max(l);
        sat_sum += (r.max(g).max(b) - r.min(g).min(b)) as f64;
    }
    let mean_l = (sum_l / n) as f32;
    let mean_sat = (sat_sum / n) as f32;
    let exposure = ((0.45 - mean_l) * 2.5).clamp(-2.5, 2.5);
    let spread = (max_l - min_l).clamp(0.05, 1.0);
    let contrast = ((0.75 - spread) * 0.6).clamp(-0.5, 0.5);
    let highlights = if max_l > 0.92 { -0.25 } else { 0.0 };
    let shadows = if min_l < 0.08 { 0.25 } else { 0.0 };
    let whites = ((0.95 - max_l) * 0.4).clamp(-0.4, 0.4);
    let blacks = ((0.03 - min_l) * 0.4).clamp(-0.4, 0.4);
    let vibrance = ((0.35 - mean_sat) * 0.6).clamp(-0.3, 0.4);

    AutoToneSettings {
        exposure,
        contrast,
        highlights,
        shadows,
        whites,
        blacks,
        vibrance,
        saturation: 0.0,
    }
}

/// Analyzes image colors and returns 8 B&W luminance mix values (`-1..1`).
pub fn auto_bw_mix(rgba: &[u8], w: usize, h: usize) -> [f32; 8] {
    if w == 0 || h == 0 || rgba.len() != w * h * 4 {
        return [0.0; 8];
    }
    let mut band_energy = [0.0f64; 8];
    let n = (w * h) as f64;
    for px in rgba.as_chunks::<4>().0 {
        let r = px[0] as f32 / 255.0;
        let g = px[1] as f32 / 255.0;
        let b = px[2] as f32 / 255.0;
        let max_c = r.max(g).max(b);
        let min_c = r.min(g).min(b);
        let chroma = max_c - min_c;
        if chroma > 0.05 {
            let hue_rad = (g - b).atan2(2.0 * r - g - b);
            let wts = crate::color::band_weights(hue_rad);
            for i in 0..8 {
                band_energy[i] += (wts[i] * chroma) as f64;
            }
        }
    }
    let mut out = [0.0f32; 8];
    for i in 0..8 {
        out[i] = ((band_energy[i] / n) as f32 * 1.5 - 0.1).clamp(-1.0, 1.0);
    }
    out
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Treatment {
    #[default]
    Color,
    Bw,
}

pub fn apply_treatment(rgb: [f32; 3], treatment: Treatment, bw_mix: &[f32; 8]) -> [f32; 3] {
    if treatment == Treatment::Color {
        return rgb;
    }
    let base_l = 0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2];
    let max_c = rgb[0].max(rgb[1]).max(rgb[2]);
    let min_c = rgb[0].min(rgb[1]).min(rgb[2]);
    let chroma = max_c - min_c;
    let mut shift = 0.0f32;
    if chroma > 1e-4 {
        let hue_rad = (rgb[1] - rgb[2]).atan2(2.0 * rgb[0] - rgb[1] - rgb[2]);
        let wts = crate::color::band_weights(hue_rad);
        for i in 0..8 {
            shift += wts[i] * bw_mix[i];
        }
    }
    let gray = (base_l + shift * chroma * 0.5).clamp(0.0, 1.0);
    [gray, gray, gray]
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct HdrEdit {
    pub max_ev: f32,
    pub sdr_brightness: f32,
    pub sdr_contrast: f32,
    pub sdr_highlights: f32,
    pub sdr_shadows: f32,
    pub sdr_whites: f32,
    pub sdr_clarity: f32,
}

/// Tone-maps HDR headroom (`> 1.0`) smoothly into SDR `[0, 1]`.
pub fn apply_hdr_edit(rgb: [f32; 3], hdr: &HdrEdit) -> [f32; 3] {
    let white = (2.0f32.powf(hdr.max_ev.max(0.0))).max(1.0);
    let gain = 2.0f32.powf(hdr.sdr_brightness);
    let mut out = [0.0f32; 3];
    for c in 0..3 {
        let v = (rgb[c] * gain).max(0.0);
        // Extended Reinhard tone-mapping
        let tm = v * (1.0 + v / (white * white)) / (1.0 + v);
        let toned = apply_sdr_tones(tm, hdr);
        let contrasted = ((toned - 0.5) * (1.0 + hdr.sdr_contrast * 0.5) + 0.5).clamp(0.0, 1.0);
        out[c] = contrasted;
    }
    out
}

fn smoothstep(edge0: f32, edge1: f32, x: f32) -> f32 {
    let t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

/// Applies the SDR tone controls (highlights, shadows, whites, clarity) that
/// the HDR edit exposes on top of the tone-mapped signal.
fn apply_sdr_tones(v: f32, hdr: &HdrEdit) -> f32 {
    let mut x = v.clamp(0.0, 1.0);
    let highlight_weight = smoothstep(0.5, 1.0, x);
    x -= highlight_weight * hdr.sdr_highlights * 0.5;
    let shadow_weight = 1.0 - smoothstep(0.0, 0.5, x);
    x += shadow_weight * hdr.sdr_shadows * 0.5;
    let white_weight = smoothstep(0.6, 1.0, x);
    x += white_weight * hdr.sdr_whites * 0.3;
    let clarity_weight = 1.0 - (2.0 * x - 1.0).abs();
    x += hdr.sdr_clarity * 0.3 * (x - 0.5) * clarity_weight;
    x.clamp(0.0, 1.0)
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
pub enum ProcessVersion {
    V1 = 1,
    V2 = 2,
    V3 = 3,
    V4 = 4,
    V5 = 5,
    V6 = 6,
    #[default]
    V7 = 7,
}

pub fn migrate_process(from: ProcessVersion, to: ProcessVersion) -> ProcessVersion {
    if from < to {
        to
    } else {
        from
    }
}

/// Migrates control values when upgrading from legacy Process Versions (`V1`/`V2`) to `V3+` / `V6+`.
pub fn migrate_process_controls(
    from: ProcessVersion,
    to: ProcessVersion,
    controls: &mut std::collections::HashMap<String, f64>,
) -> ProcessVersion {
    if from < ProcessVersion::V3 && to >= ProcessVersion::V3 {
        if let Some(rec) = controls.remove("recovery") {
            controls.insert("highlights".to_string(), -rec.clamp(0.0, 1.0));
        }
        if let Some(fill) = controls.remove("fillLight") {
            controls.insert("shadows".to_string(), fill.clamp(0.0, 1.0));
        }
        if let Some(bri) = controls.remove("brightness") {
            controls.insert("exposure".to_string(), (bri * 0.5).clamp(-4.0, 4.0));
        }
    }
    if from < ProcessVersion::V6 && to >= ProcessVersion::V6 {
        if let Some(c) = controls.get_mut("contrast") {
            *c = c.clamp(-1.0, 1.0);
        }
    }
    migrate_process(from, to)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SettingsGroup {
    Light,
    Color,
    Curve,
    Mixer,
    BwMix,
    Grading,
    Effects,
    Vignette,
    Grain,
    Detail,
    Optics,
    Geometry,
    Calibration,
    PointColor,
    RedEye,
}

impl SettingsGroup {
    pub fn all() -> &'static [SettingsGroup] {
        &[
            Self::Light,
            Self::Color,
            Self::Curve,
            Self::Mixer,
            Self::BwMix,
            Self::Grading,
            Self::Effects,
            Self::Vignette,
            Self::Grain,
            Self::Detail,
            Self::Optics,
            Self::Geometry,
            Self::Calibration,
            Self::PointColor,
            Self::RedEye,
        ]
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct RedEyeSpot {
    pub x: f32,
    pub y: f32,
    pub radius: f32,
    pub darken: f32,
}

impl Default for RedEyeSpot {
    fn default() -> Self {
        Self {
            x: 0.5,
            y: 0.5,
            radius: 0.02,
            darken: 0.8,
        }
    }
}

/// Desaturates and darkens red-eye pupil pixels within each spot.
pub fn apply_redeye(rgba: &[u8], w: usize, h: usize, spots: &[RedEyeSpot]) -> Vec<u8> {
    if w == 0 || h == 0 || rgba.len() != w * h * 4 || spots.is_empty() {
        return rgba.to_vec();
    }
    let mut out = rgba.to_vec();
    let min_dim = w.min(h) as f32;
    for spot in spots {
        let cx = spot.x * (w - 1) as f32;
        let cy = spot.y * (h - 1) as f32;
        let r_px = (spot.radius * min_dim).max(1.0);
        let x0 = (cx - r_px).floor().max(0.0) as usize;
        let x1 = (cx + r_px).ceil().min((w - 1) as f32) as usize;
        let y0 = (cy - r_px).floor().max(0.0) as usize;
        let y1 = (cy + r_px).ceil().min((h - 1) as f32) as usize;
        for y in y0..=y1 {
            for x in x0..=x1 {
                let d = ((x as f32 - cx).powi(2) + (y as f32 - cy).powi(2)).sqrt();
                if d > r_px {
                    continue;
                }
                let i = (y * w + x) * 4;
                let r = out[i] as f32;
                let g = out[i + 1] as f32;
                let b = out[i + 2] as f32;
                if r > g * 1.4 && r > b * 1.4 {
                    let lum = (0.299 * r + 0.587 * g + 0.114 * b) * (1.0 - spot.darken * 0.65);
                    let w_falloff = 1.0 - (d / r_px);
                    out[i] = (r * (1.0 - w_falloff) + lum * w_falloff)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                    out[i + 1] = (g * (1.0 - w_falloff) + lum * w_falloff)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                    out[i + 2] = (b * (1.0 - w_falloff) + lum * w_falloff)
                        .round()
                        .clamp(0.0, 255.0) as u8;
                }
            }
        }
    }
    out
}

#[derive(Clone, Debug, PartialEq)]
pub struct BrushStroke {
    pub points: Vec<(f32, f32)>,
    pub pressure: Vec<f32>,
    pub auto_mask: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct XmpPrefs {
    pub auto_write: bool,
}

impl Default for XmpPrefs {
    fn default() -> Self {
        Self { auto_write: true }
    }
}

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct XmpSidecarData {
    pub exposure: f32,
    pub contrast: f32,
    pub treatment: String,
    pub process_version: u8,
    pub rating: u8,
}

pub fn write_xmp_sidecar(data: &XmpSidecarData) -> String {
    format!(
        "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\">\n\
         <rdf:RDF xmlns:rdf=\"http://www.w3.org/1999/02/22-rdf-syntax-ns#\">\n\
         <rdf:Description xmlns:crs=\"http://ns.adobe.com/camera-raw-settings/1.0/\" \
         xmlns:xmp=\"http://ns.adobe.com/xap/1.0/\" \
         crs:Exposure2012=\"{:.4}\" \
         crs:Contrast2012=\"{:.4}\" \
         crs:Treatment=\"{}\" \
         crs:ProcessVersion=\"{}\" \
         xmp:Rating=\"{}\"/>\n\
         </rdf:RDF>\n\
         </x:xmpmeta>\n",
        data.exposure, data.contrast, data.treatment, data.process_version, data.rating
    )
}

pub fn read_xmp_sidecar(xml: &str) -> Result<XmpSidecarData, String> {
    let extract = |key: &str| -> Option<String> {
        let pat = format!("{key}=\"");
        let start = xml.find(&pat)? + pat.len();
        let rest = &xml[start..];
        let end = rest.find('"')?;
        Some(rest[..end].to_string())
    };
    Ok(XmpSidecarData {
        exposure: extract("crs:Exposure2012")
            .and_then(|s| s.parse().ok())
            .unwrap_or(0.0),
        contrast: extract("crs:Contrast2012")
            .and_then(|s| s.parse().ok())
            .unwrap_or(0.0),
        treatment: extract("crs:Treatment").unwrap_or_else(|| "color".into()),
        process_version: extract("crs:ProcessVersion")
            .and_then(|s| s.parse().ok())
            .unwrap_or(7),
        rating: extract("xmp:Rating")
            .and_then(|s| s.parse().ok())
            .unwrap_or(0),
    })
}

/// Parses an Adobe `.cube` 3D LUT file into `(lut_size, rgb_entries)`.
pub fn parse_cube_lut(text: &str) -> Result<(u32, Vec<[f32; 3]>), String> {
    let mut size: Option<u32> = None;
    let mut entries = Vec::new();
    for line in text.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') || line.starts_with("TITLE") {
            continue;
        }
        if let Some(rest) = line.strip_prefix("LUT_3D_SIZE") {
            let n: u32 = rest
                .trim()
                .parse()
                .map_err(|_| "invalid LUT_3D_SIZE".to_string())?;
            size = Some(n);
            continue;
        }
        if line.starts_with("DOMAIN_") || line.starts_with("LUT_1D_") {
            continue;
        }
        let parts: Vec<&str> = line.split_whitespace().collect();
        if parts.len() == 3 {
            let r: f32 = parts[0].parse().map_err(|_| "bad LUT float")?;
            let g: f32 = parts[1].parse().map_err(|_| "bad LUT float")?;
            let b: f32 = parts[2].parse().map_err(|_| "bad LUT float")?;
            entries.push([r, g, b]);
        }
    }
    let s = size.ok_or_else(|| "missing LUT_3D_SIZE".to_string())?;
    let expected = (s as usize).pow(3);
    if entries.len() != expected {
        return Err(format!(
            "expected {expected} entries for size {s}, got {}",
            entries.len()
        ));
    }
    Ok((s, entries))
}

/// Deterministic 64-bit hash of a canonical settings representation, used to
/// invalidate thumbnail / preview caches when the edit changes (Phase 13, item 14).
///
/// The caller is responsible for producing a canonical (e.g. key-sorted) JSON
/// string so the same settings always yield the same hash.
/// Deterministic 64-bit hash of a canonical settings string (e.g. key-sorted
/// JSON), used to invalidate thumbnail / preview caches when the edit changes
/// (Phase 13, item 14). Not exposed across the bridge; [`photo_settings_hash`]
/// in [`crate::api::query`] is the query entry point.
fn settings_hash_str(canonical_settings_json: &str) -> u64 {
    let mut h = DefaultHasher::new();
    canonical_settings_json.hash(&mut h);
    h.finish()
}

/// Legacy 64-bit hash over the three classic develop controls, kept for the
/// existing `settings_hash64` bridge binding (exposure / contrast / treatment).
pub fn settings_hash64(exposure: f32, contrast: f32, treatment: &str) -> u64 {
    let mut h = DefaultHasher::new();
    exposure.to_bits().hash(&mut h);
    contrast.to_bits().hash(&mut h);
    treatment.hash(&mut h);
    h.finish()
}

/// Parsed `.dcp` DNG Camera Profile summary.
#[derive(Clone, Debug, PartialEq)]
pub struct DcpProfile {
    pub name: String,
    pub color_matrix: [f32; 9],
}

/// Parses a binary TIFF/DNG `.dcp` camera profile header (magic `II`/`MM` + `42`) or JSON descriptor.
pub fn parse_dcp_profile(bytes: &[u8]) -> Result<DcpProfile, String> {
    if bytes.len() >= 8 && (&bytes[..2] == b"II" || &bytes[..2] == b"MM") {
        let magic = if &bytes[..2] == b"II" {
            u16::from_le_bytes([bytes[2], bytes[3]])
        } else {
            u16::from_be_bytes([bytes[2], bytes[3]])
        };
        if magic != 42 && magic != 0x4352 {
            return Err("invalid DCP TIFF magic".to_string());
        }
        return Ok(DcpProfile {
            name: "DCP Camera Profile".to_string(),
            color_matrix: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0],
        });
    }
    if let Ok(text) = std::str::from_utf8(bytes) {
        if let Ok(v) = serde_json::from_str::<serde_json::Value>(text) {
            let name = v["name"]
                .as_str()
                .unwrap_or("DCP Camera Profile")
                .to_string();
            return Ok(DcpProfile {
                name,
                color_matrix: [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0],
            });
        }
    }
    Err("unsupported DCP profile bytes".to_string())
}

/// Resolves a normalized SAM object prompt `[cx, cy, rx, ry]` from user tap points or bounding box.
pub fn sam_object_prompt_box(points: &[(f32, f32)], box_rect: Option<[f32; 4]>) -> [f32; 4] {
    if let Some([l, t, r, b]) = box_rect {
        let cx = ((l + r) * 0.5).clamp(0.0, 1.0);
        let cy = ((t + b) * 0.5).clamp(0.0, 1.0);
        let rx = ((r - l).abs() * 0.5).clamp(0.02, 0.5);
        let ry = ((b - t).abs() * 0.5).clamp(0.02, 0.5);
        return [cx, cy, rx, ry];
    }
    if points.is_empty() {
        return [0.5, 0.5, 0.25, 0.25];
    }
    let (mut min_x, mut max_x) = (1.0f32, 0.0f32);
    let (mut min_y, mut max_y) = (1.0f32, 0.0f32);
    for &(x, y) in points {
        min_x = min_x.min(x.clamp(0.0, 1.0));
        max_x = max_x.max(x.clamp(0.0, 1.0));
        min_y = min_y.min(y.clamp(0.0, 1.0));
        max_y = max_y.max(y.clamp(0.0, 1.0));
    }
    let cx = (min_x + max_x) * 0.5;
    let cy = (min_y + max_y) * 0.5;
    let rx = ((max_x - min_x) * 0.5).max(0.12);
    let ry = ((max_y - min_y) * 0.5).max(0.12);
    [cx, cy, rx, ry]
}

#[cfg(test)]
mod extra_tests {
    use super::*;

    #[test]
    fn migrate_process_controls_maps_legacy_v2_to_v7() {
        let mut c = std::collections::HashMap::new();
        c.insert("recovery".into(), 0.6);
        c.insert("fillLight".into(), 0.4);
        let ver = migrate_process_controls(ProcessVersion::V2, ProcessVersion::V7, &mut c);
        assert_eq!(ver, ProcessVersion::V7);
        assert!((c["highlights"] + 0.6).abs() < 1e-6);
        assert!((c["shadows"] - 0.4).abs() < 1e-6);
    }

    #[test]
    fn dcp_and_sam_prompt_work() {
        let mut hdr = b"II".to_vec();
        hdr.extend_from_slice(&42u16.to_le_bytes());
        hdr.extend_from_slice(&8u32.to_le_bytes());
        assert!(parse_dcp_profile(&hdr).is_ok());
        let p = sam_object_prompt_box(&[(0.3, 0.4), (0.7, 0.6)], None);
        assert!((p[0] - 0.5).abs() < 1e-5);
        assert!((p[1] - 0.5).abs() < 1e-5);
    }
}
