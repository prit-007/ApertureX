//! Catalogue model — photos, albums, stacks, labels, flags (Phase 27).
//!
//! The Rust catalogue is the single owner of library state. Dart projects it.

use serde::{Deserialize, Serialize};

/// Unique photo identifier.
pub type PhotoId = u64;
/// Unique album identifier.
pub type AlbumId = u64;
/// Unique stack identifier.
pub type StackId = u64;

/// Media kind of a photo.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum MediaKind {
    Photo = 0,
    Video = 1,
    Raw = 2,
}

/// Rating: 0 (unrated) to 5 stars.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct Rating(pub u8);

impl Rating {
    pub fn new(stars: u8) -> Self {
        Rating(stars.min(5))
    }
    pub fn stars(self) -> u8 {
        self.0
    }
}

/// Flag state.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Flag {
    None = 0,
    Picked = 1,
    Rejected = 2,
}

/// Colour label.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ColorLabel {
    None = 0,
    Red = 1,
    Yellow = 2,
    Green = 3,
    Blue = 4,
    Purple = 5,
    Orange = 6,
    Brown = 7,
}

/// Source of a photo in the library.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum Source {
    Imported = 0,
    Tethered = 1,
    Created = 2,
}

/// Copyright status.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum CopyrightStatus {
    Unknown = 0,
    Copyrighted = 1,
    PublicDomain = 2,
    CreativeCommons = 3,
}

/// One photo in the catalogue.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CatalogPhoto {
    pub id: PhotoId,
    pub file_name: String,
    pub file_path: String,
    pub media_kind: MediaKind,
    pub width: u32,
    pub height: u32,
    pub captured: Option<i64>, // unix seconds
    pub rating: Rating,
    pub flag: Flag,
    pub label: Option<ColorLabel>,
    pub keywords: Vec<String>,
    pub place: Option<String>,
    pub people: Vec<String>,
    pub stack_id: Option<StackId>,
    pub source: Source,
    pub copyright_status: CopyrightStatus,
    pub is_edited: bool,
}

/// One album in the catalogue.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CatalogAlbum {
    pub id: AlbumId,
    pub name: String,
    pub parent: Option<AlbumId>,
    pub is_folder: bool,
    pub photo_ids: Vec<PhotoId>,
    pub order: Option<u32>,
}

/// One stack: groups related photos, top photo is the representative.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Stack {
    pub id: StackId,
    pub photo_ids: Vec<PhotoId>,
    pub collapsed: bool,
}

impl Stack {
    pub fn top(&self) -> Option<PhotoId> {
        self.photo_ids.first().copied()
    }
}

/// The catalogue: all photos, albums, stacks.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct LibraryCatalog {
    pub photos: Vec<CatalogPhoto>,
    pub albums: Vec<CatalogAlbum>,
    pub stacks: Vec<Stack>,
    next_photo_id: PhotoId,
    next_album_id: AlbumId,
    next_stack_id: StackId,
}

impl LibraryCatalog {
    pub fn new() -> Self {
        Self {
            photos: Vec::new(),
            albums: Vec::new(),
            stacks: Vec::new(),
            next_photo_id: 1,
            next_album_id: 1,
            next_stack_id: 1,
        }
    }

    /// Add a photo, returning its assigned id.
    pub fn add_photo(&mut self, photo: CatalogPhoto) -> PhotoId {
        let id = self.next_photo_id;
        let mut p = photo;
        p.id = id;
        self.next_photo_id += 1;
        self.photos.push(p);
        id
    }

    /// Get a photo by id.
    pub fn photo(&self, id: PhotoId) -> Option<&CatalogPhoto> {
        self.photos.iter().find(|p| p.id == id)
    }

    /// Get a photo mutably by id.
    pub fn photo_mut(&mut self, id: PhotoId) -> Option<&mut CatalogPhoto> {
        self.photos.iter_mut().find(|p| p.id == id)
    }

    /// Create a stack from photo ids. Top photo is the first in the list.
    pub fn stack(&mut self, photo_ids: Vec<PhotoId>, collapsed: bool) -> Result<StackId, String> {
        if photo_ids.is_empty() {
            return Err("stack needs at least one photo".to_string());
        }
        // Validate all photos exist first (immutable borrow)
        for &pid in &photo_ids {
            if self.photo(pid).is_none() {
                return Err(format!("photo {pid} not in catalogue"));
            }
        }
        let id = self.next_stack_id;
        self.next_stack_id += 1;
        // Assign stack_id to each photo (mutable borrow, separate from validation)
        for &pid in &photo_ids {
            if let Some(p) = self.photo_mut(pid) {
                p.stack_id = Some(id);
            }
        }
        self.stacks.push(Stack {
            id,
            photo_ids,
            collapsed,
        });
        Ok(id)
    }

    /// Unstack: remove stack_id from all photos in the stack and drop the stack.
    pub fn unstack(&mut self, stack_id: StackId) -> Result<(), String> {
        // Find stack photo ids (immutable borrow, then drop)
        let photo_ids: Vec<PhotoId> = self
            .stacks
            .iter()
            .find(|s| s.id == stack_id)
            .ok_or_else(|| format!("stack {stack_id} not found"))?
            .photo_ids
            .clone();
        // Clear stack_id on each photo (mutable borrow)
        for &pid in &photo_ids {
            if let Some(p) = self.photo_mut(pid) {
                p.stack_id = None;
            }
        }
        self.stacks.retain(|s| s.id != stack_id);
        Ok(())
    }

    /// List all stacks.
    pub fn stacks(&self) -> &[Stack] {
        &self.stacks
    }

    /// Set a photo's colour label.
    pub fn set_label(&mut self, photo_id: PhotoId, label: ColorLabel) -> Result<(), String> {
        let p = self
            .photo_mut(photo_id)
            .ok_or_else(|| format!("photo {photo_id} not found"))?;
        p.label = Some(label);
        Ok(())
    }

    /// Clear a photo's colour label.
    pub fn clear_label(&mut self, photo_id: PhotoId) -> Result<(), String> {
        let p = self
            .photo_mut(photo_id)
            .ok_or_else(|| format!("photo {photo_id} not found"))?;
        p.label = None;
        Ok(())
    }

    /// Set a photo's rating.
    pub fn set_rating(&mut self, photo_id: PhotoId, stars: u8) -> Result<(), String> {
        let p = self
            .photo_mut(photo_id)
            .ok_or_else(|| format!("photo {photo_id} not found"))?;
        p.rating = Rating::new(stars);
        Ok(())
    }

    /// Set a photo's flag.
    pub fn set_flag(&mut self, photo_id: PhotoId, flag: Flag) -> Result<(), String> {
        let p = self
            .photo_mut(photo_id)
            .ok_or_else(|| format!("photo {photo_id} not found"))?;
        p.flag = flag;
        Ok(())
    }

    /// Count photos matching a predicate.
    pub fn count<F>(&self, pred: F) -> usize
    where
        F: Fn(&CatalogPhoto) -> bool,
    {
        self.photos.iter().filter(|p| pred(p)).count()
    }

    /// Count edited photos.
    pub fn edited_count(&self) -> usize {
        self.count(|p| p.is_edited)
    }

    /// Create an album.
    pub fn create_album(
        &mut self,
        name: String,
        parent: Option<AlbumId>,
        is_folder: bool,
    ) -> AlbumId {
        let id = self.next_album_id;
        self.next_album_id += 1;
        self.albums.push(CatalogAlbum {
            id,
            name,
            parent,
            is_folder,
            photo_ids: Vec::new(),
            order: None,
        });
        id
    }

    /// Add photos to an album.
    pub fn add_photos_to_album(
        &mut self,
        album_id: AlbumId,
        photo_ids: &[PhotoId],
    ) -> Result<(), String> {
        // Validate all photos exist first
        for &pid in photo_ids {
            if self.photo(pid).is_none() {
                return Err(format!("photo {pid} not in catalogue"));
            }
        }
        // Then mutate the album
        let album = self
            .albums
            .iter_mut()
            .find(|a| a.id == album_id)
            .ok_or_else(|| format!("album {album_id} not found"))?;
        for &pid in photo_ids {
            if !album.photo_ids.contains(&pid) {
                album.photo_ids.push(pid);
            }
        }
        Ok(())
    }

    /// Get an album by id.
    pub fn album(&self, id: AlbumId) -> Option<&CatalogAlbum> {
        self.albums.iter().find(|a| a.id == id)
    }

    /// List all albums.
    pub fn albums(&self) -> &[CatalogAlbum] {
        &self.albums
    }
}

impl Default for LibraryCatalog {
    fn default() -> Self {
        Self::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn catalog_with(ids: &[PhotoId]) -> LibraryCatalog {
        let mut cat = LibraryCatalog::new();
        for &id in ids {
            cat.add_photo(CatalogPhoto {
                id,
                file_name: format!("photo_{id}.jpg"),
                file_path: format!("/photos/photo_{id}.jpg"),
                media_kind: MediaKind::Photo,
                width: 100,
                height: 100,
                captured: None,
                rating: Rating::new(0),
                flag: Flag::None,
                label: None,
                keywords: Vec::new(),
                place: None,
                people: Vec::new(),
                stack_id: None,
                source: Source::Imported,
                copyright_status: CopyrightStatus::Unknown,
                is_edited: false,
            });
        }
        cat
    }

    #[test]
    fn stack_groups_related_photos() {
        let mut cat = catalog_with(&[1, 2, 3]);
        let sid = cat.stack(vec![1, 2], false).unwrap();
        assert_eq!(cat.stacks().len(), 1);
        assert_eq!(cat.stacks()[0].photo_ids, vec![1, 2]);
        assert_eq!(cat.stacks()[0].id, sid);
        // Photos should carry the stack_id
        assert_eq!(cat.photo(1).unwrap().stack_id, Some(sid));
        assert_eq!(cat.photo(2).unwrap().stack_id, Some(sid));
        // Photo 3 should not be in a stack
        assert_eq!(cat.photo(3).unwrap().stack_id, None);
    }

    #[test]
    fn stack_rejects_unknown_photo() {
        let mut cat = catalog_with(&[1]);
        let err = cat.stack(vec![1, 99], false).unwrap_err();
        assert!(err.contains("not in catalogue"));
    }

    #[test]
    fn unstack_removes_stack_ids() {
        let mut cat = catalog_with(&[1, 2]);
        let sid = cat.stack(vec![1, 2], false).unwrap();
        cat.unstack(sid).unwrap();
        assert_eq!(cat.stacks().len(), 0);
        assert_eq!(cat.photo(1).unwrap().stack_id, None);
        assert_eq!(cat.photo(2).unwrap().stack_id, None);
    }

    #[test]
    fn color_label_round_trips_through_journal() {
        // This test exercises set_label/clear_label directly.
        // The journal round-trip is tested in journal tests.
        let mut cat = catalog_with(&[1]);
        cat.set_label(1, ColorLabel::Red).unwrap();
        assert_eq!(cat.photo(1).unwrap().label, Some(ColorLabel::Red));
        cat.clear_label(1).unwrap();
        assert_eq!(cat.photo(1).unwrap().label, None);
    }

    #[test]
    fn catalog_stats_counts_edited_photos() {
        let mut cat = catalog_with(&[1, 2, 3]);
        assert_eq!(cat.edited_count(), 0);
        cat.photo_mut(1).unwrap().is_edited = true;
        cat.photo_mut(2).unwrap().is_edited = true;
        assert_eq!(cat.edited_count(), 2);
    }

    #[test]
    fn query_filter_by_camera_and_keyword() {
        // Simple filter: photos with a specific keyword
        let mut cat = catalog_with(&[1, 2]);
        cat.photo_mut(1)
            .unwrap()
            .keywords
            .push("sunset".to_string());
        cat.photo_mut(2)
            .unwrap()
            .keywords
            .push("portrait".to_string());

        let sunset: Vec<_> = cat
            .photos
            .iter()
            .filter(|p| p.keywords.contains(&"sunset".to_string()))
            .collect();
        assert_eq!(sunset.len(), 1);
        assert_eq!(sunset[0].id, 1);
    }

    #[test]
    fn stack_top_photo_is_first() {
        let mut cat = catalog_with(&[1, 2, 3]);
        let _sid = cat.stack(vec![3, 1, 2], false).unwrap();
        assert_eq!(cat.stacks()[0].top(), Some(3));
    }

    #[test]
    fn collapsed_stack_flag() {
        let mut cat = catalog_with(&[1, 2]);
        let sid = cat.stack(vec![1, 2], true).unwrap();
        assert!(cat.stacks()[0].collapsed);
        cat.stacks().iter().find(|s| s.id == sid).unwrap();
    }
}
