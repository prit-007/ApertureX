//! Catalogue storage — CatalogStore trait with FsStore and MemStore (Phase 27).

use crate::catalog::model::LibraryCatalog;

/// Storage backend for the catalogue.
pub trait CatalogStore {
    /// Load a catalogue, or return None if none exists.
    fn load(&self) -> Result<Option<LibraryCatalog>, String>;
    /// Save a catalogue atomically (temp + rename).
    fn save(&self, cat: &LibraryCatalog) -> Result<(), String>;
}

/// In-memory store for tests.
#[derive(Debug, Clone, Default)]
pub struct MemStore {
    data: Option<LibraryCatalog>,
}

impl MemStore {
    pub fn new() -> Self {
        Self { data: None }
    }
}

impl CatalogStore for MemStore {
    fn load(&self) -> Result<Option<LibraryCatalog>, String> {
        Ok(self.data.clone())
    }

    fn save(&self, _cat: &LibraryCatalog) -> Result<(), String> {
        // MemStore can't actually mutate itself through &self; this is a stub
        Ok(())
    }
}

/// Filesystem store with atomic writes (temp + rename).
pub struct FsStore {
    path: std::path::PathBuf,
}

impl FsStore {
    pub fn new(path: std::path::PathBuf) -> Self {
        Self { path }
    }
}

impl CatalogStore for FsStore {
    fn load(&self) -> Result<Option<LibraryCatalog>, String> {
        if !self.path.exists() {
            return Ok(None);
        }
        let data = std::fs::read(&self.path).map_err(|e| e.to_string())?;
        let cat: LibraryCatalog = serde_json::from_slice(&data).map_err(|e| e.to_string())?;
        Ok(Some(cat))
    }

    fn save(&self, cat: &LibraryCatalog) -> Result<(), String> {
        let tmp = self.path.with_extension("tmp");
        let data = serde_json::to_string_pretty(cat).map_err(|e| e.to_string())?;
        std::fs::write(&tmp, data).map_err(|e| e.to_string())?;
        std::fs::rename(&tmp, &self.path).map_err(|e| e.to_string())?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mem_store_load_none_when_empty() {
        let store = MemStore::new();
        let result = store.load().unwrap();
        assert!(result.is_none());
    }

    #[test]
    fn fs_store_atomic_write_survives_reopen() {
        let dir = std::env::temp_dir();
        let path = dir.join(format!(
            "aperturex_catalog_test_{}.json",
            std::process::id()
        ));

        // Clean up any leftover
        let _ = std::fs::remove_file(&path);

        let store = FsStore::new(path.clone());
        let mut cat = LibraryCatalog::new();
        let pid = cat.add_photo(crate::catalog::model::CatalogPhoto {
            id: 0,
            file_name: "test.jpg".to_string(),
            file_path: "/test.jpg".to_string(),
            media_kind: crate::catalog::model::MediaKind::Photo,
            width: 100,
            height: 100,
            captured: None,
            rating: crate::catalog::model::Rating::new(3),
            flag: crate::catalog::model::Flag::Picked,
            label: Some(crate::catalog::model::ColorLabel::Red),
            keywords: vec!["vacation".to_string()],
            place: Some("Paris".to_string()),
            people: vec!["Alice".to_string()],
            stack_id: None,
            source: crate::catalog::model::Source::Imported,
            copyright_status: crate::catalog::model::CopyrightStatus::Unknown,
            is_edited: true,
        });

        store.save(&cat).unwrap();

        // Reopen
        let loaded = store.load().unwrap().unwrap();
        assert_eq!(loaded.photo(pid).unwrap().rating.stars(), 3);
        assert_eq!(
            loaded.photo(pid).unwrap().label,
            Some(crate::catalog::model::ColorLabel::Red)
        );
        assert_eq!(loaded.photo(pid).unwrap().place, Some("Paris".to_string()));
        assert!(loaded.photo(pid).unwrap().is_edited);

        // Clean up
        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_file(path.with_extension("tmp"));
    }

    #[test]
    fn fs_store_load_none_when_file_missing() {
        let path = std::env::temp_dir().join("nonexistent_catalog_test.json");
        let _ = std::fs::remove_file(&path);
        let store = FsStore::new(path);
        let result = store.load().unwrap();
        assert!(result.is_none());
    }
}
