//! Rust-resident preview buffers (issue #37 spike A, engine half).
//!
//! The preview pipeline used to ship the full RGBA frame across the bridge
//! four times per bake (`applyGeometry` → `applySpatial` → `applyMasks` →
//! `histogramGraded`: 3 uploads + 3 downloads, then a 4th upload for the
//! histogram). With the SSE codec every crossing is a byte-by-byte
//! serialisation plus a decode-side copy, so a 1.3 MP proxy cost ~50 MB of
//! bridge traffic per slider release.
//!
//! This module keeps the decoded proxy **resident in Rust** behind an opaque
//! handle. [`run_base`] fuses geometry → spatial → masks into one call
//! (source never leaves Rust; only the final frame returns once), and
//! [`histogram_from_base`] bins from the cached base with **zero** pixel
//! transfers. Grade scrubbing was already LUT-only; this makes base edits
//! (crop/rotation/spatial/masks) a single round trip too.
//!
//! The FFI surface lives in [`crate::api::preview`]; this module holds the
//! store and pipeline so the bridge codegen never sees the private types.
//!
//! Concurrency: the store lock is only ever held for `Arc` cloning — never
//! across pixel math. The source and the cached base are `Arc`'d, so a
//! concurrent [`histogram_from_base`] never blocks behind a running
//! [`run_base`], and the common path allocates nothing per tick (the
//! pipeline works on borrowed slices via `Cow`; only engaged ops allocate).
//!
//! Scope: like the Dart `_baseKey` this mirrors, the CPU bake covers
//! flip/rotate/crop + spatial + masks only. Straighten/perspective/skew are
//! live-warped on the GPU with a `Matrix4` (issues #36/#52) — baking them
//! here too would double-apply the warp. Export bakes the full
//! `GeometrySpec` independently via `geometry_apply`, which shares
//! [`crop_opt`] with this module so the two paths cannot drift.
//!
//! Flutter `Texture` delivery (update-in-place, no return frame at all) is
//! spike B and needs device-side `TextureRegistry` plumbing — the handle
//! returned here is the seam it will plug into.

use rayon::prelude::*;
use std::borrow::Cow;
use std::collections::HashMap;
use std::ffi::c_void;
use std::sync::{Arc, LazyLock, Mutex, PoisonError};

use crate::api::color::{to_hsl24, ColorParams, CurveParams};
use crate::api::decode::RgbaImage;
use crate::api::mask::MaskLayer;
use crate::api::preview::PreviewBaseSpec;
use crate::blur::LensBlurParams;
use crate::color;
use crate::geometry;
use crate::histogram;
use crate::mask::{self, LocalAdjustment};
use crate::optics::{self, OpticsParams};
use crate::retouch::RetouchPatch;
use crate::spatial::{self, SpatialParams};

/// Preview images resident in Rust, keyed by the handle handed to Dart.
#[derive(Default)]
struct Store {
    next: u64,
    images: HashMap<u64, Resident>,
    /// Join handles for background depth-prewarm threads, joined on close
    /// so no thread touches a resident after it is removed from the store.
    prewarm_handles: HashMap<u64, std::thread::JoinHandle<()>>,
}

/// A depth plane stored alongside a resident preview. Values are `[0,1]`
/// with lower = closer, matching [`crate::blur`].
#[derive(Clone, Debug)]
pub(crate) struct DepthMap {
    pub(crate) data: Arc<[f32]>,
    pub(crate) width: usize,
    pub(crate) height: usize,
}

/// Key capturing all input stages preceding the blur stage (geometry, optics, retouch, blur, depth)
#[derive(Clone, PartialEq, Debug)]
pub struct BlurStageKey {
    pub turns: u32,
    pub flip_h: bool,
    pub flip_v: bool,
    pub crop_l: f32,
    pub crop_t: f32,
    pub crop_r: f32,
    pub crop_b: f32,
    pub vertical: f32,
    pub horizontal: f32,
    pub aspect: f32,
    pub scale: f32,
    pub offset_x: f32,
    pub offset_y: f32,
    pub optics: OpticsParams,
    pub blur: LensBlurParams,
    pub patches: Vec<RetouchPatch>,
    pub depth_ptr: usize,
    pub depth_len: usize,
}

/// Cached intermediate buffer after geometry, optics, retouch, and lens blur
#[derive(Clone)]
pub struct BlurStageCache {
    pub key: BlurStageKey,
    pub buf: Arc<Vec<u8>>,
    pub width: u32,
    pub height: u32,
    pub focus_mask: Option<Arc<Vec<f32>>>,
}

/// A window of the full output, in its pixels: what a zoomed view needs,
/// rendered without materializing or caching the whole frame in `resident.base`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PixelWindow {
    pub x: usize,
    pub y: usize,
    pub w: usize,
    pub h: usize,
}

impl PixelWindow {
    /// Clamps this window inside a `full_w × full_h` frame: at least one pixel, wholly inside.
    pub fn clamped(self, full_w: usize, full_h: usize) -> PixelWindow {
        let (fw, fh) = (full_w.max(1), full_h.max(1));
        let x = self.x.min(fw - 1);
        let y = self.y.min(fh - 1);
        PixelWindow {
            x,
            y,
            w: self.w.clamp(1, fw - x),
            h: self.h.clamp(1, fh - y),
        }
    }
}

/// Prepared intermediate planes for [`StageCache`], keyed by `(src_ptr, geo)`.
#[derive(Clone)]
pub struct Prepared {
    pub img: Arc<Vec<u8>>,
    pub width: u32,
    pub height: u32,
    pub log_l: Option<Arc<Vec<f32>>>,
    pub base: Option<Arc<Vec<f32>>>,
    pub clarity_blur: Option<Arc<Vec<f32>>>,
    pub texture_blur: Option<Arc<Vec<f32>>>,
    pub sharpen_blur: Option<Arc<Vec<f32>>>,
    pub dark: Option<Arc<Vec<f32>>>,
    pub chroma_blur: Option<Arc<Vec<f32>>>,
    pub px_per_long: f64,
}

#[derive(Clone)]
pub struct CacheEntry {
    pub src_ptr: usize,
    pub geo: u64,
    pub prepared: Prepared,
}

/// Intermediate results of recent renders of one view, reused across slider drags.
///
/// Mirrors LightCraft's `StageCache` (capacity 2 by default) so draft-size and
/// full-size renders or geometry/spatial stages stay warm without re-baking.
pub struct StageCache {
    entries: Mutex<Vec<CacheEntry>>,
    capacity: usize,
}

impl Default for StageCache {
    fn default() -> Self {
        Self::new(2)
    }
}

impl StageCache {
    pub fn new(capacity: usize) -> Self {
        Self {
            entries: Mutex::new(Vec::new()),
            capacity: capacity.max(1),
        }
    }

    pub fn clear(&self) {
        self.entries
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .clear();
    }

    pub fn len(&self) -> usize {
        self.entries
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .len()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    pub fn get(&self, src_ptr: usize, geo: u64) -> Option<CacheEntry> {
        self.entries
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .iter()
            .find(|e| e.src_ptr == src_ptr && e.geo == geo)
            .cloned()
    }

    pub fn put(&self, entry: CacheEntry) {
        let mut guard = self.entries.lock().unwrap_or_else(PoisonError::into_inner);
        guard.retain(|e| !(e.src_ptr == entry.src_ptr && e.geo == entry.geo));
        guard.push(entry);
        while guard.len() > self.capacity {
            guard.remove(0);
        }
    }

    /// Bytes of the intermediate buffers held, counting each unique `Arc` allocation once.
    pub fn bytes(&self) -> usize {
        let mut seen: Vec<usize> = Vec::new();
        let mut total = 0usize;
        let mut add = |ptr: usize, byte_len: usize| {
            if !seen.contains(&ptr) {
                seen.push(ptr);
                total += byte_len;
            }
        };
        let guard = self.entries.lock().unwrap_or_else(PoisonError::into_inner);
        for e in guard.iter() {
            let p = &e.prepared;
            add(Arc::as_ptr(&p.img) as usize, p.img.len());
            for buf in [
                &p.log_l,
                &p.base,
                &p.clarity_blur,
                &p.texture_blur,
                &p.sharpen_blur,
                &p.dark,
                &p.chroma_blur,
            ]
            .into_iter()
            .flatten()
            {
                add(
                    Arc::as_ptr(buf) as usize,
                    buf.len() * std::mem::size_of::<f32>(),
                );
            }
        }
        total
    }
}

/// Hash of the base stage inputs (geometry, optics, spatial, retouch, masks)
/// for [`StageCache`] lookup.
pub fn plan_geo_hash(
    spec: &PreviewBaseSpec,
    src_w: u32,
    src_h: u32,
    patches_len: usize,
    layers_len: usize,
) -> u64 {
    use std::hash::{Hash, Hasher};
    let mut h = std::collections::hash_map::DefaultHasher::new();
    src_w.hash(&mut h);
    src_h.hash(&mut h);
    spec.flip_h.hash(&mut h);
    spec.flip_v.hash(&mut h);
    spec.turns.hash(&mut h);
    spec.crop_l.to_bits().hash(&mut h);
    spec.crop_t.to_bits().hash(&mut h);
    spec.crop_r.to_bits().hash(&mut h);
    spec.crop_b.to_bits().hash(&mut h);
    spec.vertical.to_bits().hash(&mut h);
    spec.horizontal.to_bits().hash(&mut h);
    spec.aspect.to_bits().hash(&mut h);
    spec.scale.to_bits().hash(&mut h);
    spec.offset_x.to_bits().hash(&mut h);
    spec.offset_y.to_bits().hash(&mut h);
    spec.shadows.to_bits().hash(&mut h);
    spec.highlights.to_bits().hash(&mut h);
    spec.clarity.to_bits().hash(&mut h);
    spec.texture.to_bits().hash(&mut h);
    spec.sharpen.to_bits().hash(&mut h);
    spec.sharpen_radius.to_bits().hash(&mut h);
    spec.sharpen_detail.to_bits().hash(&mut h);
    spec.sharpen_masking.to_bits().hash(&mut h);
    spec.output_sharpen_media.hash(&mut h);
    spec.output_sharpen.to_bits().hash(&mut h);
    spec.dehaze.to_bits().hash(&mut h);
    spec.denoise_luma.to_bits().hash(&mut h);
    spec.denoise_chroma.to_bits().hash(&mut h);
    spec.ai_denoise.to_bits().hash(&mut h);
    spec.vignette.to_bits().hash(&mut h);
    spec.vignette_midpoint.to_bits().hash(&mut h);
    spec.vignette_feather.to_bits().hash(&mut h);
    spec.vignette_roundness.to_bits().hash(&mut h);
    spec.vignette_highlights.to_bits().hash(&mut h);
    spec.grain.to_bits().hash(&mut h);
    spec.grain_size.to_bits().hash(&mut h);
    spec.grain_roughness.to_bits().hash(&mut h);
    spec.film_halation.to_bits().hash(&mut h);
    spec.film_halation_radius.to_bits().hash(&mut h);
    spec.film_halation_threshold.to_bits().hash(&mut h);
    spec.film_bloom.to_bits().hash(&mut h);
    spec.film_bloom_radius.to_bits().hash(&mut h);
    spec.film_bloom_threshold.to_bits().hash(&mut h);
    spec.film_dust.to_bits().hash(&mut h);
    spec.film_scratches.to_bits().hash(&mut h);
    spec.shader_lab_preset.hash(&mut h);
    spec.shader_param1.to_bits().hash(&mut h);
    spec.shader_param2.to_bits().hash(&mut h);
    spec.shader_param3.to_bits().hash(&mut h);
    spec.remove_chromatic_aberration.hash(&mut h);
    spec.defringe_purple_amount.to_bits().hash(&mut h);
    spec.defringe_purple_hue_min.to_bits().hash(&mut h);
    spec.defringe_purple_hue_max.to_bits().hash(&mut h);
    spec.defringe_green_amount.to_bits().hash(&mut h);
    spec.defringe_green_hue_min.to_bits().hash(&mut h);
    spec.defringe_green_hue_max.to_bits().hash(&mut h);
    spec.profile_corrections.hash(&mut h);
    spec.profile_distortion.to_bits().hash(&mut h);
    spec.profile_vignetting.to_bits().hash(&mut h);
    spec.blur_enabled.hash(&mut h);
    spec.blur_amount.to_bits().hash(&mut h);
    spec.blur_focal_point.to_bits().hash(&mut h);
    spec.blur_focal_range.to_bits().hash(&mut h);
    spec.blur_bokeh_shape.hash(&mut h);
    spec.blur_bokeh_boost.to_bits().hash(&mut h);
    spec.blur_background_blur.hash(&mut h);
    spec.blur_sample_count.hash(&mut h);
    patches_len.hash(&mut h);
    layers_len.hash(&mut h);
    h.finish()
}

/// Per-handle double exposure overlay state shared between preview and export.
#[derive(Clone)]
pub struct DoubleExposureState {
    pub overlay_rgba: Arc<[u8]>,
    pub overlay_w: u32,
    pub overlay_h: u32,
    pub blend_mode: u32,
    pub opacity: f32,
    pub scale: f32,
    pub offset_x: f32,
    pub offset_y: f32,
}

struct Resident {
    /// Shared so [`run_base`] can borrow the pixels after dropping the
    /// store lock (cloning the `Arc` is a pointer copy, not an 8 MB memcpy).
    source: Arc<[u8]>,
    width: u32,
    height: u32,
    /// Last `run_base` output — the histogram bins from this, never from
    /// the raw source, so the drawer reflects geometry + spatial + masks.
    base: Option<Arc<RgbaImage>>,
    base_has_spatial_shadows: bool,
    base_has_spatial_highlights: bool,
    /// Cached depth map for lens blur subject protection. Values are in
    /// `[0.0, 1.0]` and lower = closer. Set via
    /// [`crate::api::preview::preview_set_depth_map`] or lazily estimated
    /// from the source by [`ensure_depth_map`].
    depth_map: Option<Arc<DepthMap>>,
    pub(crate) depth_field: Option<Arc<crate::depth::DepthField>>,
    pub(crate) blur_cache: Option<BlurStageCache>,
    pub(crate) stage_cache: StageCache,
    double_exposure: Option<DoubleExposureState>,
    /// Spike B: platform window backing a Flutter `Texture` (an
    /// `ANativeWindow*` on Android, as `usize`). 0 = unbound; unbound
    /// handles use the return-frame path instead.
    window: usize,
}

static STORE: LazyLock<Mutex<Store>> = LazyLock::new(|| Mutex::new(Store::default()));

#[cfg(test)]
#[path = "preview/stage_cache_test.rs"]
mod stage_cache_test;

#[cfg(test)]
#[path = "preview/cache_test.rs"]
mod cache_test;
static DEPTH_COMPUTE_LOCKS: LazyLock<Mutex<HashMap<u64, Arc<Mutex<()>>>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

fn lock_store() -> std::sync::MutexGuard<'static, Store> {
    // A panic inside one call must not brick every later call.
    STORE.lock().unwrap_or_else(PoisonError::into_inner)
}

fn enforce_memory_budget(store: &mut Store, keep_id: u64) {
    let budget_bytes =
        (crate::session::lock_session().memory_budget_mb as usize).saturating_mul(1024 * 1024);
    let active_id = crate::session::lock_session().active_photo;
    let total_bytes = |s: &Store| -> usize {
        s.images
            .values()
            .map(|r| {
                r.source.len() + r.base.as_ref().map_or(0, |b| b.rgba.len()) + r.stage_cache.bytes()
            })
            .sum()
    };
    while total_bytes(store) > budget_bytes && store.images.len() > 1 {
        let victim = store
            .images
            .keys()
            .copied()
            .filter(|&k| k != keep_id && Some(k) != active_id)
            .min();
        if let Some(v) = victim {
            store.images.remove(&v);
        } else {
            break;
        }
    }
}

/// Immediately enforces the current session memory budget on the resident store.
pub fn enforce_budget_now() {
    let mut store = lock_store();
    enforce_memory_budget(&mut store, 0);
}

/// Applies red-eye correction spots to the resident preview source for [handle]
/// and invalidates its cached base so the next render reflects the change.
pub fn apply_redeye_to_resident(
    handle: u64,
    spots: &[crate::advanced::RedEyeSpot],
) -> Result<usize, String> {
    if spots.is_empty() {
        return Ok(0);
    }
    let mut store = lock_store();
    let resident = store
        .images
        .get_mut(&handle)
        .ok_or_else(|| format!("unknown preview handle {handle}"))?;
    let updated = crate::advanced::apply_redeye(
        &resident.source,
        resident.width as usize,
        resident.height as usize,
        spots,
    );
    resident.source = Arc::from(updated.into_boxed_slice());
    resident.base = None;
    resident.stage_cache.clear();
    Ok(spots.len())
}

/// Returns `(used_bytes, budget_bytes, resident_count)` for the resident preview store.
pub fn memory_stats() -> (usize, usize, usize) {
    let store = lock_store();
    let used: usize = store
        .images
        .values()
        .map(|r| {
            r.source.len() + r.base.as_ref().map_or(0, |b| b.rgba.len()) + r.stage_cache.bytes()
        })
        .sum();
    let budget =
        (crate::session::lock_session().memory_budget_mb as usize).saturating_mul(1024 * 1024);
    (used, budget, store.images.len())
}

/// Uploads decoded RGBA pixels into the resident store; returns a handle.
///
/// `Arc::from(Vec)` reuses the FFI-delivered allocation, so this is O(1).
pub fn open(rgba: Vec<u8>, width: u32, height: u32) -> u64 {
    let mut store = lock_store();
    let id = store.next;
    store.next += 1;
    store.images.insert(
        id,
        Resident {
            source: Arc::from(rgba),
            width,
            height,
            base: None,
            base_has_spatial_shadows: false,
            base_has_spatial_highlights: false,
            depth_map: None,
            depth_field: None,
            blur_cache: None,
            stage_cache: StageCache::default(),
            double_exposure: None,
            window: 0,
        },
    );
    enforce_memory_budget(&mut store, id);
    drop(store);

    // Async resident depth pre-warming: kick off depth estimation on a background worker thread
    // so that by the time the user toggles Lens Blur or drags a slider, the resident depth map
    // is already resident in memory and the first scrub never stalls.
    let handle_join = std::thread::Builder::new()
        .name(format!("depth-prewarm-{id}"))
        .spawn(move || {
            let _ = ensure_depth_map(id);
        });
    if let Ok(join) = handle_join {
        let mut store = lock_store();
        store.prewarm_handles.insert(id, join);
    }

    id
}

pub fn get_source_rgba(handle: u64) -> Result<RgbaImage, String> {
    let store = lock_store();
    let resident = store
        .images
        .get(&handle)
        .ok_or_else(|| format!("unknown preview handle {handle}"))?;

    Ok(RgbaImage {
        width: resident.width,
        height: resident.height,
        rgba: resident.source.to_vec(),
    })
}

pub type ResidentSource = (Arc<[u8]>, u32, u32, Option<Vec<f32>>);

/// Retrieves a clone of the resident source Arc, dimensions, and cached depth map for [handle].
pub fn get_source_shared(handle: u64) -> Result<ResidentSource, String> {
    let store = lock_store();
    let resident = store
        .images
        .get(&handle)
        .ok_or_else(|| format!("unknown preview handle {handle}"))?;
    let depth = resident.depth_map.as_ref().map(|d| d.data.to_vec());
    Ok((
        Arc::clone(&resident.source),
        resident.width,
        resident.height,
        depth,
    ))
}

/// Retrieves or estimates the cached depth map for [handle] and maps it through the export geometry
/// to [out_w] x [out_h], avoiding redundant ML inference during export (P4).
pub fn get_transformed_depth_map_for_export(
    handle: u64,
    spec: &crate::api::export::ExportSpec,
    out_w: usize,
    out_h: usize,
) -> Option<Vec<f32>> {
    let depth_arc = ensure_depth_map(handle).ok()?;
    let preview_spec = PreviewBaseSpec {
        flip_h: spec.flip_h,
        flip_v: spec.flip_v,
        turns: spec.turns,
        crop_l: spec.crop_l,
        crop_t: spec.crop_t,
        crop_r: spec.crop_r,
        crop_b: spec.crop_b,
        ..Default::default()
    };
    let store = lock_store();
    let resident = store.images.get(&handle)?;
    let src_w = resident.width as usize;
    let src_h = resident.height as usize;
    Some(transform_depth_map(
        &depth_arc,
        &preview_spec,
        src_w,
        src_h,
        out_w,
        out_h,
    ))
}

/// Opens a decoded frame as a resident proxy, downscaling to [max_dim].
fn open_decoded(rgba: Vec<u8>, width: usize, height: usize, max_dim: u32) -> u64 {
    if max_dim > 0 && width.max(height) > max_dim as usize {
        let (downscaled, nw, nh) =
            crate::geometry::downscale(&rgba, width, height, max_dim as usize);
        open(downscaled, nw as u32, nh as u32)
    } else {
        open(rgba, width as u32, height as u32)
    }
}

/// Decodes a JPEG (or camera RAW format) into a resident proxy.
pub fn open_jpeg(jpeg_bytes: Vec<u8>, max_dim: u32) -> Result<u64, String> {
    if let Ok(decoded) = crate::decode::decode_rgba(&jpeg_bytes) {
        let handle = open_decoded(decoded.rgba, decoded.width, decoded.height, max_dim);
        if let Some((depth_u8, dw, dh)) = crate::exif::extract_embedded_depth(&jpeg_bytes) {
            let _ = set_embedded_depth(handle, depth_u8, dw as u32, dh as u32);
        }
        return Ok(handle);
    }

    // Fallback 1: a standalone embedded JPEG preview in a RAW container
    // (CR2, NEF, ARW).
    //
    // The embedded bytes are decoded directly instead of re-entering this
    // function. Re-entering it is unbounded: a container whose embedded
    // streams are *not* standalone JPEGs (a tiled DNG, for instance) yields
    // bytes that still fail to decode, which would be extracted again and
    // again until the stack overflowed.
    if let Some(embedded) = crate::raw::extract_embedded_preview_jpeg(&jpeg_bytes) {
        if let Ok(mut decoded) = crate::decode::decode_rgba(&embedded) {
            if crate::exif::parse_orientation(&embedded).is_none() {
                if let Ok(meta) = crate::raw::metadata(&jpeg_bytes) {
                    let orient = match meta.orientation {
                        crate::raw::RawOrientation::HorizontalFlip => 2,
                        crate::raw::RawOrientation::Rotate180 => 3,
                        crate::raw::RawOrientation::VerticalFlip => 4,
                        crate::raw::RawOrientation::Transpose => 5,
                        crate::raw::RawOrientation::Rotate90 => 6,
                        crate::raw::RawOrientation::Transverse => 7,
                        crate::raw::RawOrientation::Rotate270 => 8,
                        _ => 1,
                    };
                    if orient > 1 {
                        decoded = crate::decode::apply_exif_orientation(decoded, orient);
                    }
                }
            }
            let handle = open_decoded(decoded.rgba, decoded.width, decoded.height, max_dim);
            if let Some((depth_u8, dw, dh)) = crate::exif::extract_embedded_depth(&embedded) {
                let _ = set_embedded_depth(handle, depth_u8, dw as u32, dh as u32);
            }
            return Ok(handle);
        }
    }

    // Fallback 2: decode as camera RAW (DNG, CR2, NEF, ARW, etc.)
    if let Ok(decoded) = crate::api::raw::decode_raw_rgba(jpeg_bytes) {
        return Ok(open_decoded(
            decoded.rgba,
            decoded.width as usize,
            decoded.height as usize,
            max_dim,
        ));
    }

    Err("Failed to decode image as JPEG or RAW".to_string())
}

/// Drops the resident image for [handle]. Unknown handles are ignored so
/// double-close from Dart teardown is safe.
pub fn close(handle: u64) {
    let window = {
        let mut store = lock_store();
        store.images.remove(&handle).map(|r| r.window)
    };
    // Join the background depth-prewarm thread so it cannot touch the
    // resident after it has been removed from the store.
    // Drop the store lock before joining — ensure_depth_map needs it.
    let join_handle = {
        let mut store = lock_store();
        store.prewarm_handles.remove(&handle)
    };
    if let Some(join) = join_handle {
        let _ = join.join();
    }
    {
        let mut locks = DEPTH_COMPUTE_LOCKS
            .lock()
            .unwrap_or_else(PoisonError::into_inner);
        locks.remove(&handle);
    }
    // Release outside the lock — ANativeWindow_release may block on the compositor.
    if let Some(w) = window.filter(|w| *w != 0) {
        anative_window::release(w);
    }
}

/// Stores a depth map for [handle]. The map must contain one `f32` per
/// source pixel (width * height) in `[0.0, 1.0]` where lower = closer.
/// [confidence] is the depth-map reliability score in `[0.0, 1.0]`.
pub fn set_depth_map(handle: u64, depth_map: Vec<f32>, confidence: f32) -> Result<(), String> {
    let (width, height) = {
        let store = lock_store();
        let resident = store
            .images
            .get(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        (resident.width as usize, resident.height as usize)
    };
    let expected = width * height;
    if depth_map.len() != expected {
        return Err(format!(
            "depth map has {} values, expected {expected} for {width}x{height}",
            depth_map.len()
        ));
    }
    if depth_map.iter().any(|v| !v.is_finite()) {
        return Err("depth map contains non-finite values".into());
    }

    let mut store = lock_store();
    let resident = store
        .images
        .get_mut(&handle)
        .ok_or_else(|| format!("unknown preview handle {handle}"))?;
    resident.depth_map = Some(Arc::new(DepthMap {
        data: depth_map.clone().into(),
        width,
        height,
    }));
    resident.depth_field = Some(Arc::new(crate::depth::DepthField::new(
        depth_map,
        width as u32,
        height as u32,
        confidence.clamp(0.0, 1.0),
        crate::depth::DepthSource::Approximate,
        None,
        0,
    )));
    Ok(())
}

/// Returns the stored depth map, lazily computing the in-tree heuristic depth
/// from the resident source when no model-supplied map has been set.
pub(crate) fn ensure_depth_map(handle: u64) -> Result<Arc<DepthMap>, String> {
    // 1. Fast path: depth already computed in resident store
    {
        let store = lock_store();
        let resident = store
            .images
            .get(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        if let Some(depth) = &resident.depth_map {
            return Ok(Arc::clone(depth));
        }
    }

    // 2. Synchronize per-handle so concurrent callers (e.g. background prewarm and live scrub)
    // do not duplicate depth estimation or stall the engine.
    let compute_lock = {
        let mut locks = DEPTH_COMPUTE_LOCKS
            .lock()
            .unwrap_or_else(PoisonError::into_inner);
        locks
            .entry(handle)
            .or_insert_with(|| Arc::new(Mutex::new(())))
            .clone()
    };

    let _guard = compute_lock.lock().unwrap_or_else(PoisonError::into_inner);

    // 3. Double-checked locking: check if another thread finished while we waited for the lock
    {
        let store = lock_store();
        let resident = store
            .images
            .get(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        if let Some(depth) = &resident.depth_map {
            return Ok(Arc::clone(depth));
        }
    }

    let (source, width, height) = {
        let store = lock_store();
        let resident = store
            .images
            .get(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        (
            Arc::clone(&resident.source),
            resident.width as usize,
            resident.height as usize,
        )
    };

    let (target_w, target_h) = depth_target_dims(width, height);

    // Priority 1: Check embedded container depth metadata (JPEG GDepth, Apple disparity)
    // before running compute-heavy neural inference.
    if let Some((depth_u8, dw, dh)) = crate::exif::extract_embedded_depth(&source) {
        let f32_depth: Vec<f32> = depth_u8.iter().map(|&b| 1.0 - (b as f32 / 255.0)).collect();
        let resized = crate::ml::resize_mask(&f32_depth, dw, dh, target_w, target_h);
        let field = Arc::new(crate::depth::DepthField::new(
            resized.clone(),
            target_w as u32,
            target_h as u32,
            0.95,
            crate::depth::DepthSource::EmbeddedGDepth,
            None,
            0,
        ));
        let computed = Arc::new(DepthMap {
            data: resized.into(),
            width: target_w,
            height: target_h,
        });

        let mut store = lock_store();
        if let Some(resident) = store.images.get_mut(&handle) {
            resident.depth_map = Some(Arc::clone(&computed));
            resident.depth_field = Some(field);
        }
        return Ok(computed);
    }

    let data = crate::ml::estimate_depth_map(&source, width, height, target_w, target_h)?;
    let confidence =
        crate::api::blur::depth_confidence(source.to_vec(), width as u32, height as u32)
            .unwrap_or(0.85);
    let field = Arc::new(crate::depth::DepthField::new(
        data.clone(),
        target_w as u32,
        target_h as u32,
        confidence,
        crate::depth::DepthSource::Neural,
        None,
        0,
    ));
    let computed = Arc::new(DepthMap {
        data: data.into(),
        width: target_w,
        height: target_h,
    });

    let mut store = lock_store();
    let resident = store
        .images
        .get_mut(&handle)
        .ok_or_else(|| format!("unknown preview handle {handle}"))?;
    if let Some(existing) = &resident.depth_map {
        return Ok(Arc::clone(existing));
    }
    resident.depth_map = Some(Arc::clone(&computed));
    resident.depth_field = Some(field);
    Ok(computed)
}

/// Retrieves the resident canonical [`DepthField`] for [handle] if available.
pub fn get_resident_depth_field(handle: u64) -> Option<Arc<crate::depth::DepthField>> {
    let store = lock_store();
    store
        .images
        .get(&handle)
        .and_then(|r| r.depth_field.clone())
}

/// Attaches a double-exposure overlay to resident image `handle`.
#[allow(clippy::too_many_arguments)]
pub fn set_double_exposure(
    handle: u64,
    overlay_rgba: Vec<u8>,
    overlay_w: u32,
    overlay_h: u32,
    blend_mode: u32,
    opacity: f32,
    scale: f32,
    offset_x: f32,
    offset_y: f32,
) -> Result<(), String> {
    crate::validate::validate_rgba(&overlay_rgba, overlay_w, overlay_h)?;
    let mut store = lock_store();
    let resident = store
        .images
        .get_mut(&handle)
        .ok_or_else(|| format!("unknown preview handle {handle}"))?;
    resident.double_exposure = Some(DoubleExposureState {
        overlay_rgba: Arc::from(overlay_rgba),
        overlay_w,
        overlay_h,
        blend_mode,
        opacity,
        scale,
        offset_x,
        offset_y,
    });
    Ok(())
}

/// Clears any double-exposure overlay from resident image `handle`.
pub fn clear_double_exposure(handle: u64) {
    let mut store = lock_store();
    if let Some(resident) = store.images.get_mut(&handle) {
        resident.double_exposure = None;
    }
}

/// Returns a cloned handle to the double-exposure overlay state, if any.
pub fn get_double_exposure(handle: u64) -> Option<DoubleExposureState> {
    let store = lock_store();
    store
        .images
        .get(&handle)
        .and_then(|r| r.double_exposure.clone())
}

/// Returns the precomputed depth map if already cached, without blocking.
pub fn get_cached_depth(handle: u64) -> Option<Vec<f32>> {
    let store = lock_store();
    store
        .images
        .get(&handle)
        .and_then(|r| r.depth_map.as_ref().map(|d| d.data.to_vec()))
}

/// Asynchronously kicks off depth precomputation in the background for [handle].
pub fn precompute_depth_async(handle: u64) {
    let _ = std::thread::Builder::new()
        .name(format!("depth-prewarm-{handle}"))
        .spawn(move || {
            let _ = ensure_depth_map(handle);
        });
}

/// Computes or retrieves the cached depth map for [handle] from the resident source.
pub fn estimate_resident_depth(handle: u64) -> Result<Vec<f32>, String> {
    let depth_map = ensure_depth_map(handle)?;
    Ok(depth_map.data.to_vec())
}

fn depth_target_dims(width: usize, height: usize) -> (usize, usize) {
    const MAX_DEPTH_DIM: usize = 1024;
    let longest = width.max(height);
    if longest <= MAX_DEPTH_DIM || longest == 0 {
        return (width.max(1), height.max(1));
    }
    let scale = MAX_DEPTH_DIM as f32 / longest as f32;
    (
        ((width as f32 * scale).round() as usize).max(1),
        ((height as f32 * scale).round() as usize).max(1),
    )
}

/// Maps a source-frame depth map through the shared geometry pipeline
/// (flip, rotate, crop, resize) to match the baked preview frame.
fn transform_depth_map(
    depth: &DepthMap,
    spec: &PreviewBaseSpec,
    src_w: usize,
    src_h: usize,
    out_w: usize,
    out_h: usize,
) -> Vec<f32> {
    let resized_source_depth = if depth.width != src_w || depth.height != src_h {
        crate::ml::resize_mask(&depth.data, depth.width, depth.height, src_w, src_h)
    } else {
        depth.data.to_vec()
    };
    let geom_spec = geometry::GeometrySpec {
        flip_h: spec.flip_h,
        flip_v: spec.flip_v,
        turns: spec.turns,
        crop_l: spec.crop_l,
        crop_t: spec.crop_t,
        crop_r: spec.crop_r,
        crop_b: spec.crop_b,
        vertical: spec.vertical,
        horizontal: spec.horizontal,
        aspect: spec.aspect,
        scale: spec.scale,
        offset_x: spec.offset_x,
        offset_y: spec.offset_y,
        ..Default::default()
    };
    geometry::transform_plane(
        &resized_source_depth,
        src_w,
        src_h,
        &geom_spec,
        out_w,
        out_h,
    )
}

/// Converts a JPEG GDepth plane (near = 255) into the preview depth convention
/// (lower = closer), resizing it to the resident source dimensions.
pub(crate) fn gdepth_to_preview_depth(
    depth: &[u8],
    width: usize,
    height: usize,
    target_width: usize,
    target_height: usize,
) -> Result<Vec<f32>, String> {
    if width == 0 || height == 0 || depth.len() != width * height {
        return Err(format!(
            "embedded depth has {} samples, expected {} for {width}x{height}",
            depth.len(),
            width * height
        ));
    }
    let converted: Vec<f32> = depth.iter().map(|&v| 1.0 - f32::from(v) / 255.0).collect();
    if width == target_width && height == target_height {
        return Ok(converted);
    }
    let resized = crate::ml::resize_mask(&converted, width, height, target_width, target_height);
    if resized.is_empty() {
        return Err("failed to resize embedded depth".into());
    }
    Ok(resized)
}

/// Stores an embedded GDepth plane for [handle], converting it into the
/// preview's lower-is-closer convention and resizing it to the source proxy.
pub fn set_embedded_depth(
    handle: u64,
    depth: Vec<u8>,
    width: u32,
    height: u32,
) -> Result<(), String> {
    let mut store = lock_store();
    let resident = store
        .images
        .get_mut(&handle)
        .ok_or_else(|| format!("unknown preview handle {handle}"))?;
    let data = gdepth_to_preview_depth(
        &depth,
        width as usize,
        height as usize,
        resident.width as usize,
        resident.height as usize,
    )?;
    resident.depth_map = Some(Arc::new(DepthMap {
        data: data.clone().into(),
        width: resident.width as usize,
        height: resident.height as usize,
    }));
    resident.depth_field = Some(Arc::new(crate::depth::DepthField::new(
        data,
        resident.width,
        resident.height,
        1.0,
        crate::depth::DepthSource::EmbeddedGDepth,
        None,
        0,
    )));
    Ok(())
}

/// Binds a platform window (spike B) to [handle]: `render` will write its
/// frames there instead of returning them across the bridge.
///
/// [window_ptr] is an `ANativeWindow*` obtained by the platform via
/// `ANativeWindow_fromSurface` (Android only — other targets always error,
/// and Dart falls back to the return-frame path).
pub fn bind_window(handle: u64, window_ptr: i64) -> Result<(), String> {
    if window_ptr == 0 {
        return Err("preview_bind_window: null window pointer".into());
    }
    let previous = {
        let mut store = lock_store();
        let resident = store
            .images
            .get_mut(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        std::mem::replace(&mut resident.window, window_ptr as usize)
    };
    if previous != 0 {
        anative_window::release(previous);
    }
    Ok(())
}

/// Fused base (+ optional grade) baked straight into the bound platform
/// window — **zero pixels cross the bridge** (spike B). The pre-grade frame
/// is still cached for [`histogram_from_base`], so the histogram keeps its
/// spike-A semantics.
///
/// Errors when no window is bound; Dart catches that and uses the
/// return-frame path ([`run_base`]) instead.
#[allow(clippy::too_many_arguments)]
pub fn render(
    handle: u64,
    spec: &PreviewBaseSpec,
    layers: &[MaskLayer],
    patches: &[RetouchPatch],
    params: &ColorParams,
    curves: &CurveParams,
    hsl: &[f32],
    base_changed: bool,
) -> Result<(u32, u32), String> {
    // 1. Borrow source + window under the lock; drop it before any math.
    let (source, src_w, src_h, window) = {
        let store = lock_store();
        let resident = store
            .images
            .get(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        if resident.window == 0 {
            return Err(format!(
                "preview handle {handle} has no bound texture; \
                 use preview_base (return-frame path) or bind a window first"
            ));
        }
        (
            Arc::clone(&resident.source),
            resident.width,
            resident.height,
            resident.window,
        )
    };

    // 2. Resolve the cache when this is a grade-only tick.
    let cached = if base_changed {
        None
    } else {
        let store = lock_store();
        store.images.get(&handle).and_then(|r| r.base.clone())
    };

    // 3a. Neutral grade + cached base: write straight from the shared Arc —
    //     no copy, no bake.
    if let Some(base) = &cached {
        if grade_is_neutral(params, curves, hsl) && !crate::formula::has_active_formulas() {
            anative_window::write_rgba(window, &base.rgba, base.width, base.height)?;
            return Ok((base.width, base.height));
        }
    }

    // 3b. Otherwise own the frame: clone the cache, or bake + cache it.
    let mut frame = match cached {
        Some(base) => (*base).clone(),
        None => {
            let fb = bake_base(handle, &source, src_w, src_h, spec, layers, patches);
            cache_base(handle, &fb, spec.shadows, spec.highlights);
            fb
        }
    };

    // 4. Grade in place (skipped when neutral).
    if !grade_is_neutral(params, curves, hsl) {
        let mut p = params.to_core();
        // #160: Shadows & highlights are edge-aware spatial ops baked into the base;
        // zero them in the pointwise grade to prevent applying them twice.
        if spec.shadows != 0.0 {
            p.shadows = 0.0;
        }
        if spec.highlights != 0.0 {
            p.highlights = 0.0;
        }
        let set = curves.to_set();
        let hsl24 = to_hsl24(hsl);
        frame.rgba.par_chunks_exact_mut(4).for_each(|px| {
            let graded = color::grade_pixel_u8(px[0], px[1], px[2], p, Some(&set), &hsl24);
            px[0] = graded[0];
            px[1] = graded[1];
            px[2] = graded[2];
        });
    }
    crate::formula::apply_active_formulas(
        &mut frame.rgba,
        frame.width as usize,
        frame.height as usize,
    )?;

    // 5. Straight into the platform window.
    anative_window::write_rgba(window, &frame.rgba, frame.width, frame.height)?;

    Ok((frame.width, frame.height))
}

/// True when the grade contributes nothing, so [`render`] can skip it.
fn grade_is_neutral(params: &ColorParams, curves: &CurveParams, hsl: &[f32]) -> bool {
    params.is_neutral()
        && curves.master.is_empty()
        && curves.red.is_empty()
        && curves.green.is_empty()
        && curves.blue.is_empty()
        && hsl.iter().all(|v| *v == 0.0)
}

/// Fused base pipeline on the resident source: flip → rotate → normalized
/// crop → spatial pass → mask layers.
///
/// The store lock is taken only to `Arc::clone` the source (and again at the
/// end to cache the result); all pixel work runs on the caller's thread with
/// no lock held, so a concurrent [`histogram_from_base`] is never starved.
///
/// Returns the baked frame — Dart still needs one copy to build its
/// `ui.Image` until spike B's Texture delivery lands. Engaged ops allocate
/// their output as before; the fully-neutral path clones exactly once (for
/// the return value), never the per-stage clone storm of the old chain.
pub fn run_base(
    handle: u64,
    spec: &PreviewBaseSpec,
    layers: &[MaskLayer],
    patches: &[RetouchPatch],
) -> Result<RgbaImage, String> {
    // 1. Borrow the source under the lock; drop the lock before any math.
    let (source, src_w, src_h, cached) = {
        let store = lock_store();
        let resident = store
            .images
            .get(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        let src_ptr = Arc::as_ptr(&resident.source) as *const u8 as usize;
        let geo = plan_geo_hash(
            spec,
            resident.width,
            resident.height,
            patches.len(),
            layers.len(),
        );
        let hit = if patches.is_empty() && layers.is_empty() {
            resident.stage_cache.get(src_ptr, geo)
        } else {
            None
        };
        (
            Arc::clone(&resident.source),
            resident.width,
            resident.height,
            hit,
        )
    };

    // 2. Heavy math with no lock held (or reuse StageCache hit).
    let frame = if let Some(entry) = cached {
        RgbaImage {
            width: entry.prepared.width,
            height: entry.prepared.height,
            rgba: entry.prepared.img.as_ref().clone(),
        }
    } else {
        let baked = bake_base(handle, &source, src_w, src_h, spec, layers, patches);
        if patches.is_empty() && layers.is_empty() {
            let src_ptr = Arc::as_ptr(&source) as *const u8 as usize;
            let geo = plan_geo_hash(spec, src_w, src_h, 0, 0);
            let entry = CacheEntry {
                src_ptr,
                geo,
                prepared: Prepared {
                    img: Arc::new(baked.rgba.clone()),
                    width: baked.width,
                    height: baked.height,
                    log_l: None,
                    base: None,
                    clarity_blur: None,
                    texture_blur: None,
                    sharpen_blur: None,
                    dark: None,
                    chroma_blur: None,
                    px_per_long: baked.width.max(baked.height) as f64,
                },
            };
            let store = lock_store();
            if let Some(resident) = store.images.get(&handle) {
                resident.stage_cache.put(entry);
            }
        }
        baked
    };

    let mut frame = frame;
    if let Some(de) = get_double_exposure(handle) {
        let _ = crate::double_exposure::blend_transformed_overlay(
            &mut frame.rgba,
            frame.width,
            frame.height,
            &de.overlay_rgba,
            de.overlay_w,
            de.overlay_h,
            de.opacity,
            crate::double_exposure::BlendMode::from_index(de.blend_mode),
            de.scale,
            de.offset_x,
            de.offset_y,
        );
    }

    // 3. Re-lock only to cache an Arc of the result for the histogram.
    cache_base(handle, &frame, spec.shadows, spec.highlights);

    Ok(frame)
}

/// Renders only the visible [`PixelWindow`] of `(frame_w, frame_h)` without
/// caching into `resident.base` (mirroring LightCraft's `render_view_window`).
#[allow(clippy::too_many_arguments)]
pub fn render_window(
    handle: u64,
    spec: &PreviewBaseSpec,
    layers: &[MaskLayer],
    patches: &[RetouchPatch],
    frame_w: u32,
    frame_h: u32,
    x: u32,
    y: u32,
    w: u32,
    h: u32,
) -> Result<RgbaImage, String> {
    let (source, src_w, src_h) = {
        let store = lock_store();
        let resident = store
            .images
            .get(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        (
            Arc::clone(&resident.source),
            resident.width,
            resident.height,
        )
    };

    let fw = frame_w.max(1) as usize;
    let fh = frame_h.max(1) as usize;
    let win = PixelWindow {
        x: x as usize,
        y: y as usize,
        w: w.max(1) as usize,
        h: h.max(1) as usize,
    }
    .clamped(fw, fh);

    let baked = bake_base(handle, &source, src_w, src_h, spec, layers, patches);
    let (full_rgba, full_w, full_h) = if baked.width as usize != fw || baked.height as usize != fh {
        let target_max = fw.max(fh);
        if baked.width.max(baked.height) as usize > target_max {
            crate::geometry::downscale(
                &baked.rgba,
                baked.width as usize,
                baked.height as usize,
                target_max,
            )
        } else {
            (baked.rgba, baked.width as usize, baked.height as usize)
        }
    } else {
        (baked.rgba, baked.width as usize, baked.height as usize)
    };

    let win = win.clamped(full_w, full_h);
    let mut out = Vec::with_capacity(win.w * win.h * 4);
    for row in win.y..(win.y + win.h) {
        let start = (row * full_w + win.x) * 4;
        let end = start + win.w * 4;
        out.extend_from_slice(&full_rgba[start..end]);
    }

    Ok(RgbaImage {
        width: win.w as u32,
        height: win.h as u32,
        rgba: out,
    })
}

/// Returns the cached `base` if present, else the resident source downscaled
/// to `max_edge` (mirroring LightCraft's `render_quick_view`).
pub fn quick_view(handle: u64, max_edge: u32) -> Result<RgbaImage, String> {
    let (base_opt, source, src_w, src_h) = {
        let store = lock_store();
        let resident = store
            .images
            .get(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        (
            resident.base.as_ref().map(Arc::clone),
            Arc::clone(&resident.source),
            resident.width,
            resident.height,
        )
    };

    let limit = max_edge.max(1) as usize;
    if let Some(base) = base_opt {
        if base.width.max(base.height) as usize > limit {
            let (rgba, nw, nh) = crate::geometry::downscale(
                &base.rgba,
                base.width as usize,
                base.height as usize,
                limit,
            );
            return Ok(RgbaImage {
                width: nw as u32,
                height: nh as u32,
                rgba,
            });
        }
        return Ok(RgbaImage {
            width: base.width,
            height: base.height,
            rgba: base.rgba.clone(),
        });
    }

    if src_w.max(src_h) as usize > limit {
        let (rgba, nw, nh) =
            crate::geometry::downscale(&source, src_w as usize, src_h as usize, limit);
        Ok(RgbaImage {
            width: nw as u32,
            height: nh as u32,
            rgba,
        })
    } else {
        Ok(RgbaImage {
            width: src_w,
            height: src_h,
            rgba: source.to_vec(),
        })
    }
}

/// Fire-and-forget background render+cache of `handle` (mirroring LightCraft's `prefetch_view`).
pub fn prefetch(
    handle: u64,
    spec: PreviewBaseSpec,
    layers: Vec<MaskLayer>,
    patches: Vec<RetouchPatch>,
) -> Result<(), String> {
    {
        let store = lock_store();
        if !store.images.contains_key(&handle) {
            return Err(format!("unknown preview handle {handle}"));
        }
    }
    let _ = std::thread::Builder::new()
        .name(format!("preview-prefetch-{handle}"))
        .spawn(move || {
            let _ = run_base(handle, &spec, &layers, &patches);
        });
    Ok(())
}

/// The fused pipeline proper: flip → rotate → normalized crop → spatial →
/// masks, on borrowed slices (`Cow::Borrowed` until an op engages, so the
/// neutral path never copies the source). Shared by [`run_base`] and
/// [`render`] so the texture and return-frame paths cannot drift.
fn bake_base(
    handle: u64,
    source: &[u8],
    src_w: u32,
    src_h: u32,
    spec: &PreviewBaseSpec,
    layers: &[MaskLayer],
    patches: &[RetouchPatch],
) -> RgbaImage {
    let (mut buf, mut w, mut h): (Cow<'_, [u8]>, u32, u32) = (Cow::Borrowed(source), src_w, src_h);

    let spatial_params = SpatialParams {
        shadows: spec.shadows,
        highlights: spec.highlights,
        clarity: spec.clarity,
        texture: spec.texture,
        sharpen: spec.sharpen,
        sharpen_radius: spec.sharpen_radius,
        sharpen_detail: spec.sharpen_detail,
        sharpen_masking: spec.sharpen_masking,
        denoise_luma: spec.denoise_luma,
        denoise_chroma: spec.denoise_chroma,
        ai_denoise: spec.ai_denoise,
        dehaze: spec.dehaze,
        vignette: spec.vignette,
        vignette_midpoint: spec.vignette_midpoint,
        vignette_feather: spec.vignette_feather,
        vignette_roundness: spec.vignette_roundness,
        vignette_highlights: spec.vignette_highlights,
        grain: spec.grain,
        grain_size: spec.grain_size,
        grain_roughness: spec.grain_roughness,
        film_halation: spec.film_halation,
        film_halation_radius: spec.film_halation_radius,
        film_halation_threshold: spec.film_halation_threshold,
        film_bloom: spec.film_bloom,
        film_bloom_radius: spec.film_bloom_radius,
        film_bloom_threshold: spec.film_bloom_threshold,
        film_dust: spec.film_dust,
        film_scratches: spec.film_scratches,
        shader_lab_preset: spec.shader_lab_preset,
        shader_param1: spec.shader_param1,
        shader_param2: spec.shader_param2,
        shader_param3: spec.shader_param3,
        output_sharpen_media: spec.output_sharpen_media,
        output_sharpen: spec.output_sharpen,
    };
    let optics_params = OpticsParams {
        remove_chromatic_aberration: spec.remove_chromatic_aberration,
        defringe_purple_amount: spec.defringe_purple_amount,
        defringe_purple_hue_min: spec.defringe_purple_hue_min,
        defringe_purple_hue_max: spec.defringe_purple_hue_max,
        defringe_green_amount: spec.defringe_green_amount,
        defringe_green_hue_min: spec.defringe_green_hue_min,
        defringe_green_hue_max: spec.defringe_green_hue_max,
        profile_corrections: spec.profile_corrections,
        profile_distortion: spec.profile_distortion,
        profile_vignetting: spec.profile_vignetting,
    };
    let blur_params = spec.blur_params();
    let mut focus_mask_out: Option<Arc<Vec<f32>>> = None;

    if spec.vertical != 0.0
        || spec.horizontal != 0.0
        || spec.aspect != 0.0
        || (spec.scale - 1.0).abs() > f32::EPSILON
        || spec.offset_x != 0.0
        || spec.offset_y != 0.0
    {
        let hmat = crate::transform::manual(
            spec.vertical,
            spec.horizontal,
            0.0,
            spec.aspect,
            spec.scale,
            spec.offset_x,
            spec.offset_y,
        );
        buf = Cow::Owned(geometry::warp_homography_rgba(
            &buf, w as usize, h as usize, &hmat,
        ));
    }
    if !blur_params.is_neutral() {
        let (depth_ptr, depth_len) = {
            let store = lock_store();
            store
                .images
                .get(&handle)
                .and_then(|r| {
                    r.depth_map
                        .as_ref()
                        .map(|d| (Arc::as_ptr(d) as usize, d.data.len()))
                })
                .unwrap_or((0, 0))
        };
        let blur_key = BlurStageKey {
            turns: spec.turns,
            flip_h: spec.flip_h,
            flip_v: spec.flip_v,
            crop_l: spec.crop_l,
            crop_t: spec.crop_t,
            crop_r: spec.crop_r,
            crop_b: spec.crop_b,
            vertical: spec.vertical,
            horizontal: spec.horizontal,
            aspect: spec.aspect,
            scale: spec.scale,
            offset_x: spec.offset_x,
            offset_y: spec.offset_y,
            optics: optics_params,
            blur: blur_params,
            patches: patches.to_vec(),
            depth_ptr,
            depth_len,
        };

        let cached_stage = {
            let store = lock_store();
            store.images.get(&handle).and_then(|r| {
                if let Some(c) = &r.blur_cache {
                    if c.key == blur_key {
                        Some((Arc::clone(&c.buf), c.width, c.height, c.focus_mask.clone()))
                    } else {
                        None
                    }
                } else {
                    None
                }
            })
        };

        if let Some((cached_buf, cw, ch, cached_fm)) = cached_stage {
            buf = Cow::Owned((*cached_buf).clone());
            w = cw;
            h = ch;
            focus_mask_out = cached_fm;
        } else {
            if spec.flip_h {
                buf = Cow::Owned(geometry::flip_h(&buf, w as usize, h as usize));
            }
            if spec.flip_v {
                buf = Cow::Owned(geometry::flip_v(&buf, w as usize, h as usize));
            }
            if !spec.turns.is_multiple_of(4) {
                let (b, nw, nh) =
                    geometry::rotate_quarter(&buf, w as usize, h as usize, spec.turns);
                buf = Cow::Owned(b);
                w = nw as u32;
                h = nh as u32;
            }
            if let Some((b, cw, ch)) = crop_opt(
                &buf,
                w,
                h,
                spec.crop_l,
                spec.crop_t,
                spec.crop_r,
                spec.crop_b,
            ) {
                buf = Cow::Owned(b);
                w = cw;
                h = ch;
            }
            if !optics_params.is_neutral() {
                buf = Cow::Owned(optics::apply_optics(
                    &buf,
                    w as usize,
                    h as usize,
                    optics_params,
                ));
            }
            if !patches.is_empty() {
                let buf = buf.to_mut();
                for patch in patches {
                    crate::retouch::apply_patch(buf, w as usize, h as usize, patch);
                }
            }

            let depth_map = match ensure_depth_map(handle) {
                Ok(depth) => Some(transform_depth_map(
                    &depth,
                    spec,
                    src_w as usize,
                    src_h as usize,
                    w as usize,
                    h as usize,
                )),
                Err(err) => {
                    crate::api::logging::record_engine_error(
                        "Depth estimation failed; using synthetic depth",
                        &err,
                    );
                    None
                }
            };

            let focus_mask = depth_map.as_deref().map(|dm| {
                Arc::new(crate::blur::compute_focus_mask(
                    dm,
                    blur_params.focal_point,
                    blur_params.focal_range,
                    blur_params.amount,
                ))
            });
            focus_mask_out = focus_mask.clone();

            buf = Cow::Owned(crate::blur::apply_lens_blur(
                &buf,
                w as usize,
                h as usize,
                blur_params,
                depth_map.as_deref(),
            ));

            let mut store = lock_store();
            if let Some(r) = store.images.get_mut(&handle) {
                r.blur_cache = Some(BlurStageCache {
                    key: blur_key,
                    buf: Arc::new(buf.clone().into_owned()),
                    width: w,
                    height: h,
                    focus_mask,
                });
            }
        }
    } else {
        if spec.flip_h {
            buf = Cow::Owned(geometry::flip_h(&buf, w as usize, h as usize));
        }
        if spec.flip_v {
            buf = Cow::Owned(geometry::flip_v(&buf, w as usize, h as usize));
        }
        if !spec.turns.is_multiple_of(4) {
            let (b, nw, nh) = geometry::rotate_quarter(&buf, w as usize, h as usize, spec.turns);
            buf = Cow::Owned(b);
            w = nw as u32;
            h = nh as u32;
        }
        if let Some((b, cw, ch)) = crop_opt(
            &buf,
            w,
            h,
            spec.crop_l,
            spec.crop_t,
            spec.crop_r,
            spec.crop_b,
        ) {
            buf = Cow::Owned(b);
            w = cw;
            h = ch;
        }
        if !optics_params.is_neutral() {
            buf = Cow::Owned(optics::apply_optics(
                &buf,
                w as usize,
                h as usize,
                optics_params,
            ));
        }
        if !patches.is_empty() {
            let buf = buf.to_mut();
            for patch in patches {
                crate::retouch::apply_patch(buf, w as usize, h as usize, patch);
            }
        }
    }

    // apply_spatial clones on the neutral path — skip it entirely.
    if !spatial_params.is_neutral() {
        buf = Cow::Owned(spatial::apply_spatial_with_focus_mask(
            &buf,
            w as usize,
            h as usize,
            spatial_params,
            focus_mask_out.as_deref().map(|v| v.as_slice()),
        ));
    }

    if !layers.is_empty() {
        let core: Vec<LocalAdjustment> = layers.iter().map(MaskLayer::to_core).collect();
        buf = Cow::Owned(mask::apply_local(&buf, w as usize, h as usize, &core));
    }

    RgbaImage {
        width: w,
        height: h,
        rgba: buf.into_owned(),
    }
}

/// Stores an Arc of [frame] as the histogram source for [handle]. A missing
/// handle (closed mid-bake) is fine — the result is simply dropped.
fn cache_base(handle: u64, frame: &RgbaImage, shadows: f32, highlights: f32) {
    let mut store = lock_store();
    if let Some(resident) = store.images.get_mut(&handle) {
        resident.base = Some(Arc::new(RgbaImage {
            width: frame.width,
            height: frame.height,
            rgba: frame.rgba.clone(),
        }));
        resident.base_has_spatial_shadows = shadows != 0.0;
        resident.base_has_spatial_highlights = highlights != 0.0;
    }
}

/// Bins the **cached base** (after geometry/spatial/masks) through the
/// colour pipeline. No pixels cross the bridge — only params in, four
/// 256-bin `Vec<u32>` channels out. The base `Arc` is cloned and the lock
/// dropped before binning, so this runs concurrently with a later
/// [`run_base`] without waiting on it.
pub fn histogram_from_base(
    handle: u64,
    params: crate::api::color::ColorParams,
    sample_dim: u32,
    curves: &crate::api::color::CurveParams,
    hsl: &[f32],
) -> Result<histogram::Histogram, String> {
    let (base, has_shadows, has_highlights) = {
        let store = lock_store();
        let resident = store
            .images
            .get(&handle)
            .ok_or_else(|| format!("unknown preview handle {handle}"))?;
        let base = resident.base.as_ref().ok_or_else(|| {
            format!("preview handle {handle} has no base; call preview_base first")
        })?;
        (
            Arc::clone(base),
            resident.base_has_spatial_shadows,
            resident.base_has_spatial_highlights,
        )
    };

    let set = curves.to_set();
    let mut core_p = params.to_core();
    // #160: When base image already contains spatial shadows/highlights, zero them in the pointwise grade.
    if has_shadows {
        core_p.shadows = 0.0;
    }
    if has_highlights {
        core_p.highlights = 0.0;
    }
    Ok(histogram::histogram_graded(
        &base.rgba,
        base.width,
        base.height,
        core_p,
        sample_dim,
        Some(&set),
        &to_hsl24(hsl),
    ))
}

/// Normalized `[0,1]` crop shared by [`run_base`] and `geometry_apply`.
///
/// Returns `None` when the crop is the identity (or degenerate) so callers
/// keep their existing buffer instead of paying a full-frame copy.
pub fn crop_opt(
    buf: &[u8],
    w: u32,
    h: u32,
    crop_l: f32,
    crop_t: f32,
    crop_r: f32,
    crop_b: f32,
) -> Option<(Vec<u8>, u32, u32)> {
    geometry::crop_normalized(buf, w as usize, h as usize, crop_l, crop_t, crop_r, crop_b)
        .map(|(b, cw, ch)| (b, cw as u32, ch as u32))
}

// --- platform window (spike B) --------------------------------------------
//
// Flutter's `FragmentShader.setImageSampler` accepts only a `ui.Image`, never
// a `Texture` widget, so a texture-based preview must carry the **graded**
// frame — the grade is baked in Rust (LUT) before the write. This module owns
// the `ANativeWindow` write path (Android) and a stub for every other target
// (which simply errors, so Dart keeps the spike-A return-frame fallback).

/// Opaque NDK handle; only used behind a pointer.
#[repr(C)]
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub struct ANativeWindow {
    _private: [u8; 0],
}

/// NDK `ANativeWindow_Buffer` (android/window.h). Defined on every target so
/// the layout test below can run in host CI — a wrong offset here makes
/// `bits` read `height | stride << 32` and segfaults on the first frame.
#[repr(C)]
#[cfg_attr(not(target_os = "android"), allow(dead_code))]
pub struct ANativeWindowBuffer {
    pub width: i32,
    pub height: i32,
    pub stride: i32,
    pub format: i32,
    pub bits: *mut c_void,
    pub reserved: [u32; 6],
}

#[cfg(test)]
mod anative_window_buffer_layout {
    use super::ANativeWindowBuffer;
    use std::mem::{align_of, offset_of, size_of};

    #[test]
    fn matches_ndk_anative_window_buffer() {
        assert_eq!(size_of::<ANativeWindowBuffer>(), 48);
        assert_eq!(align_of::<ANativeWindowBuffer>(), 8);
        assert_eq!(offset_of!(ANativeWindowBuffer, width), 0);
        assert_eq!(offset_of!(ANativeWindowBuffer, height), 4);
        assert_eq!(offset_of!(ANativeWindowBuffer, stride), 8);
        assert_eq!(offset_of!(ANativeWindowBuffer, format), 12);
        assert_eq!(offset_of!(ANativeWindowBuffer, bits), 16);
    }
}

#[cfg(test)]
mod open_jpeg_tests {
    use super::*;
    use jpeg_encoder::Encoder;

    /// Encodes a solid-color RGB image to JPEG bytes.
    fn encode_jpeg_rgb(w: u16, h: u16, rgb: [u8; 3]) -> Vec<u8> {
        let mut pixels = Vec::with_capacity((w * h * 3) as usize);
        for _ in 0..(w as usize * h as usize) {
            pixels.extend_from_slice(&rgb);
        }
        let mut buf = Vec::new();
        let encoder = Encoder::new(&mut buf, 90);
        encoder
            .encode(&pixels, w, h, jpeg_encoder::ColorType::Rgb)
            .unwrap();
        buf
    }

    #[test]
    fn open_jpeg_decodes_into_resident_proxy() {
        let jpeg = encode_jpeg_rgb(2, 2, [128, 64, 32]);
        let h = open_jpeg(jpeg.clone(), 1440).unwrap();
        let src = get_source_rgba(h).unwrap();
        assert_eq!((src.width, src.height), (2, 2));
        assert_eq!(src.rgba.len(), 16);
        for (i, chunk) in src.rgba.as_chunks::<4>().0.iter().enumerate() {
            assert!(
                chunk[0].abs_diff(128) <= 4
                    && chunk[1].abs_diff(64) <= 4
                    && chunk[2].abs_diff(32) <= 4,
                "pixel {i} must approximate encoded RGB: {:?}",
                chunk
            );
            assert_eq!(chunk[3], 255, "pixel {i} alpha must be opaque");
        }
        close(h);
    }

    #[test]
    fn open_jpeg_respects_max_dim_downscale() {
        let jpeg = encode_jpeg_rgb(8, 8, [200, 100, 50]);
        let h = open_jpeg(jpeg, 2).unwrap();
        let src = get_source_rgba(h).unwrap();
        assert_eq!((src.width, src.height), (2, 2));
        close(h);
    }

    #[test]
    fn open_jpeg_invalid_bytes_returns_error() {
        let result = open_jpeg(vec![0x00, 0x01, 0x02], 1440);
        assert!(
            result.is_err(),
            "invalid JPEG bytes must error, got {:?}",
            result
        );
    }
}

#[cfg(target_os = "android")]
mod anative_window {
    use super::{ANativeWindow, ANativeWindowBuffer};
    use std::ffi::c_void;

    /// `WINDOW_FORMAT_RGBA_8888` from the NDK pixel-format enum.
    const WINDOW_FORMAT_RGBA_8888: i32 = 1;

    #[link(name = "android")]
    extern "C" {
        fn ANativeWindow_fromSurface(env: *mut c_void, surface: *mut c_void) -> *mut ANativeWindow;
        fn ANativeWindow_release(window: *mut ANativeWindow);
        fn ANativeWindow_setBuffersGeometry(
            window: *mut ANativeWindow,
            width: i32,
            height: i32,
            format: i32,
        ) -> i32;
        /// Fills `out_buffer` **in place** (`ANativeWindow_Buffer*`, exactly
        /// like the NDK header) — it is NOT a pointer-to-pointer. Declaring it
        /// as `*mut *mut` makes the NDK scribble the 48-byte struct over the
        /// caller's 8-byte stack slot (width/height reinterpreting as a
        /// pointer, stride/format/bits/reserved smashing the frame), which
        /// segfaults on `(*buffer).bits` at the first lock.
        fn ANativeWindow_lock(
            window: *mut ANativeWindow,
            out_buffer: *mut ANativeWindowBuffer,
            in_out_dirty: *mut c_void,
        ) -> i32;
        fn ANativeWindow_unlockAndPost(window: *mut ANativeWindow) -> i32;
    }

    /// Wraps a Java `Surface` (received via JNI) in a refcounted
    /// `ANativeWindow*`. The caller owns the returned window.
    pub fn from_surface(env: *mut c_void, surface: *mut c_void) -> usize {
        if surface.is_null() {
            return 0;
        }
        unsafe { ANativeWindow_fromSurface(env, surface) as usize }
    }

    /// Releases a window obtained from [`from_surface`]. Safe on 0.
    pub fn release(window: usize) {
        if window == 0 {
            return;
        }
        unsafe { ANativeWindow_release(window as *mut ANativeWindow) };
    }

    /// Copies an RGBA frame into the window's back buffer and posts it, so
    /// Flutter's texture registry picks it up on the next vsync.
    pub fn write_rgba(window: usize, rgba: &[u8], width: u32, height: u32) -> Result<(), String> {
        if window == 0 {
            return Err("write_rgba: null window".into());
        }
        let needed = (width as usize)
            .checked_mul(height as usize)
            .and_then(|px| px.checked_mul(4))
            .ok_or_else(|| "write_rgba: frame dimensions overflow".to_string())?;
        if rgba.len() < needed {
            return Err(format!(
                "write_rgba: rgba buffer too small ({} < {needed} for {width}x{height})",
                rgba.len()
            ));
        }
        let win = window as *mut ANativeWindow;
        unsafe {
            // Keep the buffer geometry in sync — crop/rotate change dims.
            let geo = ANativeWindow_setBuffersGeometry(
                win,
                width as i32,
                height as i32,
                WINDOW_FORMAT_RGBA_8888,
            );
            if geo != 0 {
                return Err(format!("ANativeWindow_setBuffersGeometry failed: {geo}"));
            }

            let mut buffer = std::mem::MaybeUninit::<ANativeWindowBuffer>::uninit();
            let locked = ANativeWindow_lock(win, buffer.as_mut_ptr(), std::ptr::null_mut());
            if locked != 0 {
                return Err(format!("ANativeWindow_lock failed: {locked}"));
            }
            let buffer = buffer.assume_init();

            let bits = buffer.bits as *mut u8;
            let stride = buffer.stride.max(0) as usize;
            if bits.is_null() {
                ANativeWindow_unlockAndPost(win);
                return Err("ANativeWindow_lock returned a null buffer".into());
            }
            // The buffer may come back smaller or more padded than asked;
            // never write past it, and never read past the source frame.
            let buf_w = buffer.width.max(0) as usize;
            let buf_h = buffer.height.max(0) as usize;
            if stride < width as usize || buf_w < width as usize || buf_h < height as usize {
                ANativeWindow_unlockAndPost(win);
                return Err(format!(
                    "window buffer too small: {buf_w}x{buf_h} stride {stride} for {width}x{height} frame"
                ));
            }
            // The buffer stride may be padded past width*4; copy row by row.
            let row_bytes = width as usize * 4;
            for y in 0..height as usize {
                let src = &rgba[y * row_bytes..][..row_bytes];
                let dst = std::slice::from_raw_parts_mut(bits.add(y * stride * 4), row_bytes);
                dst.copy_from_slice(src);
            }
            ANativeWindow_unlockAndPost(win);
        }
        Ok(())
    }
}

/// Non-Android targets have no `ANativeWindow`, but `write_rgba` still works
/// by treating `window` as a raw pointer to tightly-packed RGBA memory
/// (e.g. a `CVPixelBuffer` base address on iOS). The JNI entry point is
/// Android-only; iOS registers textures via the `aperturex/preview_texture`
/// method channel instead.
#[cfg(not(target_os = "android"))]
mod anative_window {
    pub fn release(_window: usize) {}

    pub fn write_rgba(window: usize, rgba: &[u8], width: u32, height: u32) -> Result<(), String> {
        if window == 0 {
            return Err("preview_write_rgba: null buffer pointer".into());
        }
        let row_bytes = width as usize * 4;
        let expected = row_bytes * height as usize;
        if rgba.len() < expected {
            return Err(format!(
                "preview_write_rgba: rgba buffer has {} bytes, need {}",
                rgba.len(),
                expected
            ));
        }
        // Safety: `window` is a pointer to a buffer owned by the platform
        // (e.g. CVPixelBuffer on iOS). It must be valid for `expected` bytes.
        unsafe {
            let base = window as *mut u8;
            for y in 0..height as usize {
                let src = &rgba[y * row_bytes..][..row_bytes];
                let dst = std::slice::from_raw_parts_mut(base.add(y * row_bytes), row_bytes);
                dst.copy_from_slice(src);
            }
        }
        Ok(())
    }
}

/// JNI entry point invoked by `MainActivity.bindPreviewSurface`. Wraps the
/// Java `Surface` in an `ANativeWindow` and binds it to the preview [handle].
/// Returns the window pointer (0 on failure) so the Kotlin side can log it.
#[cfg(target_os = "android")]
#[no_mangle]
pub extern "system" fn Java_com_devparadise_aperturex_MainActivity_bindPreviewSurface(
    env: *mut std::ffi::c_void,
    _this: *mut std::ffi::c_void,
    surface: *mut std::ffi::c_void,
    handle: i64,
) -> i64 {
    let window = anative_window::from_surface(env, surface);
    if window == 0 {
        return 0;
    }
    match bind_window(handle as u64, window as i64) {
        Ok(()) => window as i64,
        Err(_) => {
            anative_window::release(window);
            0
        }
    }
}

/// iOS entry point invoked by `AppDelegate.bindPreviewSurface`. Passes the
/// `CVPixelBuffer` base address pointer to Rust `bind_window` so `render`
/// writes graded frames straight into it (zero-copy on iOS). Returns `true`
/// on success.
#[cfg(target_os = "ios")]
#[no_mangle]
pub extern "C" fn aperturex_bind_window(handle: u64, window_ptr: i64) -> bool {
    bind_window(handle, window_ptr).is_ok()
}

#[cfg(test)]
mod depth_tests {
    use super::*;
    use crate::api::preview::PreviewBaseSpec;

    fn checkerboard(w: usize, h: usize) -> Vec<u8> {
        let mut rgba = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let i = (y * w + x) * 4;
                let v = if (x + y) % 2 == 0 { 255 } else { 0 };
                rgba[i..i + 4].copy_from_slice(&[v, v, v, 255]);
            }
        }
        rgba
    }

    fn depth_map(data: Vec<f32>, width: usize, height: usize) -> DepthMap {
        DepthMap {
            data: data.into(),
            width,
            height,
        }
    }

    #[test]
    fn depth_map_is_estimated_and_cached() {
        let handle = open(vec![128u8; 8 * 8 * 4], 8, 8);
        let first = ensure_depth_map(handle).expect("heuristic depth");
        assert_eq!((first.width, first.height), (8, 8));
        assert_eq!(first.data.len(), 64);

        let second = ensure_depth_map(handle).expect("cached depth");
        assert!(
            Arc::ptr_eq(&first, &second),
            "second call must reuse the cached depth map"
        );
        close(handle);
    }

    #[test]
    fn transform_depth_map_honors_flip() {
        let map = depth_map(vec![0.0, 1.0, 2.0, 3.0, 4.0, 5.0], 3, 2);
        let spec = PreviewBaseSpec {
            flip_h: true,
            ..Default::default()
        };
        let out = transform_depth_map(&map, &spec, 3, 2, 3, 2);
        assert_eq!(out, vec![2.0, 1.0, 0.0, 5.0, 4.0, 3.0]);
    }

    #[test]
    fn transform_depth_map_honors_quarter_turn() {
        let map = depth_map(vec![0.0, 1.0, 2.0, 3.0, 4.0, 5.0], 3, 2);
        let spec = PreviewBaseSpec {
            turns: 1,
            ..Default::default()
        };
        let out = transform_depth_map(&map, &spec, 3, 2, 2, 3);
        assert_eq!(out, vec![3.0, 0.0, 4.0, 1.0, 5.0, 2.0]);
    }

    #[test]
    fn transform_depth_map_honors_crop() {
        let map = depth_map((0..8).map(|v| v as f32).collect(), 4, 2);
        let spec = PreviewBaseSpec {
            crop_l: 0.5,
            crop_t: 0.0,
            crop_r: 1.0,
            crop_b: 1.0,
            ..Default::default()
        };
        let out = transform_depth_map(&map, &spec, 4, 2, 2, 2);
        assert_eq!(out, vec![2.0, 3.0, 6.0, 7.0]);
    }

    #[test]
    fn transform_depth_map_resizes_low_resolution_model_output() {
        let map = depth_map(vec![0.0, 0.5, 0.5, 1.0], 2, 2);
        let spec = PreviewBaseSpec::default();
        let out = transform_depth_map(&map, &spec, 4, 4, 4, 4);
        assert_eq!(out.len(), 16);
        assert!((out[0] - 0.0).abs() < 1e-3);
        assert!((out[3] - 0.5).abs() < 1e-3);
        assert!((out[12] - 0.5).abs() < 1e-3);
        assert!((out[15] - 1.0).abs() < 1e-3);
    }

    #[test]
    fn preview_bake_uses_stored_depth_map_not_synthetic() {
        let (w, h) = (16, 16);
        let src = checkerboard(w, h);
        let handle = open(src.clone(), w as u32, h as u32);
        set_depth_map(handle, vec![0.5; w * h], 0.95).expect("valid depth map");

        let spec = PreviewBaseSpec {
            blur_enabled: true,
            blur_amount: 0.8,
            blur_focal_point: 0.5,
            blur_focal_range: 0.2,
            ..Default::default()
        };
        let out = run_base(handle, &spec, &[], &[]).expect("bake");
        assert_eq!(
            out.rgba, src,
            "a uniform in-focus depth map must leave the frame untouched"
        );
        close(handle);
    }

    #[test]
    fn embedded_gdepth_is_inverted_and_resized_for_preview() {
        let depth = [255u8, 0, 0, 128];
        let out = gdepth_to_preview_depth(&depth, 2, 2, 4, 4).expect("converted depth");
        assert_eq!(out.len(), 16);
        assert!(out[0] < 0.01, "near (255) must map to 0, got {}", out[0]);
        assert!(
            (out[3] - 1.0).abs() < 0.01,
            "far (0) must map to 1, got {}",
            out[3]
        );
        assert!((out[12] - 1.0).abs() < 0.01);
        assert!((out[15] - 0.5).abs() < 0.01);
    }

    #[test]
    fn embedded_gdepth_rejects_wrong_sample_count() {
        let err = gdepth_to_preview_depth(&[0u8; 3], 2, 2, 4, 4).unwrap_err();
        assert!(err.contains("expected 4"), "unexpected error: {err}");
    }

    #[test]
    fn set_depth_map_rejects_wrong_size() {
        let handle = open(vec![128u8; 8 * 8 * 4], 8, 8);
        let err = set_depth_map(handle, vec![0.5; 63], 0.5).unwrap_err();
        assert!(err.contains("expected 64"), "unexpected error: {err}");
        close(handle);
    }

    #[test]
    fn close_joins_prewarm_thread_no_use_after_close() {
        // open() spawns a background depth-prewarm thread. close() must join it
        // so no thread touches the resident after it is removed from the store.
        let handle = open(vec![128u8; 8 * 8 * 4], 8, 8);

        // Close while the prewarm thread may still be running.
        close(handle);

        // The handle must no longer be resolvable.
        match get_source_rgba(handle) {
            Err(err) => assert!(
                err.contains("unknown preview handle"),
                "unexpected error: {err}"
            ),
            Ok(_) => panic!("expected error for closed handle"),
        }

        // Reopening the same logical image must work (fresh handle, no leak).
        let handle2 = open(vec![200u8; 8 * 8 * 4], 8, 8);
        let src = get_source_rgba(handle2).expect("reopened handle must work");
        assert_eq!(src.rgba[0], 200);
        close(handle2);
    }
}
