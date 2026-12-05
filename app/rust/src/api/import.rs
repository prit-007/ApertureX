//! Import and library management APIs (Phase 8, LightCraft parity).

use crate::api::engine::EngineError;
use crate::session::{lock_catalog, CatalogAlbum, CatalogPhoto};
use std::path::Path;

#[cfg(test)]
#[path = "import_test.rs"]
mod import_test;

#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ImportReport {
    pub imported: Vec<u64>,
    pub duplicates: u32,
    pub existing: Vec<u64>,
    pub failed: Vec<String>,
}

/// Imports absolute file paths into the library catalog with SHA-256 duplicate detection.
pub fn import_photos(
    paths: Vec<String>,
    move_files: bool,
    import_duplicates: bool,
) -> Result<ImportReport, EngineError> {
    for p in &paths {
        if !Path::new(p).is_absolute() {
            return Err(EngineError::Library(format!(
                "import path must be absolute, not `{p}`"
            )));
        }
    }

    let mut report = ImportReport::default();
    let mut cat = lock_catalog();

    for p in paths {
        let bytes = match std::fs::read(&p) {
            Ok(b) => b,
            Err(e) => {
                report.failed.push(format!("{p}: {e}"));
                continue;
            }
        };
        let hash = crate::sha256::sha256_hex(&bytes);
        if !import_duplicates {
            if let Some(existing) = cat
                .photos
                .iter()
                .find(|ph| !ph.deleted && ph.content_hash == hash)
            {
                report.duplicates += 1;
                report.existing.push(existing.id);
                continue;
            }
        }

        let path_obj = Path::new(&p);
        let file_name = path_obj
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("unknown")
            .to_string();
        let ext = path_obj
            .extension()
            .and_then(|e| e.to_str())
            .unwrap_or("")
            .to_ascii_lowercase();
        let raw = matches!(
            ext.as_str(),
            "dng" | "cr2" | "cr3" | "nef" | "arw" | "raf" | "orf" | "rw2" | "pef" | "srw"
        );
        let (width, height) = crate::decode::dimensions(&bytes)
            .map(|(w, h)| (w as u32, h as u32))
            .unwrap_or((0, 0));
        let aspect = if height > 0 {
            width as f32 / height as f32
        } else {
            1.0
        };

        let id = cat.next_photo_id;
        cat.next_photo_id += 1;
        cat.photos.push(CatalogPhoto {
            id,
            path: p,
            content_hash: hash,
            file_name,
            format: if ext.is_empty() {
                "unknown".into()
            } else {
                ext
            },
            raw,
            width,
            height,
            captured: String::new(),
            rating: 0,
            flag: 0,
            title: String::new(),
            caption: String::new(),
            keywords: Vec::new(),
            copyright: String::new(),
            camera: String::new(),
            lens: String::new(),
            aspect,
            imported: String::new(),
            modified: false,
            deleted: false,
            owned_by_library: move_files,
        });
        report.imported.push(id);
    }

    Ok(report)
}

pub fn rate_photo(id: u64, rating: u8) -> Result<(), EngineError> {
    let mut cat = lock_catalog();
    let photo = cat
        .photos
        .iter_mut()
        .find(|p| p.id == id && !p.deleted)
        .ok_or(EngineError::NoPhoto(id))?;
    photo.rating = rating.min(5);
    Ok(())
}

pub fn flag_photo(id: u64, flag: i8) -> Result<(), EngineError> {
    let mut cat = lock_catalog();
    let photo = cat
        .photos
        .iter_mut()
        .find(|p| p.id == id && !p.deleted)
        .ok_or(EngineError::NoPhoto(id))?;
    photo.flag = flag.clamp(-1, 1);
    Ok(())
}

pub fn set_photo_meta(
    id: u64,
    title: String,
    caption: String,
    keywords: Vec<String>,
    copyright: String,
) -> Result<(), EngineError> {
    let mut cat = lock_catalog();
    let photo = cat
        .photos
        .iter_mut()
        .find(|p| p.id == id && !p.deleted)
        .ok_or(EngineError::NoPhoto(id))?;
    photo.title = title;
    photo.caption = caption;
    photo.keywords = keywords;
    photo.copyright = copyright;
    Ok(())
}

pub fn create_album(name: String) -> u64 {
    let mut cat = lock_catalog();
    let id = cat.next_album_id;
    cat.next_album_id += 1;
    cat.albums.push(CatalogAlbum {
        id,
        name,
        photo_ids: Vec::new(),
    });
    id
}

pub fn add_photos_to_album(album_id: u64, photo_ids: Vec<u64>) -> Result<(), EngineError> {
    let mut cat = lock_catalog();
    let album = cat
        .albums
        .iter_mut()
        .find(|a| a.id == album_id)
        .ok_or_else(|| EngineError::Library(format!("unknown album {album_id}")))?;
    for pid in photo_ids {
        if !album.photo_ids.contains(&pid) {
            album.photo_ids.push(pid);
        }
    }
    Ok(())
}

pub fn remove_photos_from_album(album_id: u64, photo_ids: Vec<u64>) -> Result<(), EngineError> {
    let mut cat = lock_catalog();
    let album = cat
        .albums
        .iter_mut()
        .find(|a| a.id == album_id)
        .ok_or_else(|| EngineError::Library(format!("unknown album {album_id}")))?;
    album.photo_ids.retain(|id| !photo_ids.contains(id));
    Ok(())
}

pub fn add_keyword(id: u64, keyword: String) -> Result<(), EngineError> {
    let mut cat = lock_catalog();
    let photo = cat
        .photos
        .iter_mut()
        .find(|p| p.id == id && !p.deleted)
        .ok_or(EngineError::NoPhoto(id))?;
    if !photo.keywords.contains(&keyword) {
        photo.keywords.push(keyword);
    }
    Ok(())
}

pub fn remove_keyword(id: u64, keyword: String) -> Result<(), EngineError> {
    let mut cat = lock_catalog();
    let photo = cat
        .photos
        .iter_mut()
        .find(|p| p.id == id && !p.deleted)
        .ok_or(EngineError::NoPhoto(id))?;
    photo.keywords.retain(|k| k != &keyword);
    Ok(())
}

pub fn discard_photo(id: u64) -> Result<(), EngineError> {
    let mut cat = lock_catalog();
    let photo = cat
        .photos
        .iter_mut()
        .find(|p| p.id == id)
        .ok_or(EngineError::NoPhoto(id))?;
    photo.deleted = true;
    Ok(())
}

pub fn delete_permanently(ids: Vec<u64>) -> Result<(), EngineError> {
    let mut cat = lock_catalog();
    let to_remove: Vec<String> = cat
        .photos
        .iter()
        .filter(|p| ids.contains(&p.id) && p.owned_by_library)
        .map(|p| p.path.clone())
        .collect();
    cat.photos.retain(|p| !ids.contains(&p.id));
    for album in &mut cat.albums {
        album.photo_ids.retain(|pid| !ids.contains(pid));
    }
    drop(cat);
    for path in to_remove {
        let _ = std::fs::remove_file(path);
    }
    Ok(())
}
