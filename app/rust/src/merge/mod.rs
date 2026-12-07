//! HDR Merge and Panorama — real reconstruction and stitching (Phase 25).
//!
//! Replaces placeholder algorithms with proper feature-based alignment,
//! saturation-aware deghosting, exposure-weighted HDR merging, and
//! multi-band panorama blending.

pub mod features;
pub mod flow;
pub mod hdr;
pub mod pano;
pub mod ransac;
