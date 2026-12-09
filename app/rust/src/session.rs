//! Rust-side engine session state (kept outside `crate::api` so FRB codegen
//! does not generate bindings for private session internals).

use std::collections::HashMap;
use std::sync::{LazyLock, Mutex, PoisonError};

pub struct EngineSession {
    pub active_photo: Option<u64>,
    pub controls: HashMap<String, f64>,
    /// Structured edit state (layers, mask groups, retouch patches, point
    /// colours, …) mirrored from the Dart recipe so the engine session is
    /// the single source of truth for the whole edit.
    pub state: HashMap<String, serde_json::Value>,
    pub previous_controls: Option<HashMap<String, f64>>,
    pub before_controls: Option<HashMap<String, f64>>,
    pub copied_controls: Option<HashMap<String, f64>>,
    pub edit_floor: usize,
    pub in_adjustment: bool,
    pub memory_budget_mb: u32,
    pub process_version: u8,
    pub hdr: crate::advanced::HdrEdit,
    pub xmp_prefs: crate::advanced::XmpPrefs,
    pub bw_mix: [f32; 8],
    pub redeye: Vec<crate::advanced::RedEyeSpot>,
    pub mask_effects: Vec<crate::mask_effects::MaskEffect>,
    pub tool_effects: HashMap<String, String>,
}

impl Default for EngineSession {
    fn default() -> Self {
        Self {
            active_photo: None,
            controls: HashMap::new(),
            state: HashMap::new(),
            previous_controls: None,
            before_controls: None,
            copied_controls: None,
            edit_floor: 0,
            in_adjustment: false,
            memory_budget_mb: 512,
            process_version: 7,
            hdr: crate::advanced::HdrEdit::default(),
            xmp_prefs: crate::advanced::XmpPrefs::default(),
            bw_mix: [0.0; 8],
            redeye: Vec::new(),
            mask_effects: Vec::new(),
            tool_effects: HashMap::new(),
        }
    }
}

static SESSION: LazyLock<Mutex<EngineSession>> =
    LazyLock::new(|| Mutex::new(EngineSession::default()));

pub fn lock_session() -> std::sync::MutexGuard<'static, EngineSession> {
    SESSION.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Sets the engine memory budget in megabytes and returns the previous budget.
pub fn set_memory_budget(megabytes: u32) -> u32 {
    let mut s = lock_session();
    let prev = s.memory_budget_mb;
    s.memory_budget_mb = megabytes.max(64);
    drop(s);
    crate::preview::enforce_budget_now();
    prev
}

#[derive(Clone, Debug)]
pub struct CatalogPhoto {
    pub id: u64,
    pub path: String,
    pub content_hash: String,
    pub file_name: String,
    pub format: String,
    pub raw: bool,
    pub width: u32,
    pub height: u32,
    pub captured: String,
    pub rating: u8,
    pub flag: i8,
    pub title: String,
    pub caption: String,
    pub keywords: Vec<String>,
    pub copyright: String,
    pub camera: String,
    pub lens: String,
    pub aspect: f32,
    pub imported: String,
    pub modified: bool,
    pub deleted: bool,
    pub owned_by_library: bool,
}

#[derive(Clone, Debug)]
pub struct CatalogAlbum {
    pub id: u64,
    pub name: String,
    pub photo_ids: Vec<u64>,
}

pub struct LibraryCatalog {
    pub next_photo_id: u64,
    pub next_album_id: u64,
    pub photos: Vec<CatalogPhoto>,
    pub albums: Vec<CatalogAlbum>,
}

impl Default for LibraryCatalog {
    fn default() -> Self {
        Self {
            next_photo_id: 1,
            next_album_id: 1,
            photos: Vec::new(),
            albums: Vec::new(),
        }
    }
}

static CATALOG: LazyLock<Mutex<LibraryCatalog>> =
    LazyLock::new(|| Mutex::new(LibraryCatalog::default()));

pub fn lock_catalog() -> std::sync::MutexGuard<'static, LibraryCatalog> {
    CATALOG.lock().unwrap_or_else(PoisonError::into_inner)
}
