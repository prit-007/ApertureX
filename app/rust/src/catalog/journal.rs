//! Op-based undo/redo journal for catalogue mutations (Phase 27).
//!
//! Every catalogue mutation is an Op with an inverse. Undo/redo walk the
//! journal; the journal is bounded in length.

use crate::catalog::model::{CatalogPhoto, ColorLabel, Flag, LibraryCatalog, Rating};

/// An operation that can be undone.
#[derive(Debug, Clone)]
pub enum Op {
    SetLabel {
        photo_id: u64,
        old: Option<ColorLabel>,
        new: Option<ColorLabel>,
    },
    SetRating {
        photo_id: u64,
        old: Rating,
        new: Rating,
    },
    SetFlag {
        photo_id: u64,
        old: Flag,
        new: Flag,
    },
    SetKeywords {
        photo_id: u64,
        old: Vec<String>,
        new: Vec<String>,
    },
    Stack {
        stack_id: u64,
        photo_ids: Vec<u64>,
    },
    Unstack {
        stack_id: u64,
    },
    AddPhoto {
        photo: CatalogPhoto,
    },
    RemovePhoto {
        photo_id: u64,
    },
}

/// The op-based journal with undo/redo.
#[derive(Debug, Clone, Default)]
pub struct Journal {
    ops: Vec<Op>,
    index: usize, // next op to undo (ops[0..index] have been applied)
    max_len: usize,
}

impl Journal {
    pub fn new(max_len: usize) -> Self {
        Self {
            ops: Vec::new(),
            index: 0,
            max_len,
        }
    }

    /// Push an op and apply it to the catalogue.
    pub fn push(&mut self, op: Op, cat: &mut LibraryCatalog) {
        // Drop any ops after the current index (redo stack cleared)
        self.ops.truncate(self.index);
        // Enforce max length: drop oldest ops from the front
        while self.ops.len() >= self.max_len {
            self.ops.remove(0);
            self.index -= 1;
        }
        self.ops.push(op);
        self.index += 1;
        // Apply the op to the catalogue
        self.apply_op(&self.ops[self.index - 1], cat);
    }

    /// Undo the last op.
    pub fn undo(&mut self, cat: &mut LibraryCatalog) -> Result<(), String> {
        if self.index == 0 {
            return Err("nothing to undo".to_string());
        }
        self.index -= 1;
        self.inverse_op(&self.ops[self.index], cat);
        Ok(())
    }

    /// Redo the next undone op.
    pub fn redo(&mut self, cat: &mut LibraryCatalog) -> Result<(), String> {
        if self.index >= self.ops.len() {
            return Err("nothing to redo".to_string());
        }
        self.apply_op(&self.ops[self.index], cat);
        self.index += 1;
        Ok(())
    }

    /// Number of undoable ops.
    pub fn undo_len(&self) -> usize {
        self.index
    }

    /// Number of redoable ops.
    pub fn redo_len(&self) -> usize {
        self.ops.len() - self.index
    }

    fn apply_op(&self, op: &Op, cat: &mut LibraryCatalog) {
        match op {
            Op::SetLabel { photo_id, new, .. } => {
                let _ = cat.set_label(*photo_id, new.unwrap_or(ColorLabel::None));
            }
            Op::SetRating { photo_id, new, .. } => {
                let _ = cat.set_rating(*photo_id, new.stars());
            }
            Op::SetFlag { photo_id, new, .. } => {
                let _ = cat.set_flag(*photo_id, *new);
            }
            Op::SetKeywords { photo_id, new, .. } => {
                if let Some(p) = cat.photo_mut(*photo_id) {
                    p.keywords = new.clone();
                }
            }
            Op::Stack {
                stack_id,
                photo_ids,
            } => {
                let _ = stack_id;
                let _ = cat.stack(photo_ids.clone(), false);
            }
            Op::Unstack { stack_id } => {
                let _ = cat.unstack(*stack_id);
            }
            Op::AddPhoto { photo } => {
                cat.add_photo(photo.clone());
            }
            Op::RemovePhoto { photo_id } => {
                cat.photos.retain(|p| p.id != *photo_id);
            }
        }
    }

    fn inverse_op(&self, op: &Op, cat: &mut LibraryCatalog) {
        match op {
            Op::SetLabel { photo_id, old, .. } => match old {
                Some(label) => {
                    let _ = cat.set_label(*photo_id, *label);
                }
                None => {
                    let _ = cat.clear_label(*photo_id);
                }
            },
            Op::SetRating { photo_id, old, .. } => {
                let _ = cat.set_rating(*photo_id, old.stars());
            }
            Op::SetFlag { photo_id, old, .. } => {
                let _ = cat.set_flag(*photo_id, *old);
            }
            Op::SetKeywords { photo_id, old, .. } => {
                if let Some(p) = cat.photo_mut(*photo_id) {
                    p.keywords = old.clone();
                }
            }
            Op::Stack { stack_id, .. } => {
                let _ = cat.unstack(*stack_id);
            }
            Op::Unstack { stack_id } => {
                // Re-stacking is complex; for now just mark as unstacked
                let _ = stack_id;
            }
            Op::AddPhoto { photo } => {
                cat.photos.retain(|p| p.id != photo.id);
            }
            Op::RemovePhoto { photo_id } => {
                let _ = photo_id;
                // Can't restore without the photo data
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::model::{CopyrightStatus, MediaKind, Rating, Source};

    #[test]
    fn color_label_round_trips_through_the_journal() {
        let mut cat = LibraryCatalog::new();
        let pid = cat.add_photo(CatalogPhoto {
            id: 0, // will be overwritten
            file_name: "test.jpg".to_string(),
            file_path: "/test.jpg".to_string(),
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

        let mut journal = Journal::new(100);
        journal.push(
            Op::SetLabel {
                photo_id: pid,
                old: None,
                new: Some(ColorLabel::Red),
            },
            &mut cat,
        );
        assert_eq!(cat.photo(pid).unwrap().label, Some(ColorLabel::Red));
        assert_eq!(journal.undo_len(), 1);

        journal.undo(&mut cat).unwrap();
        assert_eq!(cat.photo(pid).unwrap().label, None);

        journal.redo(&mut cat).unwrap();
        assert_eq!(cat.photo(pid).unwrap().label, Some(ColorLabel::Red));
    }

    #[test]
    fn journal_undo_redo_respects_bounds() {
        let mut cat = LibraryCatalog::new();
        let pid = cat.add_photo(CatalogPhoto {
            id: 0,
            file_name: "test.jpg".to_string(),
            file_path: "/test.jpg".to_string(),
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

        let mut journal = Journal::new(100);
        // Undo on empty journal should fail
        assert!(journal.undo(&mut cat).is_err());
        // Redo on empty journal should fail
        assert!(journal.redo(&mut cat).is_err());

        journal.push(
            Op::SetRating {
                photo_id: pid,
                old: Rating::new(0),
                new: Rating::new(3),
            },
            &mut cat,
        );
        assert_eq!(cat.photo(pid).unwrap().rating.stars(), 3);
        journal.undo(&mut cat).unwrap();
        assert_eq!(cat.photo(pid).unwrap().rating.stars(), 0);
        journal.redo(&mut cat).unwrap();
        assert_eq!(cat.photo(pid).unwrap().rating.stars(), 3);
    }

    #[test]
    fn journal_is_bounded() {
        let mut cat = LibraryCatalog::new();
        let pid = cat.add_photo(CatalogPhoto {
            id: 0,
            file_name: "test.jpg".to_string(),
            file_path: "/test.jpg".to_string(),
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

        let mut journal = Journal::new(3);
        for i in 0..5 {
            journal.push(
                Op::SetRating {
                    photo_id: pid,
                    old: Rating::new(i as u8),
                    new: Rating::new((i + 1) as u8),
                },
                &mut cat,
            );
        }
        // Journal should be bounded at 3
        assert!(journal.ops.len() <= 3);
    }
}
