//! Catalogue library — single owner of photo/library state (Phase 27).

pub mod journal;
pub mod model;
pub mod query;
pub mod store;

pub use model::{
    CatalogAlbum, CatalogPhoto, ColorLabel, CopyrightStatus, Flag, LibraryCatalog, MediaKind,
    Rating, Source, Stack,
};
