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

pub fn tone_curve(_id: u64) -> ToneCurveInfo {
    let s = lock_session();
    let h = *s.controls.get("curve.highlights").unwrap_or(&0.0) as f32;
    let l = *s.controls.get("curve.lights").unwrap_or(&0.0) as f32;
    let d = *s.controls.get("curve.darks").unwrap_or(&0.0) as f32;
    let sh = *s.controls.get("curve.shadows").unwrap_or(&0.0) as f32;
    ToneCurveInfo::parametric(h, l, d, sh)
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
    let clamped = amount.clamp(0.0, 2.0);
    Ok(serde_json::json!({ "preset": id, "amount": clamped }).to_string())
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

pub fn crop_frame(_id: u64) -> CropFrame {
    CropFrame {
        left: 0.0,
        top: 0.0,
        right: 1.0,
        bottom: 1.0,
        angle: 0.0,
        aspect: 0.0,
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

pub fn view_geometry(_id: u64) -> ViewGeometry {
    ViewGeometry {
        width: 0,
        height: 0,
        turns: 0,
        flip_h: false,
        flip_v: false,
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
    Vec::new()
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
    Vec::new()
}

pub fn selected_spot() -> Option<u32> {
    None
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
    Vec::new()
}

pub fn selected_mask() -> Option<u32> {
    None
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
    LibraryOverview {
        all,
        edited,
        unedited: all.saturating_sub(edited),
        recently_added: all,
        deleted,
        albums,
        cameras: Vec::new(),
        keywords: Vec::new(),
        people: Vec::new(),
        places: Vec::new(),
    }
}

pub fn open_photo(id: u64) -> Result<PhotoInfo, String> {
    let mut s = lock_session();
    s.active_photo = Some(id);
    photo(id).ok_or_else(|| format!("no photo with id {id}"))
}

pub fn active_photo() -> Option<u64> {
    lock_session().active_photo
}
