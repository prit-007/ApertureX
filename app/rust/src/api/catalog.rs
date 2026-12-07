//! Catalogue bridge API (Phase 27).
//!
//! Exposes the Rust LibraryCatalog to Dart via JSON over FRB.

use crate::catalog::model::{
    CatalogPhoto, ColorLabel, Flag, LibraryCatalog, MediaKind, Rating, Source,
};
use crate::catalog::query::{date_runs_of, filter_photos, Filter, RatingOp};
use serde_json;

static CATALOG: std::sync::Mutex<Option<LibraryCatalog>> = std::sync::Mutex::new(None);
static JOURNAL: std::sync::Mutex<Option<crate::catalog::journal::Journal>> =
    std::sync::Mutex::new(None);

fn catalog() -> std::sync::MutexGuard<'static, Option<LibraryCatalog>> {
    CATALOG.lock().unwrap()
}

fn journal() -> std::sync::MutexGuard<'static, Option<crate::catalog::journal::Journal>> {
    JOURNAL.lock().unwrap()
}

/// Initialize the catalogue (call once at app start).
pub fn catalog_init(_payload: &str) -> Result<String, String> {
    let mut cat = catalog();
    if cat.is_some() {
        return Ok(serde_json::json!({"ok": true, "already": true}).to_string());
    }
    *cat = Some(LibraryCatalog::new());
    let mut jrn = journal();
    *jrn = Some(crate::catalog::journal::Journal::new(1000));
    Ok(serde_json::json!({"ok": true}).to_string())
}

/// Add a photo to the catalogue.
/// Input JSON: {file_name, file_path, media_kind, width, height, ...}
/// Output JSON: {id}
pub fn catalog_add_photo(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid add_photo payload: {e}"))?;
    let file_name = v["file_name"]
        .as_str()
        .ok_or_else(|| "file_name required".to_string())?
        .to_string();
    let file_path = v["file_path"]
        .as_str()
        .ok_or_else(|| "file_path required".to_string())?
        .to_string();
    let media_kind = match v["media_kind"].as_str() {
        Some("photo") => MediaKind::Photo,
        Some("video") => MediaKind::Video,
        Some("raw") => MediaKind::Raw,
        _ => MediaKind::Photo,
    };
    let width = v["width"].as_u64().unwrap_or(0) as u32;
    let height = v["height"].as_u64().unwrap_or(0) as u32;

    let photo = CatalogPhoto {
        id: 0,
        file_name,
        file_path,
        media_kind,
        width,
        height,
        captured: v["captured"].as_i64(),
        rating: Rating::new(v["rating"].as_u64().unwrap_or(0) as u8),
        flag: match v["flag"].as_str() {
            Some("picked") => Flag::Picked,
            Some("rejected") => Flag::Rejected,
            _ => Flag::None,
        },
        label: v["label"].as_str().map(|s| match s {
            "red" => ColorLabel::Red,
            "yellow" => ColorLabel::Yellow,
            "green" => ColorLabel::Green,
            "blue" => ColorLabel::Blue,
            "purple" => ColorLabel::Purple,
            "orange" => ColorLabel::Orange,
            "brown" => ColorLabel::Brown,
            _ => ColorLabel::None,
        }),
        keywords: v["keywords"]
            .as_array()
            .map(|arr| {
                arr.iter()
                    .filter_map(|v| v.as_str().map(|s| s.to_string()))
                    .collect()
            })
            .unwrap_or_default(),
        place: v["place"].as_str().map(|s| s.to_string()),
        people: v["people"]
            .as_array()
            .map(|arr| {
                arr.iter()
                    .filter_map(|v| v.as_str().map(|s| s.to_string()))
                    .collect()
            })
            .unwrap_or_default(),
        stack_id: None,
        source: Source::Imported,
        copyright_status: crate::catalog::model::CopyrightStatus::Unknown,
        is_edited: false,
    };

    let mut cat = catalog();
    let cat = cat
        .as_mut()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    let id = cat.add_photo(photo);
    Ok(serde_json::json!({"id": id}).to_string())
}

/// Create a stack from photo ids.
/// Input JSON: {photo_ids: [1, 2, 3], collapsed: false}
/// Output JSON: {stack_id}
pub fn catalog_stack(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid stack payload: {e}"))?;
    let photo_ids = v["photo_ids"]
        .as_array()
        .ok_or_else(|| "photo_ids array required".to_string())?
        .iter()
        .filter_map(|x| x.as_u64())
        .collect();
    let collapsed = v["collapsed"].as_bool().unwrap_or(false);

    let mut cat = catalog();
    let cat = cat
        .as_mut()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    let stack_id = cat.stack(photo_ids, collapsed)?;
    Ok(serde_json::json!({"stack_id": stack_id}).to_string())
}

/// Unstack a stack.
/// Input JSON: {stack_id}
/// Output JSON: {ok: true}
pub fn catalog_unstack(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid unstack payload: {e}"))?;
    let stack_id = v["stack_id"]
        .as_u64()
        .ok_or_else(|| "stack_id required".to_string())?;

    let mut cat = catalog();
    let cat = cat
        .as_mut()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    cat.unstack(stack_id)?;
    Ok(serde_json::json!({"ok": true}).to_string())
}

/// Set a photo's colour label.
/// Input JSON: {photo_id, label: "red"|"yellow"|...|null}
/// Output JSON: {ok: true}
pub fn catalog_set_label(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid set_label payload: {e}"))?;
    let photo_id = v["photo_id"]
        .as_u64()
        .ok_or_else(|| "photo_id required".to_string())?;

    let label: Option<ColorLabel> = match v["label"].as_str() {
        Some("red") => Some(ColorLabel::Red),
        Some("yellow") => Some(ColorLabel::Yellow),
        Some("green") => Some(ColorLabel::Green),
        Some("blue") => Some(ColorLabel::Blue),
        Some("purple") => Some(ColorLabel::Purple),
        Some("orange") => Some(ColorLabel::Orange),
        Some("brown") => Some(ColorLabel::Brown),
        Some(_) => return Err("invalid label".to_string()),
        None => None,
    };

    let mut cat = catalog();
    let cat = cat
        .as_mut()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    match label {
        Some(l) => cat.set_label(photo_id, l)?,
        None => cat.clear_label(photo_id)?,
    }
    Ok(serde_json::json!({"ok": true}).to_string())
}

/// Query photos with a filter.
/// Input JSON: Filter JSON
/// Output JSON: {photo_ids: [...], count: N}
pub fn catalog_query(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid query payload: {e}"))?;

    let mut filter = Filter::default();
    if let Some(rating) = v["rating"].as_u64() {
        filter.rating = Some(RatingOp::AtLeast(rating as u8));
    }
    if let Some(flag) = v["flag"].as_str() {
        filter.flag = Some(match flag {
            "picked" => Flag::Picked,
            "rejected" => Flag::Rejected,
            _ => Flag::None,
        });
    }
    if let Some(keyword) = v["keyword"].as_str() {
        filter.keyword = Some(keyword.to_string());
    }
    if let Some(edited) = v["edited"].as_bool() {
        filter.edited = Some(edited);
    }

    let cat = catalog();
    let cat = cat
        .as_ref()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    let result = filter_photos(&cat.photos, &filter);
    Ok(serde_json::json!({
        "photo_ids": result.photo_ids,
        "count": result.count,
    })
    .to_string())
}

/// Undo the last catalogue operation.
pub fn catalog_journal_undo(_payload: &str) -> Result<String, String> {
    let mut cat = catalog();
    let mut jrn = journal();
    let cat = cat
        .as_mut()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    let jrn = jrn
        .as_mut()
        .ok_or_else(|| "journal not initialized".to_string())?;
    jrn.undo(cat)?;
    Ok(serde_json::json!({"ok": true}).to_string())
}

/// Redo the last undone catalogue operation.
pub fn catalog_journal_redo(_payload: &str) -> Result<String, String> {
    let mut cat = catalog();
    let mut jrn = journal();
    let cat = cat
        .as_mut()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    let jrn = jrn
        .as_mut()
        .ok_or_else(|| "journal not initialized".to_string())?;
    jrn.redo(cat)?;
    Ok(serde_json::json!({"ok": true}).to_string())
}

/// Get date runs for grouping photos by date.
/// Input JSON: {group_by: "day"|"month"|"year"|"weekday"}
/// Output JSON: [{label, start, end, photo_ids: [...]}]
pub fn catalog_date_runs(payload: &str) -> Result<String, String> {
    let v: serde_json::Value =
        serde_json::from_str(payload).map_err(|e| format!("invalid date_runs payload: {e}"))?;
    let group_by = match v["group_by"].as_str() {
        Some("day") => crate::catalog::query::GroupBy::Day,
        Some("month") => crate::catalog::query::GroupBy::Month,
        Some("year") => crate::catalog::query::GroupBy::Year,
        Some("weekday") => crate::catalog::query::GroupBy::Weekday,
        _ => crate::catalog::query::GroupBy::Day,
    };

    let cat = catalog();
    let cat = cat
        .as_ref()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    let runs = date_runs_of(&cat.photos, group_by);
    let result: Vec<serde_json::Value> = runs
        .iter()
        .map(|r| {
            serde_json::json!({
                "label": r.label,
                "start": r.start,
                "end": r.end,
                "photo_ids": r.photo_ids,
            })
        })
        .collect();
    Ok(serde_json::json!(result).to_string())
}

/// List all stacks.
/// Output JSON: [{id, photo_ids: [...], collapsed}]
pub fn catalog_list_stacks(_payload: &str) -> Result<String, String> {
    let cat = catalog();
    let cat = cat
        .as_ref()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    let result: Vec<serde_json::Value> = cat
        .stacks()
        .iter()
        .map(|s| {
            serde_json::json!({
                "id": s.id,
                "photo_ids": s.photo_ids,
                "collapsed": s.collapsed,
            })
        })
        .collect();
    Ok(serde_json::json!(result).to_string())
}

/// List all albums.
/// Output JSON: [{id, name, parent, is_folder, photo_ids: [...]}]
pub fn catalog_list_albums(_payload: &str) -> Result<String, String> {
    let cat = catalog();
    let cat = cat
        .as_ref()
        .ok_or_else(|| "catalog not initialized".to_string())?;
    let result: Vec<serde_json::Value> = cat
        .albums()
        .iter()
        .map(|a| {
            serde_json::json!({
                "id": a.id,
                "name": a.name,
                "parent": a.parent,
                "is_folder": a.is_folder,
                "photo_ids": a.photo_ids,
            })
        })
        .collect();
    Ok(serde_json::json!(result).to_string())
}
