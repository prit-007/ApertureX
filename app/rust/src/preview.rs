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
use crate::mask::{self, LocalAdjustment, MaskSpec};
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
    pub optics: OpticsParams,
    pub blur: LensBlurParams,
    pub patches: Vec<RetouchPatch>,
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
    /// Spike B: platform window backing a Flutter `Texture` (an
    /// `ANativeWindow*` on Android, as `usize`). 0 = unbound; unbound
    /// handles use the return-frame path instead.
    window: usize,
}

static STORE: LazyLock<Mutex<Store>> = LazyLock::new(|| Mutex::new(Store::default()));
static DEPTH_COMPUTE_LOCKS: LazyLock<Mutex<HashMap<u64, Arc<Mutex<()>>>>> =
    LazyLock::new(|| Mutex::new(HashMap::new()));

fn lock_store() -> std::sync::MutexGuard<'static, Store> {
    // A panic inside one call must not brick every later call.
    STORE.lock().unwrap_or_else(PoisonError::into_inner)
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
            window: 0,
        },
    );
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
        if let Ok(decoded) = crate::decode::decode_rgba(&embedded) {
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
        if grade_is_neutral(params, curves, hsl) {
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

    // 2. Heavy math with no lock held.
    let frame = bake_base(handle, &source, src_w, src_h, spec, layers, patches);

    // 3. Re-lock only to cache an Arc of the result for the histogram.
    cache_base(handle, &frame, spec.shadows, spec.highlights);

    Ok(frame)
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

    if !blur_params.is_neutral() {
        let depth_len = {
            let store = lock_store();
            store
                .images
                .get(&handle)
                .and_then(|r| r.depth_map.as_ref().map(|d| d.data.len()))
                .unwrap_or(0)
        };
        let blur_key = BlurStageKey {
            turns: spec.turns,
            flip_h: spec.flip_h,
            flip_v: spec.flip_v,
            crop_l: spec.crop_l,
            crop_t: spec.crop_t,
            crop_r: spec.crop_r,
            crop_b: spec.crop_b,
            optics: optics_params,
            blur: blur_params,
            patches: patches.to_vec(),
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
        let core: Vec<LocalAdjustment> = layers
            .iter()
            .map(|l| LocalAdjustment {
                mask: MaskSpec {
                    kind: l.kind,
                    params: l.mask.clone(),
                },
                params: l.params.to_core(),
                inverted: l.inverted,
                amount: l.amount,
                group_id: l.group_id.clone(),
                join_op: l.join_op,
                group_inverted: l.group_inverted,
                group_amount: l.group_amount,
            })
            .collect();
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
