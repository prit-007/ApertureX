//! Noise reduction — pluggable denoiser contract (Phase 26).
//!
//! Every denoiser (builtin classical, CPU BM3D, ONNX neural) is described by
//! a `DenoiserManifest` and executed through the same tiled runner. Denoise
//! results are cached as LCDN products keyed by content + settings hash.

pub mod bm3d;
pub mod classical;
pub mod manifest;
pub mod product;
pub mod registry;
pub mod tile_runner;

pub use classical::{
    ai_denoise_twin_blend, apply_chroma_nr, apply_luminance_nr, blemish_detection, dust_detection,
    joint_colour_nr, joint_colour_nr_for_version, nr_radius, speck_brake, DetectedSpot, FaceBox,
};
pub use manifest::{DenoiserManifest, Domain, Gain, InputSpec, Licence, OutputSpec};
pub use registry::DenoiserRegistry;
pub use tile_runner::{blend_tile, protect_clipped, tile_count, tile_weight, tile_weight_sum};
