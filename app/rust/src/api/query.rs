//! Read-side query APIs exposed across `flutter_rust_bridge` (Phase 7, LightCraft parity).

use crate::session::lock_session;

#[cfg(test)]
#[path = "query_test.rs"]
mod query_test;

pub const CURVE_SAMPLES: usize = 129;

#[derive(Clone, Debug, PartialEq)]
pub struct ToneCurveInfo {
    pub master: Vec<f32>,
    pub red: Vec<f32>,
    pub green: Vec<f32>,
    pub blue: Vec<f32>,
    pub preset: String,
    pub all_presets: Vec<String>,
}

impl ToneCurveInfo {
    pub fn parametric(highlights: f32, lights: f32, darks: f32, shadows: f32) -> Self {
        let mut master = Vec::with_capacity(CURVE_SAMPLES);
        let h = highlights.clamp(-1.0, 1.0) * 0.15;
        let l = lights.clamp(-1.0, 1.0) * 0.15;
        let d = darks.clamp(-1.0, 1.0) * 0.15;
        let s = shadows.clamp(-1.0, 1.0) * 0.15;
        for i in 0..CURVE_SAMPLES {
            let x = i as f32 / (CURVE_SAMPLES - 1) as f32;
            let w_s = (1.0 - (x / 0.25).min(1.0)).powi(2) * x * 4.0;
            let w_d = (1.0 - ((x - 0.35).abs() / 0.35).min(1.0)).powi(2);
            let w_l = (1.0 - ((x - 0.65).abs() / 0.35).min(1.0)).powi(2);
            let w_h = (1.0 - ((1.0 - x) / 0.25).min(1.0)).powi(2) * (1.0 - x) * 4.0;
            let y = (x + s * w_s + d * w_d + l * w_l + h * w_h).clamp(0.0, 1.0);
            master.push(y);
        }
        let identity: Vec<f32> = (0..CURVE_SAMPLES)
            .map(|i| i as f32 / (CURVE_SAMPLES - 1) as f32)
            .collect();
        Self {
            master,
            red: identity.clone(),
            green: identity.clone(),
            blue: identity,
            preset: "Linear".to_string(),
            all_presets: vec![
                "Linear".into(),
                "Medium Contrast".into(),
                "Strong Contrast".into(),
            ],
        }
    }
}

pub fn tone_curve(id: u64) -> ToneCurveInfo {
    let s = lock_session();
    let prefix = if id > 0
        && s.controls
            .contains_key(&format!("photo.{id}.curve.highlights"))
    {
        format!("photo.{id}.")
    } else {
        String::new()
    };
    let get = |k: &str| {
        *s.controls
            .get(&format!("{prefix}{k}"))
            .or_else(|| s.controls.get(k))
            .unwrap_or(&0.0) as f32
    };
    ToneCurveInfo::parametric(
        get("curve.highlights"),
        get("curve.lights"),
        get("curve.darks"),
        get("curve.shadows"),
    )
}

pub fn point_curve(points: Vec<(f32, f32)>, samples: u32) -> Vec<f32> {
    let n = (samples as usize).max(2);
    if points.is_empty() {
        return (0..n).map(|i| i as f32 / (n - 1) as f32).collect();
    }
    let mut pts = points;
    pts.sort_by(|a, b| a.0.total_cmp(&b.0));
    (0..n)
        .map(|i| {
            let x = i as f32 / (n - 1) as f32;
            if x <= pts[0].0 {
                return pts[0].1.clamp(0.0, 1.0);
            }
            if x >= pts[pts.len() - 1].0 {
                return pts[pts.len() - 1].1.clamp(0.0, 1.0);
            }
            for w in pts.windows(2) {
                if x >= w[0].0 && x <= w[1].0 {
                    let span = (w[1].0 - w[0].0).max(1e-6);
                    let t = (x - w[0].0) / span;
                    return (w[0].1 + (w[1].1 - w[0].1) * t).clamp(0.0, 1.0);
                }
            }
            x
        })
        .collect()
}

#[derive(Clone, Debug, PartialEq)]
pub struct Choice {
    pub id: String,
    pub label: String,
    pub temp_kelvin: f32,
    pub tint: f32,
}

pub fn white_balance_modes() -> Vec<Choice> {
    vec![
        Choice {
            id: "asShot".into(),
            label: "As Shot".into(),
            temp_kelvin: 5500.0,
            tint: 0.0,
        },
        Choice {
            id: "auto".into(),
            label: "Auto".into(),
            temp_kelvin: 5500.0,
            tint: 0.0,
        },
        Choice {
            id: "daylight".into(),
            label: "Daylight".into(),
            temp_kelvin: 5500.0,
            tint: 10.0,
        },
        Choice {
            id: "cloudy".into(),
            label: "Cloudy".into(),
            temp_kelvin: 6500.0,
            tint: 10.0,
        },
        Choice {
            id: "shade".into(),
            label: "Shade".into(),
            temp_kelvin: 7500.0,
            tint: 10.0,
        },
        Choice {
            id: "tungsten".into(),
            label: "Tungsten".into(),
            temp_kelvin: 2850.0,
            tint: 0.0,
        },
        Choice {
            id: "fluorescent".into(),
            label: "Fluorescent".into(),
            temp_kelvin: 3800.0,
            tint: 21.0,
        },
        Choice {
            id: "flash".into(),
            label: "Flash".into(),
            temp_kelvin: 5500.0,
            tint: 0.0,
        },
    ]
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PresetInfo {
    pub id: String,
    pub name: String,
    pub category: String,
    pub is_user: bool,
}

pub fn presets() -> Vec<PresetInfo> {
    vec![
        PresetInfo {
            id: "natural".into(),
            name: "Natural".into(),
            category: "Color".into(),
            is_user: false,
        },
        PresetInfo {
            id: "vivid".into(),
            name: "Vivid".into(),
            category: "Color".into(),
            is_user: false,
        },
        PresetInfo {
            id: "bw_classic".into(),
            name: "B&W Classic".into(),
            category: "Monochrome".into(),
            is_user: false,
        },
        PresetInfo {
            id: "cinema_teal_orange".into(),
            name: "Teal & Orange".into(),
            category: "Cinema".into(),
            is_user: false,
        },
    ]
}

pub fn apply_preset(id: String, amount: f32) -> Result<String, String> {
    let clamped = amount.clamp(0.0, 2.0) as f64;
    let parsed_map: Option<serde_json::Map<String, serde_json::Value>> =
        if id.trim_start().starts_with('{') {
            Some(
                serde_json::from_str::<serde_json::Value>(&id)
                    .map_err(|e| format!("invalid preset JSON: {e}"))?
                    .as_object()
                    .ok_or_else(|| "preset JSON must be an object".to_string())?
                    .clone(),
            )
        } else {
            None
        };
    let mut s = lock_session();
    let mut applied = 0usize;
    if let Some(map) = parsed_map {
        for (k, v) in map {
            if let Some(val) = v.as_f64() {
                s.controls.insert(k, val * clamped);
                applied += 1;
            }
        }
    } else {
        let builtins: &[(&str, f64)] = match id.as_str() {
            "natural" => &[("exposure", 0.15), ("vibrance", 10.0)],
            "vivid" => &[("contrast", 18.0), ("vibrance", 25.0), ("saturation", 10.0)],
            "bw_classic" => &[("contrast", 20.0), ("saturation", -100.0)],
            "cinema_teal_orange" => &[("contrast", 15.0), ("temperature", 8.0), ("vibrance", 15.0)],
            _ => &[],
        };
        for &(k, val) in builtins {
            s.controls.insert(k.to_string(), val * clamped);
            applied += 1;
        }
        if builtins.is_empty() {
            return Err(format!("unknown preset: {id}"));
        }
    }
    Ok(serde_json::json!({ "preset": id, "amount": clamped, "applied": applied }).to_string())
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ProfileEntry {
    pub id: String,
    pub name: String,
    pub group: String,
}

pub fn profiles() -> Vec<ProfileEntry> {
    vec![
        ProfileEntry {
            id: "aperturex_color".into(),
            name: "ApertureX Color".into(),
            group: "ApertureX".into(),
        },
        ProfileEntry {
            id: "aperturex_monochrome".into(),
            name: "ApertureX Monochrome".into(),
            group: "ApertureX".into(),
        },
        ProfileEntry {
            id: "adobe_neutral".into(),
            name: "Neutral".into(),
            group: "Camera".into(),
        },
    ]
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CropFrame {
    pub left: f32,
    pub top: f32,
    pub right: f32,
    pub bottom: f32,
    pub angle: f32,
    pub aspect: f32,
}

pub fn crop_frame(id: u64) -> CropFrame {
    let s = lock_session();
    let crop = s.state.get("crop").and_then(|v| v.as_array());
    let l = crop
        .and_then(|a| a.first())
        .and_then(|v| v.as_f64())
        .unwrap_or_else(|| *s.controls.get("crop.left").unwrap_or(&0.0)) as f32;
    let t = crop
        .and_then(|a| a.get(1))
        .and_then(|v| v.as_f64())
        .unwrap_or_else(|| *s.controls.get("crop.top").unwrap_or(&0.0)) as f32;
    let r = crop
        .and_then(|a| a.get(2))
        .and_then(|v| v.as_f64())
        .unwrap_or_else(|| *s.controls.get("crop.right").unwrap_or(&1.0)) as f32;
    let b = crop
        .and_then(|a| a.get(3))
        .and_then(|v| v.as_f64())
        .unwrap_or_else(|| *s.controls.get("crop.bottom").unwrap_or(&1.0)) as f32;
    let angle = *s
        .controls
        .get(&format!("photo.{id}.straighten"))
        .or_else(|| s.controls.get("straighten"))
        .unwrap_or(&0.0) as f32;
    let w = (r - l).abs().max(1e-4);
    let h = (b - t).abs().max(1e-4);
    CropFrame {
        left: l,
        top: t,
        right: r,
        bottom: b,
        angle,
        aspect: w / h,
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ViewGeometry {
    pub width: u32,
    pub height: u32,
    pub turns: u32,
    pub flip_h: bool,
    pub flip_v: bool,
}

pub fn view_geometry(id: u64) -> ViewGeometry {
    let (width, height) = {
        let cat = crate::session::lock_catalog();
        cat.photos
            .iter()
            .find(|p| p.id == id)
            .map(|p| (p.width, p.height))
            .unwrap_or((0, 0))
    };
    let s = lock_session();
    let turns = (*s.controls.get("rotation").unwrap_or(&0.0) as u32) % 4;
    let flip_h = *s.controls.get("flipH").unwrap_or(&0.0) > 0.5;
    let flip_v = *s.controls.get("flipV").unwrap_or(&0.0) > 0.5;
    ViewGeometry {
        width,
        height,
        turns,
        flip_h,
        flip_v,
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct UprightGuide {
    pub x0: f32,
    pub y0: f32,
    pub x1: f32,
    pub y1: f32,
}

pub fn upright_guides(_id: u64) -> Vec<UprightGuide> {
    let s = lock_session();
    let Some(arr) = s.state.get("uprightGuides").and_then(|v| v.as_array()) else {
        return Vec::new();
    };
    arr.iter()
        .map(|g| UprightGuide {
            x0: g["x0"].as_f64().unwrap_or(0.0) as f32,
            y0: g["y0"].as_f64().unwrap_or(0.0) as f32,
            x1: g["x1"].as_f64().unwrap_or(0.0) as f32,
            y1: g["y1"].as_f64().unwrap_or(0.0) as f32,
        })
        .collect()
}

pub fn guide_point(_id: u64, x: f32, y: f32) -> (f32, f32) {
    (x.clamp(0.0, 1.0), y.clamp(0.0, 1.0))
}

#[derive(Clone, Debug, PartialEq)]
pub struct SpotInfo {
    pub index: u32,
    pub mode: String,
    pub target_x: f32,
    pub target_y: f32,
    pub source_x: f32,
    pub source_y: f32,
    pub radius: f32,
    pub feather: f32,
    pub opacity: f32,
}

pub fn spots(_id: u64) -> Vec<SpotInfo> {
    let s = lock_session();
    let Some(arr) = s.state.get("retouchPatches").and_then(|v| v.as_array()) else {
        return Vec::new();
    };
    arr.iter()
        .enumerate()
        .map(|(idx, p)| SpotInfo {
            index: idx as u32,
            mode: p["mode"].as_str().unwrap_or("heal").to_string(),
            target_x: p["targetX"].as_f64().unwrap_or(0.5) as f32,
            target_y: p["targetY"].as_f64().unwrap_or(0.5) as f32,
            source_x: p["sourceX"].as_f64().unwrap_or(0.5) as f32,
            source_y: p["sourceY"].as_f64().unwrap_or(0.5) as f32,
            radius: p["radius"].as_f64().unwrap_or(0.05) as f32,
            feather: p["feather"].as_f64().unwrap_or(0.5) as f32,
            opacity: p["opacity"].as_f64().unwrap_or(1.0) as f32,
        })
        .collect()
}

pub fn selected_spot() -> Option<u32> {
    lock_session()
        .state
        .get("selectedSpot")
        .and_then(|v| v.as_u64())
        .map(|v| v as u32)
}

#[derive(Clone, Debug, PartialEq)]
pub struct MaskInfo {
    pub index: u32,
    pub name: String,
    pub kind: u32,
    pub visible: bool,
    pub inverted: bool,
    pub amount: f32,
}

pub fn masks(_id: u64) -> Vec<MaskInfo> {
    let s = lock_session();
    let Some(arr) = s.state.get("layers").and_then(|v| v.as_array()) else {
        return Vec::new();
    };
    arr.iter()
        .enumerate()
        .map(|(idx, l)| MaskInfo {
            index: idx as u32,
            name: l["name"]
                .as_str()
                .map(|s| s.to_string())
                .unwrap_or_else(|| format!("Mask {}", idx + 1)),
            kind: l["kind"].as_u64().unwrap_or(0) as u32,
            visible: l["visible"].as_bool().unwrap_or(true),
            inverted: l["inverted"].as_bool().unwrap_or(false),
            amount: l["amount"].as_f64().unwrap_or(1.0) as f32,
        })
        .collect()
}

pub fn selected_mask() -> Option<u32> {
    lock_session()
        .state
        .get("selectedMask")
        .and_then(|v| v.as_u64())
        .map(|v| v as u32)
}

#[derive(Clone, Debug, PartialEq)]
pub struct PhotoInfo {
    pub id: u64,
    pub file_name: String,
    pub format: String,
    pub raw: bool,
    pub width: u32,
    pub height: u32,
    pub captured: String,
    pub rating: u8,
    pub flag: i8,
    pub title: String,
    pub camera: String,
    pub lens: String,
    pub aspect: f32,
    pub imported: String,
    pub modified: bool,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Facet {
    pub name: String,
    pub count: u32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AlbumInfo {
    pub id: u64,
    pub name: String,
    pub count: u32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LibraryOverview {
    pub all: u32,
    pub edited: u32,
    pub unedited: u32,
    pub recently_added: u32,
    pub deleted: u32,
    pub albums: Vec<AlbumInfo>,
    pub cameras: Vec<Facet>,
    pub keywords: Vec<Facet>,
    pub people: Vec<Facet>,
    pub places: Vec<Facet>,
}

pub fn photos() -> Vec<PhotoInfo> {
    let cat = crate::session::lock_catalog();
    cat.photos
        .iter()
        .filter(|p| !p.deleted)
        .map(|p| PhotoInfo {
            id: p.id,
            file_name: p.file_name.clone(),
            format: p.format.clone(),
            raw: p.raw,
            width: p.width,
            height: p.height,
            captured: p.captured.clone(),
            rating: p.rating,
            flag: p.flag,
            title: p.title.clone(),
            camera: p.camera.clone(),
            lens: p.lens.clone(),
            aspect: p.aspect,
            imported: p.imported.clone(),
            modified: p.modified,
        })
        .collect()
}

pub fn photo(id: u64) -> Option<PhotoInfo> {
    photos().into_iter().find(|p| p.id == id)
}

pub fn library_overview() -> LibraryOverview {
    let cat = crate::session::lock_catalog();
    let active: Vec<&crate::session::CatalogPhoto> =
        cat.photos.iter().filter(|p| !p.deleted).collect();
    let deleted = cat.photos.iter().filter(|p| p.deleted).count() as u32;
    let edited = active.iter().filter(|p| p.modified).count() as u32;
    let all = active.len() as u32;
    let albums = cat
        .albums
        .iter()
        .map(|a| AlbumInfo {
            id: a.id,
            name: a.name.clone(),
            count: a.photo_ids.len() as u32,
        })
        .collect();
    let mut cam_counts: std::collections::BTreeMap<String, u32> = std::collections::BTreeMap::new();
    let mut kw_counts: std::collections::BTreeMap<String, u32> = std::collections::BTreeMap::new();
    for p in cat.photos.iter().filter(|p| !p.deleted) {
        if !p.camera.is_empty() {
            *cam_counts.entry(p.camera.clone()).or_insert(0) += 1;
        }
        for k in &p.keywords {
            if !k.is_empty() {
                *kw_counts.entry(k.clone()).or_insert(0) += 1;
            }
        }
    }
    let cameras = cam_counts
        .into_iter()
        .map(|(name, count)| Facet { name, count })
        .collect();
    let keywords = kw_counts
        .into_iter()
        .map(|(name, count)| Facet { name, count })
        .collect();
    let people = session_people_facets();
    let places = session_places_facets();
    LibraryOverview {
        all,
        edited,
        unedited: all.saturating_sub(edited),
        recently_added: all,
        deleted,
        albums,
        cameras,
        keywords,
        people,
        places,
    }
}

/// Reads people facets from the session state (set by face/people detection).
fn session_people_facets() -> Vec<Facet> {
    let s = crate::session::lock_session();
    let Some(arr) = s.state.get("people").and_then(|v| v.as_array()) else {
        return Vec::new();
    };
    arr.iter()
        .filter_map(|p| {
            let name = p.get("name").and_then(|v| v.as_str())?;
            let count = p.get("count").and_then(|v| v.as_u64()).unwrap_or(1) as u32;
            Some(Facet {
                name: name.to_string(),
                count,
            })
        })
        .collect()
}

/// Reads place facets from the session state (set by geocoding).
fn session_places_facets() -> Vec<Facet> {
    let s = crate::session::lock_session();
    let Some(arr) = s.state.get("places").and_then(|v| v.as_array()) else {
        return Vec::new();
    };
    arr.iter()
        .filter_map(|p| {
            let name = p.get("name").and_then(|v| v.as_str())?;
            let count = p.get("count").and_then(|v| v.as_u64()).unwrap_or(1) as u32;
            Some(Facet {
                name: name.to_string(),
                count,
            })
        })
        .collect()
}

pub fn open_photo(id: u64) -> Result<PhotoInfo, String> {
    let mut s = lock_session();
    s.active_photo = Some(id);
    photo(id).ok_or_else(|| format!("no photo with id {id}"))
}

pub fn active_photo() -> Option<u64> {
    lock_session().active_photo
}

/// Deterministic settings hash for the photo's current develop controls,
/// used to invalidate thumbnail / preview caches when the edit changes.
pub fn photo_settings_hash(id: u64) -> u64 {
    let s = lock_session();
    let prefix = format!("photo.{id}.");
    let mut pairs: Vec<(String, f64)> = s
        .controls
        .iter()
        .filter(|(k, _)| k.starts_with(&prefix))
        .map(|(k, v)| (k[prefix.len()..].to_string(), *v))
        .collect();
    pairs.sort_by(|a, b| a.0.cmp(&b.0));
    let json = serde_json::to_string(&pairs).expect("controls serialize");
    crate::advanced::settings_hash64(json)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn query_reads_session_crop_spots_masks_and_facets() {
        {
            let mut s = lock_session();
            s.state.insert(
                "retouchPatches".into(),
                serde_json::json!([{"mode": "fill", "targetX": 0.2, "targetY": 0.3}]),
            );
            s.state.insert(
                "layers".into(),
                serde_json::json!([{"name": "Sky", "kind": 5, "amount": 0.8}]),
            );
            s.controls.insert("crop.left".into(), 0.1);
            s.controls.insert("crop.right".into(), 0.9);
        }
        assert_eq!(spots(1).len(), 1);
        assert_eq!(spots(1)[0].mode, "fill");
        assert_eq!(masks(1).len(), 1);
        assert_eq!(masks(1)[0].name, "Sky");
        let cf = crop_frame(1);
        assert!((cf.left - 0.1).abs() < 1e-5);
        assert!((cf.right - 0.9).abs() < 1e-5);
    }

    #[test]
    fn apply_preset_applies_resolved_parameters() {
        apply_preset(r#"{"light.exposure":1.0}"#.into(), 0.5).expect("preset applies");
        let val = lock_session()
            .controls
            .get("light.exposure")
            .copied()
            .unwrap_or(0.0);
        assert!((val - 0.5).abs() < 1e-3, "got {val}");
    }

    #[test]
    fn selected_spot_and_mask_read_session() {
        {
            let mut s = lock_session();
            s.state.insert("selectedSpot".into(), serde_json::json!(2));
            s.state.insert("selectedMask".into(), serde_json::json!(1));
        }
        assert_eq!(selected_spot(), Some(2));
        assert_eq!(selected_mask(), Some(1));
    }

    #[test]
    fn photo_settings_hash_changes_with_controls() {
        let h1 = photo_settings_hash(1);
        {
            let mut s = lock_session();
            s.controls.insert("photo.1.exposure".into(), 1.0);
        }
        let h2 = photo_settings_hash(1);
        assert_ne!(
            h1, h2,
            "adding a control must change the photo settings hash"
        );
        {
            let mut s = lock_session();
            s.controls.insert("photo.1.exposure".into(), 1.0);
            s.controls.insert("photo.1.contrast".into(), 0.5);
        }
        let h3 = photo_settings_hash(1);
        assert_ne!(h2, h3, "adding another control must change the hash");
    }
}
