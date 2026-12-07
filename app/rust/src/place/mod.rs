//! Place Awareness — offline reverse geocoding and GPX tagging (Phase 24).
//!
//! The geocoder is fully offline: a GeoNames city dump is imported once by the
//! user, indexed in a spatial grid, and queried locally; no coordinate ever
//! leaves the device. GPX tracks are parsed and matched to photos by capture
//! time, producing per-photo place tags.

pub mod geocode;
pub mod gpx;
