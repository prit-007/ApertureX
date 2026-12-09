# Implementation Plan: LightCraft → ApertureX

**Repo:** `/home/prit_vasani/projects/adobe` (ApertureX)  
**Reference:** `/tmp/opencode/lightcraft-android` (LightCraft)  
**Method:** Test-Driven Development (Red → Green → Refactor). No implementation without a failing test first.  
**Audience:** Any agent picking up this plan. Every task lists exact files, line ranges, symbols, test names, commands, and Definition of Done.

---

## 0. Prerequisites (do once, before Phase 1)

Verify the baseline is green. Run from `/home/prit_vasani/projects/adobe/app`:

```sh
flutter pub get
flutter analyze
flutter test
cd ../rust
cargo test
cargo fmt --check
cargo clippy --all-targets -- -D warnings
```

If any command fails, fix it before proceeding. Do not start Phase 1 on a red baseline.

---

## Phase 0: Bridge Foundation — Flat Error Enum + JSON Command Dispatch

### Goal
Add a flat `EngineError` enum and a single `engine_execute(command, params_json)` JSON dispatch, mirroring LightCraft's `MobileError` + `Session::execute`. This is the foundation every later phase builds on.

### Context files to read
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:29-43` — `MobileError` flat error enum
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:498-529` — `MobileSession` constructors + `execute`
- `/tmp/opencode/lightcraft-android/crates/engine/src/lib.rs:589-655` — `Session::execute` / `run_command` panic guard + journal + auto-write
- `/home/prit_vasani/projects/adobe/app/rust/src/lib.rs` — module list
- `/home/prit_vasani/projects/adobe/app/rust/src/api/mod.rs` — API module exports
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:481-556` — cancel token store (`LazyLock<Mutex<CancelStore>>`)

### Red — Write failing tests first

**Rust test:** create `app/rust/src/api/engine.rs`

```rust
// test: engine_error_display_variants
assert_eq!(EngineError::Command("bad id".into()).to_string(), "Command: bad id");
assert_eq!(EngineError::Render("decode failed".into()).to_string(), "Render: decode failed");
assert_eq!(EngineError::Library("locked".into()).to_string(), "Library: locked");
assert_eq!(EngineError::NoPhoto(42).to_string(), "NoPhoto: 42");
```

**Rust test:** `app/rust/src/api/engine.rs`

```rust
// test: engine_execute_unknown_command_returns_error
let result = engine_execute("photo.nonexistent".into(), "{}".into());
assert!(result.is_err());
let err = result.unwrap_err().to_string();
assert!(err.contains("UnknownCommand") || err.contains("photo.nonexistent"));
```

**Dart test:** create `app/test/engine/engine_error_test.dart`

```dart
import 'package:flutter_test/flutter_test';
import 'package:aperturex_engine/engine.dart'; // placeholder binding path

void main() {
  test('EngineError variants map to messages', () {
    // After FFI bindings regenerate, test each variant renders correctly
    expect(true, isTrue);
  });
}
```

### Green — Implement

1. Create `app/rust/src/api/engine.rs`:
   - `#[derive(Debug, thiserror::Error)] pub enum EngineError { Command(String), Render(String), Library(String), NoPhoto(u64) }`
   - `pub fn engine_execute(command: String, params_json: String) -> Result<String, EngineError>` — returns `Err(EngineError::UnknownCommand(id))` for unknown ids; stub known ids to return `Ok("{}")`.
   - Add `#![forbid(unsafe_code)]` and `#![deny(clippy::unwrap_used, clippy::expect_used, clippy::panic, clippy::unimplemented, clippy::todo, clippy::unreachable)]` at top.

2. Register `pub mod engine;` in `app/rust/src/api/mod.rs`.

3. Run `flutter_rust_bridge_codegen generate` from `app/`.

4. Verify Dart bindings in `app/lib/src/rust/` include `engineExecute` and `EngineError`.

### Refactor
- Match LightCraft lint level: `forbid(unsafe_code)`, `deny(clippy::unwrap_used, ...)`.
- Ensure `EngineError` implements `uniffi::Error`-style mapping if needed later, but for frb a plain `thiserror` enum is fine.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test engine_execute
cargo test engine_error
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/engine/
flutter analyze
```

### Definition of Done
- `cargo test` passes for new `engine.rs` tests.
- `flutter test` passes for Dart error test.
- `flutter analyze` clean.
- `engine_execute("photo.nonexistent", "{}")` returns an error Dart can catch.

---

## Phase 1: Preview Architecture — StageCache + Resident Buffers + Region Render

### Goal
Make slider drags re-render only touched stages, and keep the decoded proxy resident so base edits (crop/rotation/spatial/masks) are a single round trip. Mirror LightCraft's `StageCache`, `Plan`, `Prepared`, `PixelWindow`, `SourceLevel`, `render_view`, `render_view_window`, `render_quick_view`, `prefetch_view`.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/lib.rs:305-397` — `StageCache` (capacity 2, `extension<T>`, `bytes()`, `get`/`put` by `(src ptr, geo hash)`)
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/lib.rs:418-583` — `Plan` (settings hash, geo key, lin_key, noise_key, px_per_long, detail_scale, surround, fixed_air)
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/lib.rs:246-271` — `Prepared` (log_l, base, clarity_blur, texture_blur, sharpen_blur, dark, chroma_blur, masks, px_per_long)
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/lib.rs:168-188` — `PixelWindow` + `clamped()`
- `/tmp/opencode/lightcraft-android/crates/engine/src/media/source.rs:68-83` — `THUMB_SIZES=[128,256,384,512]`, `SourceLevel::{Thumb,Preview,Full}`, `for_size()`, `RENDER_CACHE_VERSION=76`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1008-1033` — `render_view`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1041-1069` — `render_view_window`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1257-1262` — `render_quick_view`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1267-1271` — `prefetch_view`
- `/home/prit_vasani/projects/adobe/app/rust/src/preview.rs:57-123` — `Store` / `Resident` (resident source `Arc<[u8]>`, cached `base`, depth map, blur_cache, window handle)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/preview.rs:28-100` — `PreviewBaseSpec`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/preview.rs:250-258` — `preview_base`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/preview.rs:263-277` — `preview_histogram`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/preview.rs:296-319` — `preview_render`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/roi.rs:19-31` — `roi_halo`

### Red — Write failing tests first

**Rust test:** create `app/rust/src/preview/stage_cache_test.rs`

```rust
// test: stage_cache_get_put_evicts_lru
let cache = StageCache::new(2);
cache.put(key_a, entry_a);
cache.put(key_b, entry_b);
cache.put(key_c, entry_c); // evicts key_a
assert!(cache.get(key_a).is_none());
assert!(cache.get(key_b).is_some());
assert!(cache.get(key_c).is_some());

// test: stage_cache_bytes_counts_unique_buffers
assert_eq!(cache.bytes(), expected_unique_bytes);
```

**Rust test:** `app/rust/src/api/preview.rs`

```rust
// test: preview_render_window_clamps_to_bounds
let result = preview_render_window(handle, spec, x: 9999, y: 9999, w: 100, h: 100, ...);
assert!(result.is_ok());
// returned w/h clamped to image bounds

// test: preview_quick_view_returns_cached_base_when_present
// pre-populate store with base, then quick_view returns it immediately without re-bake
```

**Dart test:** create `app/test/viewport/preview_stage_cache_test.dart`

```dart
test('previewBase reuses cached stages for exposure-only drag', () async {
  // Given: preview_base called once with exposure=0
  // When: preview_base called again with exposure=+1, same crop/geometry
  // Then: only per-pixel stage re-runs (measure via timing mock or call count)
});
```

### Green — Implement

1. **`StageCache` in `app/rust/src/preview.rs`** (mirror LightCraft `crates/pipeline/src/lib.rs:305-397`):
   - `pub struct StageCache { entries: Mutex<Vec<CacheEntry>>, capacity: usize }`
   - `CacheEntry { src_ptr: usize, geo: u64, prepared: Prepared }`
   - `Prepared { img: Arc<Rgb32f>, log_l: Arc<Plane>, base: Arc<Plane>, clarity_blur, texture_blur, sharpen_blur, dark, chroma_blur, masks: Vec<Evaluated>, px_per_long: f64 }`
   - `get(src_ptr, geo) -> Option<CacheEntry>`, `put(entry)`, `clear()`, `bytes()`
   - Hash function: `hash_of((frame_desc, w, h, wb, spots, optics, local_tone, src_long))` mirroring LightCraft `plan()` (`crates/pipeline/src/lib.rs:464-583`)

2. **`preview_render_window` in `app/rust/src/api/preview.rs`** (mirror `render_view_window`):
   - Signature: `preview_render_window(handle, spec, frame_w, frame_h, x, y, w, h) -> Result<RgbaImage, String>`
   - Clamp `PixelWindow` to bounds; render only the visible window; nothing cached.

3. **`preview_quick_view` in `app/rust/src/api/preview.rs`** (mirror `render_quick_view`):
   - Return cached `base` if present; else decode embedded JPEG preview; else thumbnail-size render.

4. **`preview_prefetch` in `app/rust/src/api/preview.rs`** (mirror `prefetch_view`):
   - Fire-and-forget background render+cache of the next photo in the grid.

5. **Dart side:** In `recipe_controller.dart`, wrap slider updates so they call `preview_base` once per drag-end (not per pixel). Use `preview_histogram` for histogram updates (zero transfer). In `editor_screen.dart`, show `quick_view` placeholder during drag.

### Refactor
- Store lock held only for `Arc` cloning — never across pixel math (LightCraft `preview.rs:20-24`).
- Pipeline works on borrowed slices via `Cow`; only engaged ops allocate.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test stage_cache
cargo test preview_render_window
cargo test preview_quick_view
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/viewport/preview_stage_cache_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for StageCache, render_window, quick_view tests.
- `flutter test` passes for Dart preview cache test.
- Slider drag calls `preview_base` once per drag-end, not per pixel.
- `flutter analyze` clean.

---

## Phase 2: Export — Full `ExportOptions` Schema + Branding + Presets

### Goal
Match LightCraft's exhaustive export: JXL/PSD/gain-map HDR, resize modes, watermark/border, metadata policies, built-in presets, conflict/destination handling, clone-on-demand finish.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/engine/src/export.rs:57-178` — `ExportOptions`: format, quality, resize, ppi, limit_kb, sharpen/sharpen_amount, naming/start_number, destination_mode/subfolder/conflict, tiff_compression, dng_compression, metadata/remove_location, watermark, border, color_space, bit_depth, hdr, jxl_lossless/effort/progressive, add_to_photos/photos_album, hdr_transfer
- `/tmp/opencode/lightcraft-android/crates/engine/src/export/options.rs` — `ExportFormat::{Jpeg,Png,Tiff,Psd,Webp,Avif,Jxl,Original,Dng,RenderedDng}`, `ResizeMode::{LongEdge,ShortEdge,Width,Height,WidthHeight,Dimensions,Megapixels,Percent}`, `MetadataPolicy::{All,AllExceptCamera,Copyright,None}`, `SharpenFor::{None,Screen,Matte,Glossy}`, `HdrCurve::{Pq,HLG}`
- `/tmp/opencode/lightcraft-android/crates/engine/src/export/encoding.rs` — `encode_image`/`encode_with_metadata` (8-bit), `encode_deep`/`encode_rendered` (deep), `encode_jpeg_with_limit` (binary-search quality for size cap), `encode_gain_map_jpeg` (ISO 21496-1 Ultra HDR), `finish_8bit`/`finish_deep` (clone-only-if-sharpen/watermark/border), `output_sharpen`/`output_sharpen_deep` (unsharp mask box-blur)
- `/tmp/opencode/lightcraft-android/crates/engine/src/export/options.rs:213` — `ExportOptions::from_params` strict validation; `known_keys_only` drops unknown keys from old presets instead of failing; `drop_unfit_depth` drops `bitDepth` unsupported by format
- `/tmp/opencode/lightcraft-android/crates/engine/src/export/options.rs:builtin_presets()` — JPEG Small/Large, Original+Settings, DNG, Instagram Feed/Story, Web/Portfolio, Full Resolution Master
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/export.rs` — preset shadowing/rename (`<name> (mine)`), `export_params` merges preset + caller overrides
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1281-1292` — `MobileSession::export(id, options_json) → ExportedFile { file_name, mime_type, bytes, width, height }`; nothing written to disk
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1296-1302` — `export_size(id, options_json) → ImageSize` for the export sheet preview
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:203-302` — `ExportSpec`: geometry, spatial, blur, optics, encode (quality, max_dim, band_rows, cancel_token, color_space, ultra_hdr, hdr_headroom, lut_atlas, lut_size)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:348-406` — `ExportBrandingSpec`: museum frame, signature, logo, tiled watermark, FOSS badge
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:456-462` — `C2paExportSpec`: device_private_key, recipe_json, exif_summary
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:567-581` — `render_branding_preview`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:586-617` — `export_full_with_branding`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:623-662` — `export_full_from_handle` (resident buffer, no bridge serialization)
- `/home/prit_vasani/projects/adobe/app/rust/src/export_pipeline.rs:42-56` — `ExportRecipe`; `run_export_tiled` banded with cancel/progress (lines 187-303); `grade_in_place` (lines 307-332)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:481-556` — cancel token store with progress cell

### Red — Write failing tests first

**Rust test:** create `app/rust/src/export/options_test.rs`

```rust
// test: export_options_from_json_unknown_key_rejected
let result = ExportOptions::from_params(&json!({"qualty": 5}));
assert!(result.is_err());

// test: export_options_from_params_strict_validation
let opts = ExportOptions::from_params(&json!({"format": "jpeg", "quality": 90, "longEdge": 2048}));
assert!(opts.is_ok());
assert_eq!(opts.unwrap().quality, 90);

// test: export_options_known_keys_only_drops_unknown
let cleaned = ExportOptions::known_keys_only(&json!({"format": "jpeg", "unknown_key": "x"}));
assert!(!cleaned.as_object().unwrap().contains_key("unknown_key"));

// test: resize_apply_long_edge
let r = Resize { mode: ResizeMode::LongEdge, value: 2048.0, height: 2048, dont_enlarge: true };
let (w, h) = r.apply(4000.0, 3000.0);
assert_eq!(w, 2048);
assert_eq!(h, 1536);
```

**Rust test:** `app/rust/src/export/sharpen_test.rs`

```rust
// test: output_sharpen_screen_applies_unsharp
let mut img = Rgba8::new(...);
output_sharpen(&mut img, SharpenFor::Screen, SharpenAmount::Standard);
// pixels changed from original
```

**Dart test:** create `app/test/export/export_options_test.dart`

```dart
test('exportSpecFromJson rejects unknown keys', () async {
  // given invalid JSON with unknown key
  // then engine_execute or export spec parsing returns error
});
```

### Green — Implement

1. **Extend `ExportSpec`** (`app/rust/src/api/export.rs:203`) with LightCraft's missing fields: `resize` (mode + value + height + dont_enlarge), `ppi`, `limit_kb`, `sharpen`/`sharpen_amount`, `naming`/`start_number`, `destination_mode`/`subfolder`/`conflict`, `metadata` policy, `remove_location`, `bit_depth`, `hdr_transfer`, `format` (add Psd, Jxl, Dng, Original). Reuse existing `blur_enabled/amount/...` and `output_sharpen_media/output_sharpen`.

2. **Add `export_options_from_json(json) → ExportSpec`** and `export_options_validate(json) → Result<()>` in `app/rust/src/api/export.rs`, mirroring LightCraft's `from_params`/`validate` (`params.rs:213-243`) with strict per-key type/range checks and unknown-key rejection for live calls (but lenient `known_keys_only` for stored presets).

3. **Add clone-on-demand finish** in `app/rust/src/export_pipeline.rs`: after `grade_in_place`, only allocate a second buffer if sharpen/watermark/border are engaged (LightCraft `finish_8bit`/`finish_deep`, `encoding.rs:164-183`). Saves ~200MB at 24 MP.

4. **Add output sharpening** in `app/rust/src/spatial.rs` or new `app/rust/src/sharpen.rs`: unsharp mask box-blur approximation with `SharpenFor::{None,Screen,Matte,Glossy}` × `SharpenAmount::{Low,Standard,High}` (LightCraft `encoding.rs:output_sharpen`).

5. **Add watermark/border drawing** in `app/rust/src/watermark.rs` (already has `WatermarkSpec`, `process_branding_pipeline`) — extend to border (`add_border` analog of LightCraft `encoding.rs:add_border`/`add_border_deep`).

6. **Add JPEG XL, PSD, DNG, Original encode paths** in `app/rust/src/export.rs`/`encode.rs`. LightCraft uses `lightcraft_codecs::encode_jxl`, `encode_psd`, `write_rendered_dng`; ApertureX can use `jpeg-xl`/`minimpd` crates or shell out. For now, add format enum + stubs that return `Err("format not yet implemented")` so the schema is complete.

7. **Add built-in presets** (`builtin_presets()` analog) in `app/rust/src/api/export.rs` and a Dart `ExportPreset` model in `app/lib/edit/`.

8. **Add `export_size(id, options_json)`** Dart-facing: compute output dimensions without encoding (LightCraft lib.rs:1296). Reuse `ExportSpec.resize.apply(w,h)` logic.

9. **Add cancel/progress to export** — already present (`export_cancel_new/set/drop`, `export_progress_get`). Wire Dart `ExportSheet` to poll progress and show determinate bar.

10. **Dart side:** `app/lib/features/editor/editor_screen.dart` export sheet — replace ad-hoc export params with `ExportSpec` JSON + preset dropdown + resize mode selector + metadata policy toggle + watermark/border toggles.

### Refactor
- Keep `ExportSpec` flat for bridge simplicity; add `ExportOptions` as a validated wrapper if needed.
- Reuse `cancel_token` / `progress` cell pattern already in `app/rust/src/api/export.rs:481-556`.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test export_options
cargo test output_sharpen
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/export/export_options_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for ExportOptions validation, sharpen, resize apply tests.
- `flutter test` passes for Dart export options test.
- Export supports JPEG/PNG/TIFF/WebP/AVIF/JXL/PSD/DNG/Original schema with resize modes and sharpening.
- Clone-on-demand finish avoids unnecessary full-frame copy.
- `flutter analyze` clean.

---

## Phase 3: Masking / Local Adjustments — Algebra + Refine Edges + Semantic Mattes

### Goal
Match LightCraft's local-adjustment model: Add/Subtract/Intersect mask component algebra, Refine Edges guided filter, AI semantic mask reuse (sky/subject/background/people from embedded mattes), and mask coordinates that survive lens/Upright/transform warps.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/masks.rs` — `evaluate()`/`evaluate_one()`: each mask → alpha plane at output resolution. Components combine Add(max)/Subtract(a·(1−c))/Intersect(a·c). `MatteKind::{Sky,Person,Skin,Hair,Teeth,Glasses}` with stable `code()`/`from_code()`. Refine Edges: guided cross bilateral on `log_l` plane, window up to ~4% of long edge.
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/mask_space.rs` — `attach()`: moves old mask coords (corrected frame) → photo-before-warp using Jacobian of the warp; `turn()`: follows Rotate/Flip; `remap()`: point-by-point for brushes/linear/radial, resampling for stored segmentations.
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/lib.rs:103-104` — `SourceInfo.mattes: Option<Arc<masks::Mattes>>` — segmentation mattes stored in file (DNG semantic masks).
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:203-235` — `MaskPart { op, kind, shape, name, hidden, invert }`, `MaskInfo { id, name, visible, invert, kind, shape, adjust, parts, components }`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1185-1220` — `MobileSession::masks(id)`; `render_mask_thumbnail(id, mask, size)` with `Overlay::Mask { id, view: WhiteOnBlack, color, opacity }` (lib.rs:1074)
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:129-139` — `MaskOverlay { view: color/colorOnBw/imageOnBw/imageOnBlack/imageOnWhite/whiteOnBlack, color, opacity }`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/mask.rs:11-53` — `MaskLayer { kind, mask, params, inverted, amount, group_id, join_op, group_inverted, group_amount }`; `JOIN_ADD/SUBTRACT/INTERSECT`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/mask.rs:56-77` — `apply_masks(rgba, w, h, layers)` → `LocalAdjustment` vec → `mask::apply_local`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/mask.rs:88-121` — `detect_sky`, `detect_subject` (heuristic); `detect_faces`/`detect_face` (YuNet, AI feature)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/roi.rs:19-31` — `roi_halo`: margin from `spatial::spatial_local_margin` + blur radius
- `/home/prit_vasani/projects/adobe/app/rust/src/api/roi.rs:47-105` — `bake_roi_band` / `bake_roi_rect`: geometry-identity gating (errors on non-identity flip/turns), applies spatial + mask layers to a band/rect

### Red — Write failing tests first

**Rust test:** create `app/rust/src/mask/mask_algebra_test.rs`

```rust
// test: mask_join_add_is_max
let a = vec![0.2, 0.8];
let c = vec![0.5, 0.3];
let result = join_add(&a, &c);
assert_eq!(result, vec![0.5, 0.8]);

// test: mask_join_subtract_is_a_times_1_minus_c
let result = join_subtract(&a, &c);
assert_eq!(result, vec![0.1, 0.56]);

// test: mask_join_intersect_is_a_times_c
let result = join_intersect(&a, &c);
assert_eq!(result, vec![0.1, 0.24]);
```

**Rust test:** `app/rust/src/mask/refine_edges_test.rs`

```rust
// test: refine_edges_softens_mask_boundary
let mut alpha = Plane::new(...);
// after refine, boundary pixels should be softer
```

**Rust test:** `app/rust/src/api/mask.rs`

```rust
// test: mask_attach_remaps_coords_through_geometry
// given a mask drawn on transformed frame, attach() moves it to photo-before-warp
```

**Dart test:** create `app/test/mask/mask_algebra_test.dart`

```dart
test('maskJoinAdd produces max coverage', () {
  expect(joinAdd([0.2, 0.8], [0.5, 0.3]), [0.5, 0.8]);
});
```

### Green — Implement

1. **Add mask component algebra** to `app/rust/src/mask.rs` (`LocalAdjustment` already has `join_op`; ensure Add=max, Subtract=a·(1−c), Intersect=a·c are implemented in `apply_local`/`apply_local_band`/`apply_local_rect`).

2. **Add Refine Edges** to `app/rust/src/mask.rs`: guided cross bilateral filter on a luminance plane, sigma = 4% of long edge × refine amount (LightCraft `masks.rs` `evaluate_one` refine block). Expose `refine: f32` on `MaskLayer`.

3. **Add semantic matte reuse**: extend `MaskLayer` with optional `matte_kind: Option<u8>` (Sky=0, Person=1, Skin=2, Hair=3, Teeth=4, Glasses=5 matching LightCraft `MatteKind::code()`). In `apply_local`, if `matte_kind` set and source has an embedded matte, use it instead of heuristic (LightCraft `Mattes::for_shape`). Dart side: when user picks "Subject"/"Sky" mask, send `matte_kind`; Rust reads embedded DNG matte from `decode` module or estimates via existing `detect_subject`/`detect_sky`.

4. **Add mask coordinate attach/turn**: new function `mask_attach(mask_json, geometry_spec)` in `app/rust/src/api/mask.rs` that remaps mask coords through the geometry Jacobian (LightCraft `mask_space.rs` `attach`/`turn`/`remap`). Call this on crop/rotate/flip change so masks stay on content. Dart calls it after geometry edits.

5. **Add mask overlay views**: Dart-side `MaskOverlay` widget with `color`/`colorOnBw`/`imageOnBw`/`imageOnBlack`/`imageOnWhite`/`whiteOnBlack` modes (LightCraft `MaskOverlay` record, lib.rs:129). Rust `render_mask_thumbnail` analog: `preview_mask(handle, mask_index, size) → RgbaImage` (white-on-black alpha over cropped photo).

6. **Dart side:** `adjustment_layer.dart` — add `join_op`, `group_id`, `group_inverted`, `group_amount`, `matte_kind`, `refine` fields. Masking panel — Add/Subtract/Intersect toggle within groups, Refine Edges slider, Subject/Sky auto-mask buttons.

### Refactor
- `join_op` semantics must match LightCraft exactly: Add=max, Subtract=a·(1−c), Intersect=a·c.
- `refine` default 0.0 (no refinement) to preserve existing behavior.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test mask_algebra
cargo test refine_edges
cargo test mask_attach
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/mask/mask_algebra_test.dart
flutter analyze
```

- `flutter analyze` clean.

---

## Phase 4: Retouch / Spot Removal — Remove + Heal + Clone + PatchMatch Fill

### Goal
Match LightCraft's retouch stack: Clone (feathered copy), Heal (frequency separation `src + blur(target−src)`), Remove (auto-source scored by annulus matching), Fill (content-aware PatchMatch).

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/spots.rs` — full retouch module. `MAX_SPOT_SIZE=2.0` long edges; `MAX_SPOT_SPAN=8192`; `MAX_DABS_CONSIDERED=200_000`. `window_for_reads()` grows window to hold whole spot + read patch. `ring_stats`/`score`/`ranked_sources`/`candidates`/`auto_source`: 24 spokes × 3 rings, annulus matching, best-first. `pick_source` with `avoid` for "refresh source".
- `/tmp/opencode/lightcraft-android/crates/inpaint/*` — PatchMatch-based content-aware completion, deterministic, coarse-to-fine, scale-invariant.
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1167-1182` — `spots(id) → Vec<SpotInfo { mode, points, size, feather, opacity, source }`; `selected_spot()` (lib.rs:1250).
- `/tmp/opencode/lightcraft-android/crates/develop/src/` — `Spot { mode, points, size, feather, opacity, source_offset }`.
- `/home/prit_vasani/projects/adobe/app/lib/edit/retouch_patch.dart` — `RetouchPatch` (target_x/y, source_x/y, radius, feather, opacity, mode).
- `/home/prit_vasani/projects/adobe/app/rust/src/api/retouch.rs` — `to_engine_patches`, `ApiRetouchPatch`, `retouch_apply`.
- `/home/prit_vasani/projects/adobe/app/rust/src/retouch.rs` — `RetouchMode`, `apply_patch` (used in `export_pipeline.rs:148-152` and `run_export_tiled:213`).
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:203` — `ExportSpec` has no retouch field directly; retouch patches passed separately to `export_full_with_branding`.

### Red — Write failing tests first

**Rust test:** create `app/rust/src/retouch/retouch_mode_test.rs`

```rust
// test: retouch_heal_is_frequency_separation
// result = src + blur(target - src)
// test: retouch_remove_auto_source_returns_best_candidate
// ranked_sources returns best-first candidates
```

**Rust test:** `app/rust/src/inpaint/patchmatch_test.rs`

```rust
// test: patchmatch_complete_is_deterministic
// same input produces same output
```

**Dart test:** create `app/test/retouch/retouch_patch_test.dart`

```dart
test('retouchPatchMode has remove heal clone fill', () {
  expect(RetouchMode.remove.index, 0); // or whatever enum order
});
```

### Green — Implement

1. **Extend `RetouchMode`** in `app/rust/src/retouch.rs` to add `Heal` (frequency separation) and `Remove` (auto-source). Currently appears to have `Clone` at least.

2. **Add auto-source scoring** in `app/rust/src/retouch.rs`: `ranked_sources(img, target, r)` with 24 spokes × 3 rings annulus matching (LightCraft `spots.rs`), `pick_source(src, info, settings, spot, avoid)` for refresh-source. Return normalized source offset.

3. **Add PatchMatch Fill**: port `crates/inpaint::complete` to `app/rust/src/inpaint.rs` (or extend `retouch.rs`). Deterministic, coarse-to-fine, scale-invariant.

4. **Add spot window growth**: in export/preview pipelines, when a spot's source or feather reaches outside the current band/tile, grow the read window (LightCraft `spots::window_for_reads`). Critical for tiled export correctness.

5. **Dart side:** `retouch_patch.dart` — add `mode: Remove|Heal|Clone|Fill`, `source_offset: Offset?`, `size`, `feather`, `opacity`. Retouch tool UI — auto-source button ("Find source"), refresh-source button, mode toggles.

### Refactor
- Retouch patch coordinates are normalized in the post-geometry displayed frame (same convention as masks; pre perspective-warp on the export path, matching existing mask behavior).
- PatchMatch must be deterministic (fixed seed) for reproducible exports.

### Definition of Done
- `cargo test` passes for retouch_mode, patchmatch_complete tests.
- `flutter test` passes for retouch patch test.
- Retouch patch modes (remove/heal/clone/fill) with auto-source scoring and window growth for tiled export.
- Dart `RetouchPatch` model with mode, source offset, size, feather, opacity, routed through the engine session.
- `flutter analyze` clean.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test retouch_mode
cargo test patchmatch_complete
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/retouch/retouch_patch_test.dart
flutter analyze
```

- `flutter analyze` clean.

---

## Phase 5: Command Registry + History — Single JSON Protocol + Edit Floor + Undo/Redo

### Goal
Single JSON command protocol (`engine_execute`), undo/redo with edit floor, auto versions, settings copy/paste groups. Mirror LightCraft's `Session::execute`, `Interaction`, `commit`, `merge_undo`, `begin_adjustment`/`end_adjustment`, `modified_groups`, `render_previous_thumbnail`.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/engine/src/lib.rs:589-655` — `Session::execute(id, params)` → `run_command` with panic guard, auto versions, XMP auto-write, durable save. Command specs from `command_specs()`.
- `/tmp/opencode/lightcraft-android/crates/engine/src/lib.rs:188-198` — `Interaction { label, photo, original: Arc<DevelopSettings>, crop_edited }` — one undo step per slider drag.
- `/tmp/opencode/lightcraft-android/crates/engine/src/lib.rs:666-681` — `commit(label, op)`: undo stack, capped at 1000, `undo_dropped` counter.
- `/tmp/opencode/lightcraft-android/crates/engine/src/lib.rs:777-799` — `merge_undo(n, label)`: fold last n undo steps into one batch op.
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:796-844` — `begin_adjustment`/`end_adjustment`, `undo`/`redo`/`history`/`history_depth`/`undo_at`/`discard_to`.
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:764-773` — `modified_groups(id)`: compare against `reset_settings(ResetTo::Import)`.
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:777-792` — `render_previous_thumbnail`: paste settings from previous photo by groups.
- `/home/prit_vasani/projects/adobe/app/lib/edit/history_tree.dart` — `HistoryTree` (Git-style DAG, issue #97), `RecipeController` extends `Notifier<RecipeState>`.
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe_controller.dart:46-63` — `update(parameter, value)`, `applyDelta`, `reset`. `setCurve`, `setHsl`, `setGradeWheel`, `rotate`, `toggleFlipH/V`, `setPerspectiveX/Y`, `setSkewX/Y`, `setStraighten`, `setRemoveChromaticAberration` (commits).
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe_state.dart` — `RecipeState { recipe, history, historyTree, index, activeParameter, isDirty }`.

### Red — Write failing tests first

**Rust test:** `app/rust/src/api/engine.rs` (add to Phase 0 file)

```rust
// test: engine_execute_develop_set_updates_photo
// given a photo loaded, engine_execute("develop.set", {"control": "light.exposure", "value": 1.0}) returns Ok
```

**Dart test:** create `app/test/edit/command_registry_test.dart`

```dart
test('recipeControllerUpdateRoutesThroughEngineExecute', () async {
  // Given: RecipeController with a photo
  // When: controller.update(parameter, value)
  // Then: engine_execute called with develop.set command id and JSON params
});

test('recipeControllerUndoRedoRespectsEditFloor', () async {
  // Given: photo opened (edit floor set)
  // When: multiple edits then undo
  // Then: undo only reaches back to edit floor, not earlier library steps
});
```

**Dart test:** create `app/test/edit/modified_groups_test.dart`

```dart
test('modifiedGroupsReturnsGroupsChangedFromImport', () {
  // Given: recipe with light.exposure changed from import state
  // Then: modifiedGroups contains "light"
});
```

### Green — Implement

1. **Add `engine_execute` command registry** (Phase 0 foundation) so every edit goes through one JSON id. Dart `RecipeController.update()` calls `engine_execute("develop.set", {"control": "...", "value": ...})` instead of direct FFI per parameter.

2. **Add edit floor** (`apps/lightcraft-android/src/lib.rs:444-449`, `edit_floor: Mutex<Option<usize>>`): when a photo is opened in the editor, record `undo_dropped + undo.len()`; Undo/Redo within the editor only reach back to that floor. Dart: `RecipeController` tracks `historyFloor` set when photo opens.

3. **Add `begin_adjustment`/`end_adjustment`** (LightCraft lib.rs:796-804): slider drag = one undo step on commit. Dart: wrap drag sequences.

4. **Add `modified_groups` analog**: Dart function comparing current recipe against import-state recipe per settings group (Light, Color, Optics, Geometry, etc.) for "Copy Settings → Modified" UI.

5. **Add "paste from previous"**: `render_previous_thumbnail` analog — compute previous photo's settings partial by groups, apply to current (LightCraft lib.rs:777-792).

6. **Dart side:** `recipe_controller.dart` — route all parameter updates through `engine_execute`; add `historyFloor`, `beginAdjustment`/`endAdjustment`, `modifiedGroups`, `pasteFromPrevious`.

### Refactor
- Keep `recipeControllerProvider` as single source of truth; it becomes the thin Dart wrapper over `engine_execute`.
- Undo/Redo history in `HistoryTree` maps to LightCraft's undo/redo stacks with edit floor.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test engine_execute
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/edit/command_registry_test.dart
flutter test test/edit/modified_groups_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for engine_execute develop.set command.
- `flutter test` passes for command registry and modified groups tests.
- `RecipeController.update()` routes through `engine_execute("develop.set", ...)`.
- Edit floor set on photo open; Undo/Redo respects floor.
- `modifiedGroups()` returns groups changed from import state.
- `flutter analyze` clean.

---

## Phase 6: Decode / Memory Budgets — Level Selection + Denoise Twin + Disk Cache

### Goal
Bound memory, cache thumbnails/previews on disk, decode at appropriate level (thumb/preview/full). Mirror LightCraft's `SourceLevel`, `THUMB_SIZES`, `DecodedSource`, `Twin`, memory budgets, `set_memory_budget`.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/engine/src/media/source.rs:68-83` — `THUMB_SOURCE_BYTES=384MiB`, `RENDERED_MEM_BYTES=128MiB`, `DISK_CACHE_BYTES=2GiB`, `DISK_CACHE_PER_PHOTO=512KiB`, `default_disk_cache_bytes(photos)`
- `/tmp/opencode/lightcraft-android/crates/engine/src/media/source.rs:174-183` — `SourceLevel::{Thumb(512),Preview(2560),Full(MAX)}`, `for_size()` auto-selection
- `/tmp/opencode/lightcraft-android/crates/engine/src/media/source.rs:115-152` — `FileLoader`/`ReducedLoader`/`PreviewLoader`/`PairLoader` type aliases: decode once, develop twice (plain + denoised)
- `/tmp/opencode/lightcraft-android/crates/engine/src/media/source.rs:154-230` — `DecodedSource { image, info, camera_tone, denoised: Option<Arc<Twin>>, camera_profile, outliers, from_proxy, reduced }`; `Twin` memoizes denoise mixes per thousandths amount (`image_for(amount)`)
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1306-1308` — `set_memory_budget(megabytes)`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/raw.rs` — `clear_raw_decode_cache`, `raw_dimensions`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/decode.rs` — JPEG dims/decode/ROI
- `/home/prit_vasani/projects/adobe/app/rust/src/preview.rs` — resident store with `Arc<[u8]>` source (no re-decode per bake)
- AGENTS.md: HEIC/AVIF — ISO-BMFF embedded JPEG preview extraction with strict validation; export packages conformant ISO-BMFF

### Red — Write failing tests first

**Rust test:** create `app/rust/src/decode/decode_level_test.rs`

```rust
// test: decode_level_returns_thumb_for_small_target
// given a photo and target long edge 256, returns SourceLevel::Thumb

// test: decode_level_returns_preview_for_medium_target
// given target long edge 1024, returns SourceLevel::Preview

// test: decode_level_returns_full_for_large_target
// given target long edge 4000, returns SourceLevel::Full
```

**Rust test:** `app/rust/src/raw/denoise_twin_test.rs`

```rust
// test: denoise_twin_image_for_memoizes_per_amount
// same amount returns cached mix, different amount creates new mix
```

**Rust test:** `app/rust/src/api/engine.rs`

```rust
// test: engine_set_memory_budget_returns_current_budget
let before = set_memory_budget(512);
assert_eq!(before, 512);
```

**Dart test:** create `app/test/decode/decode_level_test.dart`

```dart
test('decodeLevel selects thumb for small targets', () {
  expect(decodeLevel(256), DecodeLevel.thumb);
});
```

### Green — Implement

1. **Add decode level selection** in `app/rust/src/api/decode.rs`: `decode_level(path, target_long) → (RgbaImage, SourceLevel)` returning Thumb(512)/Preview(2560)/Full. Cache by path + settings hash.

2. **Add memory budget**: `set_memory_budget(mb)` in `app/rust/src/api/engine.rs`; enforce in resident store (evict oldest handles when over budget) and disk cache (LightCraft `DISK_CACHE_BYTES`/`DISK_CACHE_PER_PHOTO`).

3. **Add denoised-twin caching** (`app/rust/src/raw.rs` or new `app/rust/src/denoise.rs`): `Twin` struct with `image: Arc<Rgb32f>`, memoized mix per amount. `image_for(amount)` blend.

4. **Confirm HEIF/HEIC**: verify `crates/codecs`/ApertureX `decode`/`heic` support; add `decode_heic` if missing.

### Refactor
- Memory budget enforcement must not evict the currently-edited photo's resident buffer.
- Disk cache path follows LightCraft's per-photo budget model.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test decode_level
cargo test denoise_twin
cargo test engine_set_memory_budget
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/decode/decode_level_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for decode level, denoise twin, memory budget tests.
- `flutter test` passes for Dart decode level test.
- Decode returns appropriate level (Thumb/Preview/Full) based on target size.
- Memory budget enforced; denoise twin memoizes mixes.
- HEIF/HEIC support confirmed or stubbed with clear error.
- `flutter analyze` clean.

## Phase 7: Query APIs — Photos, Library, Crop, Tone Curve, WB, Presets, Profiles

### Goal
Expose the read-side query APIs that Dart UI needs: photo/library listings, crop/geometry mappings, tone curve evaluation, white balance modes, develop presets, color profiles, and spot/mask queries. Mirror LightCraft's `photos()`, `photo()`, `library_overview()`, `crop_frame()`, `view_geometry()`, `tone_curve()`, `white_balance_modes()`, `presets()`, `profiles()`, `spots()`, `masks()`.

### Context files to read
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:549-577` — `photos()`, `photo()`, `active_photo()`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:634-687` — `library_overview()`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:689-738` — `presets()`, `apply_preset()`, `render_preset_thumbnail`, `profiles()`, `render_profile_thumbnail`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:739-792` — `render_reset_thumbnail`, `render_previous_thumbnail`, `modified_groups()`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1106-1164` — `upright_guides()`, `guide_point()`, `crop_frame()`, `view_geometry()`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1167-1225` — `spots()`, `masks()`, `selected_mask()`, `tone_curve()`, `selected_spot()`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1350-1371` — `white_balance_modes()`, `point_curve()`, `enum_id()`
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/curves.rs` — `all_presets()`, `matching_preset()`, `ParametricCurve`
- `/tmp/opencode/lightcraft-android/crates/develop/src/controls.rs` — `CONTROLS`, `ControlSpec`, `Section`, `Track`
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe.dart` — `EditRecipe` already has curves, HSL, grading wheels
- `/home/prit_vasani/projects/adobe/app/lib/edit/tone_curve.dart` — Dart `ToneCurve` model
- `/home/prit_vasani/projects/adobe/app/rust/src/api/color.rs` — `ColorParams`, `CurveParams` (if exists)

### Red — Write failing tests first

**Rust test:** create `app/rust/src/api/query_test.rs`

```rust
// test: tone_curve_evaluates_parametric_points
let curve = ToneCurveInfo::parametric(...);
assert_eq!(curve.len(), CURVE_SAMPLES);

// test: white_balance_modes_returns_preset_list
let modes = white_balance_modes();
assert!(modes.iter().any(|m| m.id == "asShot"));

// test: presets_returns_builtin_and_user
let presets = presets();
assert!(!presets.is_empty());
```

**Dart test:** create `app/test/query/tone_curve_test.dart`

```dart
test('pointCurve returns sampled parametric curve', () {
  // given control points
  // then returns CURVE_SAMPLES (129) values in 0..1
});
```

### Green — Implement

1. **Add `tone_curve(id) → ToneCurveInfo`** in `app/rust/src/api/` — evaluate master/red/green/blue point curves + parametric curve at `CURVE_SAMPLES=129` evenly spaced inputs, plus preset matching (`matching_preset`) and preset name list (`all_presets`). Mirror LightCraft `MobileSession::tone_curve` (lib.rs:1228).

2. **Add `white_balance_modes() → Vec<Choice>`** — WB preset modes (As Shot, Auto, Daylight, Cloudy, etc.) with Kelvin/tint values. Mirror LightCraft `white_balance_modes()` (lib.rs:1352).

3. **Add `point_curve(points, samples)`** — evaluate a monotone curve through control points at `samples` inputs. Mirror LightCraft `point_curve` (lib.rs:1360).

4. **Add `presets() → Vec<PresetInfo>`** and `profiles() → Vec<ProfileEntry>` — built-in then user presets/profiles. Mirror LightCraft `presets()`/`profiles()`.

5. **Add `apply_preset(id, amount)`** — apply a preset at a percentage amount to the edited photo. Mirror LightCraft `apply_preset`.

6. **Add `crop_frame(id) → CropFrame`**, `view_geometry(id) → ViewGeometry`, `upright_guides(id)`, `guide_point(id, x, y)` — crop/geometry query APIs for the crop tool. Mirror LightCraft `crop_frame`, `view_geometry`, `upright_guides`, `guide_point`.

7. **Add `spots(id) → Vec<SpotInfo>`**, `masks(id) → Vec<MaskInfo>`, `selected_spot()`, `selected_mask()` — retouch/mask query APIs. Mirror LightCraft `spots`/`masks`.

8. **Add `photos()`, `photo(id)`, `library_overview()`, `open_photo(id)`, `active_photo()`** — library/photo query APIs. Mirror LightCraft `photos`/`photo`/`library_overview`/`open_photo`/`active_photo`.

9. **Dart side:** Create Dart models `ToneCurveInfo`, `PresetInfo`, `ProfileEntry`, `Choice`, `CropFrame`, `ViewGeometry`, `SpotInfo`, `MaskInfo`, `PhotoInfo`, `LibraryOverview` in `app/lib/edit/`. Wire UI panels (Curve, Color WB, Presets, Profiles, Crop, Masking, Spots) to call these query APIs.

### Refactor
- `CURVE_SAMPLES = 129` constant shared between Dart and Rust.
- Tone curve evaluation must be deterministic and match between preview (Rust) and export (Rust) so preview == export.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test tone_curve
cargo test white_balance_modes
cargo test presets
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/query/tone_curve_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for tone curve, WB modes, presets tests.
- `flutter test` passes for Dart tone curve test.
- Tone curve, WB modes, presets, profiles, crop/geometry, spots/masks queries all exposed via FFI.
- Dart models created for all query result types.
- `flutter analyze` clean.

---

## 7. Execution Checklist (per agent)

Before starting any phase:
- [ ] Read all "Context files to read" for that phase.
- [ ] Write failing tests first (Red).
- [ ] Run tests to confirm they fail.
- [ ] Implement minimum to pass (Green).
- [ ] Run `cargo fmt` and `cargo clippy --all-targets -- -D warnings`.
- [ ] Run `flutter analyze`.
- [ ] Run all phase tests (`cargo test <phase>`, `flutter test test/<phase>/`).
- [ ] Refactor while keeping tests green.
- [ ] Update this plan's Definition of Done when complete.

### Command reference (run from `/home/prit_vasani/projects/adobe/app`)

```sh
# Dart side
flutter pub get
flutter analyze
flutter test
flutter test test/<phase>/

# Rust side
cd ../rust
cargo test
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test <phase>

# Bridge regeneration (after changing rust/src/api/*)
flutter_rust_bridge_codegen generate

# Full CI-style verification
flutter analyze && flutter test && (cd rust && cargo test && cargo fmt --check && cargo clippy --all-targets -- -D warnings)
```

### Order of execution
Phase 0 → Phase 1 → Phase 2 → Phase 3 → Phase 4 → Phase 5 → Phase 6 → Phase 7 → Phase 8 → Phase 9 → Phase 10 → Phase 11 → Phase 12 → Phase 13. Do not skip phases; each depends on the previous.

---

## Phase 8: Import & Library Management — Import, Duplicates, Albums, Ratings, Keywords, Metadata

### Goal
Expose the library management APIs that Dart UI needs: importing photos with duplicate detection, album organization, ratings/flags, keywords, and metadata editing. Mirror LightCraft's `import()`, `ImportReport`, `photos()`, `library_overview()`, album/facet queries, and metadata write paths.

### Context files to read
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:896-924` — `import(paths, move_files, import_duplicates) → ImportReport`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:412-422` — `ImportReport { imported, duplicates, existing, failed }`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:549-577` — `photos()`, `photo()`, `active_photo()`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:634-687` — `library_overview()` with albums, cameras, keywords, people, places facets
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:926-996` — `discard_photo()`, `delete_permanently()`
- `/tmp/opencode/lightcraft-android/crates/engine/src/lib.rs` — `Catalog`, `Filter`, `Sort`, `LibrarySource`, `Album`, `Photo`
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe.dart` — `EditRecipe` (already has most edit fields)
- `/home/prit_vasani/projects/adobe/app/lib/features/editor/editor_screen.dart` — editor flow

### Red — Write failing tests first

**Rust test:** create `app/rust/src/api/import_test.rs`

```rust
// test: import_rejects_relative_path
// import() with relative dir returns Library error

// test: import_report_structure
// ImportReport has imported, duplicates, existing, failed fields
```

**Dart test:** create `app/test/library/import_test.dart`

```dart
test('import returns report with imported and failed counts', () {
  // given import call with valid and invalid paths
  // then report contains imported ids and failed path:why pairs
});
```

### Green — Implement

1. **Add `import(paths, move_files, import_duplicates) → ImportReport`** in `app/rust/src/api/` — add files to library with optional move to `Originals/`, duplicate detection by content hash, failed file reporting. Mirror LightCraft `MobileSession::import` (lib.rs:896).

2. **Add `ImportReport` Dart model** — `imported: List<int>`, `duplicates: int`, `existing: List<int>`, `failed: List<String>`.

3. **Add `photos()` / `photo(id)`** — library photo listing with `PhotoInfo` (file_name, format, raw, width, height, captured, rating, flag, title, camera, lens, aspect, imported, modified).

4. **Add `library_overview()`** — counts (all, edited, unedited, recently_added, deleted) plus albums, cameras, keywords, people, places facets.

5. **Add rating/flag/set metadata** — `photo.rate(id, rating)`, `photo.flag(id, flag)`, `photo.setMeta(id, title, caption, keywords, copyright, ...)`.

6. **Add album management** — `album.create(name)`, `album.addPhotos(albumId, photoIds)`, `album.removePhotos`, album list with counts.

7. **Add keywords** — `keyword.add`, `keyword.remove`, keyword list with counts.

8. **Add discard/delete** — `discard_photo(id)`, `delete_permanently(ids)` with file removal when library holds the original.

9. **Dart side:** Create Dart models `PhotoInfo`, `LibraryOverview`, `AlbumInfo`, `Facet`, `ImportReport` in `app/lib/library/`. Wire Import sheet, album panel, rating/flag controls, metadata editor to these APIs.

### Refactor
- Import duplicate detection uses content hash (not just filename) to match LightCraft behavior.
- Failed imports report `path: why` pairs for user-facing error display.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test import
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/library/import_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for import tests.
- `flutter test` passes for Dart import test.
- Import supports move/copy, duplicate detection, failed file reporting.
- Library photo listing, overview with facets, album management, rating/flag/metadata editing exposed.
- Dart models for all library types created.
- `flutter analyze` clean.

## Phase 9: Color & Tone Engineering — Tone Curve, HSL Mixer, Color Grading, Point Color, Vibrance

### Goal
Implement the full Lightroom-aligned color pipeline: parametric tone curve sliders, point curves per channel, HSL color mixer with OkLCh band weights, 4-way color grading with balance/blending, vibrance with skin-tone protection, and Point Color per-sample range adjustments. Mirror LightCraft's `crates/develop/src/settings.rs` (Hsl, Mixer, Wheel, ColorGrading, PointColor), `crates/pipeline/src/colorops.rs` (band_hues, band_weights, ColorOps, WheelK, PointK, grade, vibrance), and `crates/engine/src/cmd/color.rs` (develop.curve, develop.wb, pointColor.pick).

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/develop/src/settings.rs:406-557` — `Hsl`, `Mixer` (8 bands), `MIXER_BANDS`, `MIXER_HUES`, `Wheel`, `ColorGrading`, `PointColor`
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/colorops.rs` — `band_hues()`, `oklch_hue_of_srgb_hue()`, `band_weights()`, `ColorOps`, `WheelK`, `PointK`, `vibrance()`, `grade()`, `apply()`
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/color.rs` — `develop.curve`, `develop.wb`, `pointColor.pick`, `develop.targeted`
- `/tmp/opencode/lightcraft-android/crates/develop/src/controls.rs` — control specs for `curve.highlights/lights/darks/shadows`, `mixer.<band>.hue/sat/lum`, `grading.*.hue/sat/lum`, `grading.blending`, `grading.balance`
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe.dart` — `EditRecipe` already has `masterCurve/redCurve/greenCurve/blueCurve`, `hsl` (24 values), `gradeShadow*/gradeMid*/gradeHighlight*`, `gradeBlending`, `gradeBalance`, `pointColors`
- `/home/prit_vasani/projects/adobe/app/rust/src/color.rs` — `GradeParams` already has grade_shadow/mid/highlight hue/sat/lum, blending, balance; missing `grade_global_*` fields
- `/home/prit_vasani/projects/adobe/app/rust/src/api/color.rs` — `ColorParams`, `CurveParams` (if exists)

### Red — Write failing tests first

**Rust test:** create `app/rust/src/color/band_weights_test.rs`

```rust
// test: band_weights_partition_of_unity
// for all 360 hue angles, sum of 8 weights == 1.0

// test: band_weights_at_center
// at exact band centre, that band's weight ~1.0
```

**Rust test:** `app/rust/src/color/grade_test.rs`

```rust
// test: grade_global_wheel_applies_to_all_pixels
// global wheel weight is always 1.0 regardless of lightness

// test: grade_balance_shifts_split
// balance moves shadow/mid/highlight split centre
```

**Dart test:** create `app/test/color/hsl_mixer_test.dart`

```dart
test('hslMixer8Bands has 24 values', () {
  expect(EditRecipe.neutral.hsl.length, 24);
});
```

### Green — Implement

1. **Add `grade_global_*` fields to `GradeParams`** in `app/rust/src/color.rs` — `grade_global_hue`, `grade_global_sat`, `grade_global_lum`. Currently GradeParams has shadow/mid/highlight but no global wheel.

2. **Implement HSL mixer with OkLCh band weights** in `app/rust/src/color.rs` or new `app/rust/src/hsl.rs`:
   - 8 band centre hues: `[0, 30, 60, 120, 180, 225, 270, 315]` degrees → OkLCh hue radians
   - `band_weights(h)` — raised cosine partition of unity across 8 bands
   - Per-pixel apply: hue rotation `h += dh * chroma_w`, chroma scale `c *= (1+ds)`, lightness `l += dl * chroma_w * sqrt(l)`

3. **Implement vibrance with skin-tone protection** — Adobe-style vibrance that protects warm/skin hues. Mirror LightCraft's `vibrance()` in `colorops.rs`.

4. **Implement Point Color** — up to 8 samples, each with OkLCh target `(l, c, h)`, adjustment box `(dh, sat, dl)`, variance, half-widths `(wh, wc, wl)`. Per-pixel weight-based application.

5. **Implement parametric tone curve sliders** — `curve.highlights`, `curve.lights`, `curve.darks`, `curve.shadows` (−100..100) that modify the parametric curve region strengths, in addition to point curves.

6. **Update `ExportSpec` and `PreviewBaseSpec`** to include the new color grading global wheel fields.

7. **Dart side:** `recipe.dart` already has the schema. `recipe_controller.dart` — add `setGradeGlobalWheel(zone, ...)` including global zone, `setPointColor(index, sample)`, `setHslBand(band, hue/sat/lum)`.

### Refactor
- HSL bands use OkLCh hue space (not raw HSV degrees) — critical for perceptual correctness.
- Band weights partition of unity must hold exactly (test over 360°).
- Vibrance protects skin tones (warm orange hues) from clipping.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test band_weights
cargo test grade
cargo test vibrance
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/color/hsl_mixer_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for band_weights, grade, vibrance tests.
- `flutter test` passes for Dart HSL mixer test.
- HSL mixer uses OkLCh band weights with partition of unity.
- Color grading has 4 wheels (shadows/midtones/highlights/global) + balance/blending.
- Point Color supports up to 8 per-sample range adjustments.
- Parametric tone curve sliders (highlights/lights/darks/shadows) implemented.
- `flutter analyze` clean.

---

## Phase 10: Geometry & Optics Engineering — Upright, Manual Transform, Lens Profiles, Defringe, Vignette Stages, Grain

### Goal
Implement the full geometry and optics pipeline: Upright modes (off/auto/guided/level/vertical/full), guided upright with up to 4 user-drawn guides, manual transform sliders (vertical/horizontal keystone, rotate, aspect, scale, offset_x/y), embedded lens profiles (DNG opcodes + lensfun database), automatic lateral CA estimation, defringe (purple/green hue ranges), two-stage vignette (lens-correction + post-crop), and film grain (value + crystal). Mirror LightCraft's `crates/pipeline/src/{geometry,transform,upright,straighten,optics,finish}.rs`, `crates/engine/src/lens_profiles.rs`, `crates/develop/src/settings.rs` (Geometry, Crop, Optics, Vignette, Grain).

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/geometry.rs` — `Frame`, coordinate mapping, sampling chain
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/transform.rs` — `manual()` homography (vertical/horizontal keystone, rotate, aspect, scale, offset_x/y)
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/upright.rs` — `Upright` enum, `solve()` for Auto/Level/Vertical/Full/Guided, `solve_guided()` with up to 4 guides, segment detection, vanishing points
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/straighten.rs` — auto straighten (plumb lines, horizon, long lines)
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/optics.rs` — `Warp`, distortion/vignetting/CA sliders, `estimate_lateral_ca()`, embedded lens warps/vignettes
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/finish.rs` — `FinishParams`, `Vig` (post-crop vignette), `GrainModel` (value + crystal), tone curves
- `/tmp/opencode/lightcraft-android/crates/engine/src/lens_profiles.rs` — lensfun database, `lookup()`, `use_dir()`, crop factor logic
- `/tmp/opencode/lightcraft-android/crates/develop/src/settings.rs` — `Geometry`, `Crop`, `Optics`, `Vignette`, `Grain`, `Upright` enums
- `/home/prit_vasani/projects/adobe/app/rust/src/geometry.rs` — `GeometrySpec` already has flip/turns/crop/perspective/skew; missing vertical/horizontal/aspect/scale/offset_x/y
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe.dart` — `EditRecipe` already has rotation/flipH/flipV/straighten/crop/perspectiveX/Y/skewX/Y; missing vertical/horizontal/aspect/scale/offset_x/y

### Red — Write failing tests first

**Rust test:** create `app/rust/src/geometry/upright_test.rs`

```rust
// test: upright_solve_level_returns_rotation
// given horizontal lines, level mode returns a rotation homography

// test: upright_solve_guided_with_4_guides
// given 4 guides forming a rectangle, guided mode returns full rectification
```

**Rust test:** `app/rust/src/optics/defringe_test.rs`

```rust
// test: defringe_purple_range_desaturates
// purple fringe pixels are desaturated toward luminance
```

**Dart test:** create `app/test/geometry/upright_test.dart`

```dart
test('uprightModes has 6 values', () {
  expect(UprightMode.values.length, 6);
});
```

### Green — Implement

1. **Extend `GeometrySpec`** in `app/rust/src/geometry.rs` — add `vertical`, `horizontal`, `aspect`, `scale`, `offset_x`, `offset_y` fields. Currently has flip/turns/crop/perspective/skew.

2. **Implement `manual()` homography** in `app/rust/src/transform.rs` (new file) — compose vertical/horizontal keystone (virtual camera rotation K·R·K⁻¹), rotate, aspect (non-uniform y-scale), scale, offset_x/y. Mirror LightCraft `transform.rs`.

3. **Implement Upright solver** in `app/rust/src/upright.rs` (new file) — `Upright` enum (Off/Auto/Guided/Level/Vertical/Full), `solve()` with segment detection and vanishing points, `solve_guided()` with up to 4 guides.

4. **Implement auto straighten** — plumb lines, horizon, long-lines cues. Mirror LightCraft `straighten.rs`.

5. **Implement lens profiles** — `EmbeddedLens` struct with DNG warp opcodes (`WarpRectilinear`, `WarpRectilinear2`, `FixVignetteRadial`), lensfun database lookup, crop factor logic. Mirror LightCraft `lens_profiles.rs` and `optics.rs` embedded lens handling.

6. **Implement automatic lateral CA estimation** — `estimate_lateral_ca()` — sub-pixel edge profile matching on strong radially-oriented green edges.

7. **Implement defringe** — purple/green hue ranges (OkLab hue degrees), strength, radius, hue weight with feather. Mirror LightCraft `defringe_params()` and `defringe()`.

8. **Implement two-stage vignette** — lens-correction-stage vignette (`vig_stops`, `vig_power`) + post-crop vignette (`Vig` with amount/start/width/aspect_mix/power/highlights/style). Mirror LightCraft `optics.rs` `Warp` and `finish.rs` `Vig`.

9. **Implement film grain** — value grain (V1-V3, two octaves) + crystal grain (V4+, resolution-independent). Mirror LightCraft `finish.rs` `GrainModel` and `crystal.rs`.

10. **Dart side:** `recipe.dart` — add `vertical`, `horizontal`, `aspect`, `scale`, `offsetX`, `offsetY` fields. `recipe_controller.dart` — setters for each. Upright mode selector UI with guided guide drawing.

### Refactor
- Geometry transforms compose as: first Upright, then manual Transform sliders (LightCraft `perspective()` = manual ∘ upright).
- All geometry happens in a single resample (no intermediate round-trips).
- Defringe hue ranges are OkLab degrees, not HSV degrees.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test upright
cargo test defringe
cargo test transform_manual
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/geometry/upright_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for upright, defringe, transform tests.
- `flutter test` passes for Dart upright test.
- Upright modes: off/auto/guided/level/vertical/full with guided upright (4 guides).
- Manual transform: vertical/horizontal keystone, rotate, aspect, scale, offset_x/y.
- Lens profiles: embedded DNG opcodes + lensfun database fallback.
- Defringe: purple/green hue ranges with feather and strength.
- Two-stage vignette: lens-correction + post-crop with HighlightPriority/ColorPriority/PaintOverlay styles.
- Film grain: value + crystal.
- `flutter analyze` clean.

---

## Phase 11: Noise Reduction & Defringe — Classical NR, Joint Colour NR, Dust/Blemish Detection

### Goal
Implement the full noise reduction stack: classical luminance/chroma NR (guided filter + chroma blur), joint colour NR (V6+, dyadic diffusion, speck brake, pilot), AI denoise Twin blend, dust spot detection, and face blemish detection. Mirror LightCraft's `crates/pipeline/src/local.rs` (nr_params, apply_nr, nrc_params), `crates/pipeline/src/nrc_joint.rs` (speck brake, pilot, dyadic diffusion), `crates/denoise/` (Twin blend, product), `crates/pipeline/src/dust.rs`, `crates/pipeline/src/blemish.rs`.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/local.rs:439-600` — `NrLum`, `NrColor`, `nr_params()`, `nr_radius()`, `apply_nr()`, `nrc_params()`, `denoise()` dispatcher
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/nrc_joint.rs` — `SpeckBrake`, `NrcParams`, `NrcPass`, dyadic diffusion, tolerance, strength
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/dust.rs` — dust spot detection (luminance, detail, texture, blob analysis)
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/blemish.rs` — face blemish detection (YuNet, skin mask, candidate scoring)
- `/tmp/opencode/lightcraft-android/crates/denoise-core/src/product.rs` — `Twin`, `blend()` (base + (denoised−base)·amount)
- `/tmp/opencode/lightcraft-android/crates/engine/src/media/source.rs` — `Twin` struct, `image_for()` memoization per thousandths
- `/tmp/opencode/lightcraft-android/crates/develop/src/settings.rs` — `nr_luminance`, `nr_detail`, `nr_color`, `nr_color_detail`, `nr_color_smoothness`, `enhance.denoise`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/raw.rs` — `clear_raw_decode_cache`, `raw_dimensions` (denoise cache related)
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe.dart` — `EditRecipe` has `denoiseLuma`, `denoiseChroma`, `aiDenoise` fields

### Red — Write failing tests first

**Rust test:** create `app/rust/src/nr/classical_nr_test.rs`

```rust
// test: luminance_nr_guided_filter
// edge-aware smoothing preserves edges while reducing noise

// test: chroma_blur_preserves_luminance
// chroma NR doesn't change Y
```

**Rust test:** `app/rust/src/nr/joint_nr_test.rs`

```rust
// test: joint_nr_dyadic_diffusion_two_passes
// fine pass then coarse pass (sigma*3)

// test: speck_brake_removes_isoluminant_specks
// compact color specks are removed
```

**Dart test:** create `app/test/nr/denoise_test.dart`

```dart
test('denoiseTwin blends plain and denoised', () {
  // amount=0 → plain, amount=1 → denoised, amount=0.5 → 50/50 mix
});
```

### Green — Implement

1. **Implement classical luminance NR** — guided filter on log-luminance, multiplicative blend in linear space. Parameters: `nr_luminance` (strength), `nr_detail` (detail preservation via eps).

2. **Implement classical chroma NR** — Gaussian blur of chromaticity (r/Y, b/Y), mix back with original luminance preserved. Parameters: `nr_color`, `nr_color_detail`, `nr_color_smoothness`.

3. **Implement `nr_radius()`** — minimum 1.0 px floor, faded blend weight below that.

4. **Implement joint colour NR** — speck brake, pilot edge-aware pre-smoothing, dyadic diffusion (two passes: sigma, sigma*3), tolerance-based edge sensitivity, strength ramp. Only at process V6+.

5. **Implement AI denoise Twin blend** — `blend(base, denoised, amount)` = base + (denoised−base)·amount, memoized per thousandths of amount.

6. **Implement dust spot detection** — luminance + detail + texture analysis, blob analysis (size, roundness, fill), cap at 60 spots. Mirror LightCraft `dust.rs`.

7. **Implement face blemish detection** — requires YuNet face boxes + landmarks, skin mask ellipse, dark/redder candidate scoring, max 6 per face. Mirror LightCraft `blemish.rs`.

8. **Dart side:** `recipe.dart` already has `denoiseLuma`, `denoiseChroma`, `aiDenoise`. `recipe_controller.dart` — denoise setters. Dust/blemish auto-detect buttons in retouch panel.

### Refactor
- Classical NR and joint NR are mutually exclusive at render time (V6+ uses joint for colour, classical for luminance).
- Twin blend happens once before the entire develop pipeline.
- Dust/blemish detection runs on a preview-scale image, not full resolution.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test classical_nr
cargo test joint_nr
cargo test denoise_twin
cargo test dust_detection
cargo test blemish_detection
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/nr/denoise_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for classical NR, joint NR, Twin blend, dust, blemish tests.
- `flutter test` passes for Dart denoise test.
- Luminance NR (guided filter) + chroma NR (blur) implemented.
- Joint colour NR (dyadic diffusion, speck brake, pilot) at V6+.
- AI denoise Twin blend memoized per thousandths.
- Dust spot detection (≤60 spots) and face blemish detection (≤6 per face).
- `flutter analyze` clean.

---

## Phase 12: Mask Effects & Presets — Named Effects, Brush Settings, Import/Export

### Goal
Implement the mask effects preset system: named local-adjustment presets with brush settings, field filtering (which sliders to apply), favorite/star, groups, amount on/off, and import/export (.lrtemplate, .xmp, .lceffect). Mirror LightCraft's `crates/engine/src/cmd/mask_effects.rs` (MaskEffect, BrushSettings, apply, save/load, CRUD commands) and `crates/engine/src/cmd/mask_effect_files.rs` (import/export).

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/mask_effects.rs` — `MaskEffect`, `BrushSettings`, `FIELDS` (18 local sliders), `apply()`, `new_mask_adjust()`, `matching_effect()`, command specs
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/mask_effect_files.rs` — import/export of Lightroom presets
- `/tmp/opencode/lightcraft-android/crates/develop/src/settings.rs` — `LocalAdjustments` (22 fields including amount)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/mask.rs` — `MaskLayer` already has `params: ColorParams`, `amount`, `join_op`, `group_id`; missing brush settings, effect preset system
- `/home/prit_vasani/projects/adobe/app/lib/edit/adjustment_layer.dart` — `AdjustmentLayer` already exists; missing effect preset reference

### Red — Write failing tests first

**Rust test:** create `app/rust/src/mask/effect_test.rs`

```rust
// test: mask_effect_apply_filters_by_fields
// when fields is non-empty, only those sliders are copied

// test: mask_effect_with_amount_sets_mask_amount
// with_amount=true overwrites the target mask's amount
```

**Dart test:** create `app/test/mask/effect_test.dart`

```dart
test('maskEffect has name, adjust, group, favorite, fields', () {
  // MaskEffect Dart model has all required fields
});
```

### Green — Implement

1. **Define `MaskEffect` struct** in `app/rust/src/mask/effects.rs` (new file):
   ```rust
   pub struct MaskEffect {
       pub name: String,
       pub adjust: LocalAdjustments,
       pub group: String,
       pub favorite: bool,
       pub fields: Vec<String>,       // which sliders to apply; empty = all
       pub with_amount: bool,         // whether to set mask amount too
       pub brush: Option<BrushSettings>,
       pub extra: Map<String, Value>, // imported settings with no slider
   }
   ```

2. **Define `BrushSettings`**:
   ```rust
   pub struct BrushSettings {
       pub size: f64,      // fraction of long edge
       pub feather: f64,   // 0..100
       pub flow: f64,      // 1..100
       pub density: f64,   // 1..100
       pub auto_mask: bool,
   }
   ```

3. **Implement `MaskEffect::apply()`** — copy effect's sliders onto a mask's `LocalAdjustments`. If `fields` is empty, copy all; if non-empty, copy only named fields. Respect `with_amount` for the mask's `amount` field.

4. **Implement `new_mask_adjust()`** — when creating a new mask of a given tool kind, start with the last effect applied to that tool kind (carry-over behavior).

5. **Implement `matching_effect()`** — name the effect that a mask's adjustments match (full presets before partial ones).

6. **Implement CRUD commands** — `mask.effects` (list), `mask.applyEffect`, `mask.saveEffect`, `mask.updateEffect`, `mask.renameEffect`, `mask.duplicateEffect`, `mask.deleteEffect`, `mask.favoriteEffect`, `mask.setEffectGroup`, `mask.toolEffect`.

7. **Implement import/export** — read/write Lightroom preset formats (.lrtemplate, .xmp, .lceffect). Mirror LightCraft `mask_effect_files.rs`.

8. **Dart side:** `adjustment_layer.dart` — add `effectId: String?`, `brush` settings. Masking panel — Effect dropdown with named presets, favorite star, group selector, import/export buttons.

### Refactor
- `fields` filtering allows partial preset application (e.g. only exposure+contrast, leaving color untouched).
- Brush settings are separate from adjustment sliders — they only affect the brush tool, not the mask's local adjustments.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test mask_effect
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/mask/effect_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for mask effect tests.
- `flutter test` passes for Dart mask effect test.
- Mask effects: named presets with local adjustments, brush settings, fields filtering, favorite, groups.
- CRUD commands for effects (list/save/update/rename/delete/favorite/group).
- Import/export of Lightroom preset formats.
- Dart `AdjustmentLayer` has `effectId` and brush settings.
- `flutter analyze` clean.

---

## Phase 13: Advanced Features — Auto Tone, B&W Treatment, HDR Edit, Process Version, XMP Sidecar, Before/After, Copy/Paste Groups, Camera Profiles, Range/Depth Masks, Object/Prompt Masks, Brush Pressure, Red Eye

### Goal
Implement the remaining Lightroom-aligned features that ApertureX's `EditRecipe` schema already anticipates but the Rust engine doesn't yet apply: auto tone/auto settings, black & white treatment, HDR editing controls (not just export), process version with migration, XMP sidecar read/write, before/after views, copy/paste settings groups, camera profile (.dcp/.cube) import, range/depth masks, object/prompt masks (SAM), brush pressure sensitivity and auto-mask (stylus support per AGENTS.md), and red eye correction.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/develop.rs` — `develop.auto`, `develop.treatment`, `develop.hdr`, `develop.merge`, `develop.sync`, `develop.paste`, `develop.pastePrevious`
- `/tmp/opencode/lightcraft-android/crates/develop/src/settings.rs` — `Treatment` enum (Color/B&W), `HDR` struct, `Process` enum (V1-V7), `EmbeddedLens`, `CameraColor`, `SourceInfo`
- `/tmp/opencode/lightcraft-android/crates/develop/src/controls.rs` — control specs for `treatment`, `hdr.*`, `bw.<band>`, `redeye.*`
- `/tmp/opencode/lightcraft-android/crates/develop/src/presets.rs` — `SettingsGroup` enum, `extract_groups()`, `apply_partial()`, `deep_merge()`
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/color.rs` — `pointColor.pick`, `develop.wbPick`, `develop.targeted`
- `/tmp/opencode/lightcraft-android/crates/engine/src/xmp.rs` — XMP sidecar read/write
- `/tmp/opencode/lightcraft-android/crates/engine/src/sidecar.rs` — `XmpPrefs`, auto-write
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/finish.rs` — tone curves, gamut mapping (B&W conversion)
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/masks.rs` — `DepthRange`, `Object`, `Prompt` mask shapes
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/dust.rs` / `blemish.rs` — brush pressure, auto-mask concepts
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe.dart` — `EditRecipe` has `treatment`, `hdr`, `pointColors`, `doubleExposure`, `calibration*` fields
- `/home/prit_vasani/projects/adobe/app/rust/src/api/color.rs` — `ColorParams`, `CurveParams`

### Red — Write failing tests first

**Rust test:** create `app/rust/src/advanced/auto_tone_test.rs`

```rust
// test: auto_tone_returns_balanced_values
// given a test image, auto tone returns exposure/contrast/highlights/shadows/whites/blacks

// test: auto_bw_mix_returns_8_values
// auto B&W mix returns 8 band luminance values
```

**Rust test:** `app/rust/src/advanced/treatment_test.rs`

```rust
// test: treatment_toggle_switches_color_bw
// toggling treatment converts color to grayscale and back
```

**Rust test:** `app/rust/src/advanced/xmp_test.rs`

```rust
// test: xmp_sidecar_round_trip
// write XMP then read it back preserves all fields
```

**Dart test:** create `app/test/advanced/auto_tone_test.dart`

```dart
test('autoTone returns balanced edit values', () {
  // given a photo
  // then autoTone returns non-null settings
});
```

### Green — Implement

1. **Add auto tone / auto settings** in `app/rust/src/api/` — `engine_execute("develop.auto", {...})` that analyzes the image histogram and sets exposure, contrast, highlights, shadows, whites, blacks, vibrance, saturation. Mirror LightCraft `develop.auto` command.

2. **Add auto B&W mix** — analyzes image colors and sets the 8 B&W mixer band luminances, switches treatment to B&W. Mirror LightCraft `develop.autoBwMix`.

3. **Add B&W treatment** — `Treatment::{Color, Bw}` enum. When B&W, the pipeline converts to grayscale and applies B&W mixer instead of color mixer. Mirror LightCraft `Treatment` enum and `develop.treatment` command.

4. **Add HDR editing controls** — `HDR` struct with `maxEv`, `sdrBrightness`, `sdrContrast`, `sdrHighlights`, `sdrShadows`, `sdrWhites`, `sdrClarity`. These tone-map the HDR headroom for SDR output. Mirror LightCraft `develop.hdr` command and `DevelopSettings.hdr`.

5. **Add process version** — `Process` enum (V1-V7) with migration logic. Different process versions use different NR (classical vs joint), grain (value vs crystal), and tone mapping. Mirror LightCraft `Process` enum and `tests_process.rs`.

6. **Add XMP sidecar read/write** — read XMP from image files on import, write XMP sidecar on edit (auto-write toggle). Mirror LightCraft `xmp.rs` and `sidecar::XmpPrefs`.

7. **Add Before/After views** — store the "before" settings per photo (import state or user-selected), render before view alongside current edit. Mirror LightCraft `Session.before` field and `render_reset_thumbnail` with `to: "import"`.

8. **Add copy/paste settings groups** — `SettingsGroup` enum (Light, Color, Curve, Mixer, BwMix, Grading, Effects, Vignette, Grain, Detail, Optics, Geometry, Calibration, PointColor, RedEye). `extract_groups()` and `apply_partial()` for partial settings copy/paste. Mirror LightCraft `presets.rs` and `develop.sync`/`develop.paste`/`develop.pastePrevious` commands.

9. **Add camera profile import** — `.dcp` (DNG camera profiles) and `.cube` (3D LUT) import. Mirror LightCraft `dcp_profiles.rs`, `lut_profiles.rs`, `preset_import.rs`, `preset_luminar.rs`.

10. **Add range/depth masks** — `LuminanceRange` with ranked option (photo rank), `DepthRange` with depth map input. Mirror LightCraft `MaskShape::LuminanceRange` and `MaskShape::DepthRange`.

11. **Add object/prompt masks (SAM)** — `Object` mask with hint/exclude points and segmentation, `Prompt` mask with text description. Requires SAM model integration. Mirror LightCraft `MaskShape::Object` and `MaskShape::Prompt`.

12. **Add brush pressure sensitivity & auto-mask** — `BrushStroke.pressure` array (0..1 per point), `BrushStroke.auto_mask` (edge-aware brushing). For stylus support per AGENTS.md `event.pressure` and `PointerDeviceKind` validation. Mirror LightCraft `BrushStroke`.

13. **Add red eye correction** — `RedEye` section with eye detection and pupil darkening. Mirror LightCraft `redeye.rs` and `redeye::EyeK`.

14. **Add settings hash cache invalidation** — `settings_hash: u64` on photos, used to invalidate thumbnail/preview caches when settings change. Mirror LightCraft `PhotoInfo.settings_hash` and `DevelopSettings::hash64()`.

15. **Dart side:** `recipe.dart` — ensure all fields exist (`treatment`, `hdr.*`, `processVersion`, `settingsHash`, `bwMix[8]`, `redeye` points). `recipe_controller.dart` — setters for auto tone, auto B&W, treatment toggle, HDR controls, process version, copy/paste groups, before/after toggle.

### Refactor
- Auto tone should run on a preview-scale image for speed, not full resolution.
- XMP sidecar writes should be debounced (don't write on every slider drag).
- Before/After toggle should not create undo steps.
- Process version migration must preserve visual output where possible (V1→V2→...→V7).

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test auto_tone
cargo test treatment
cargo test xmp
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/advanced/auto_tone_test.dart
flutter analyze
```

### Definition of Done
- `cargo test` passes for auto tone, treatment, XMP tests.
- `flutter test` passes for Dart auto tone test.
- Auto tone and auto B&W mix implemented.
- B&W treatment toggle converts color↔grayscale with B&W mixer.
- HDR editing controls (maxEv, SDR brightness/contrast/highlights/shadows/whites/clarity).
- Process version V1-V7 with migration.
- XMP sidecar read/write with auto-write toggle.
- Before/After views with per-photo before settings.
- Copy/paste settings groups (14 groups) with partial apply.
- Camera profile (.dcp/.cube) import.
- Range/depth masks and object/prompt masks (SAM).
- Brush pressure sensitivity and auto-mask for stylus.
- Red eye correction.
- Settings hash cache invalidation.
- `flutter analyze` clean.

---

## 7. Execution Checklist (per agent)

Before starting any phase:
- [ ] Read all "Context files to read" for that phase.
- [ ] Write failing tests first (Red).
- [ ] Run tests to confirm they fail.
- [ ] Implement minimum to pass (Green).
- [ ] Run `cargo fmt` and `cargo clippy --all-targets -- -D warnings`.
- [ ] Run `flutter analyze`.
- [ ] Run all phase tests (`cargo test <phase>`, `flutter test test/<phase>/`).
- [ ] Refactor while keeping tests green.
- [ ] Update this plan's Definition of Done when complete.

### Command reference (run from `/home/prit_vasani/projects/adobe/app`)

```sh
# Dart side
flutter pub get
flutter analyze
flutter test
flutter test test/<phase>/

# Rust side
cd ../rust
cargo test
cargo fmt --check
cargo clippy --all-targets -- -D warnings
cargo test <phase>

# Bridge regeneration (after changing rust/src/api/*)
flutter_rust_bridge_codegen generate

# Full CI-style verification
flutter analyze && flutter test && (cd rust && cargo test && cargo fmt --check && cargo clippy --all-targets -- -D warnings)
```

### Order of execution
Phase 0 → Phase 1 → Phase 2 → Phase 3 → Phase 4 → Phase 5 → Phase 6 → Phase 7 → Phase 8 → Phase 9 → Phase 10 → Phase 11 → Phase 12 → Phase 13. Do not skip phases; each depends on the previous.

### Dependencies between new phases
- Phase 9 (Color & Tone) depends on Phase 0 (bridge) and Phase 5 (command registry).
- Phase 10 (Geometry & Optics) depends on Phase 0 (bridge) and Phase 5 (command registry).
- Phase 11 (Noise Reduction) depends on Phase 0 (bridge), Phase 1 (preview), Phase 4 (retouch for blemish face detection).
- Phase 12 (Mask Effects) depends on Phase 3 (masking) and Phase 5 (command registry).
- Phase 13 (Advanced Features) depends on Phase 0 (bridge), Phase 5 (command registry), Phase 9 (color & tone), Phase 3 (masking).

---

## Known Gaps (documented, not in plan scope)

The following LightCraft features exist in ApertureX's `EditRecipe` schema but are **not yet implemented** in the Rust engine or this plan:

- **Double Exposure** (`EditRecipe.doubleExposure`) — field exists in Dart, no Rust implementation
- **Camera Calibration** (`calibrationShadowTint`, `calibrationRedHue`, etc.) — fields exist in Dart, no Rust implementation
- **Face detection / People masks** — YuNet exists in `mask.rs` but not wired into mask subject/people detection (partially addressed in Phase 11 blemish detection)

These can be added as follow-up phases after Phase 13 is complete.

---

# Part II — ApertureX Elevation Plan (Phases 14–30)

**Repo:** `/home/prit_vasani/projects/adobe` (ApertureX)
**Reference:** `/tmp/opencode/lightcraft-android` (LightCraft — read-only inspiration, not a clone target)
**Method:** identical to Part I — Test-Driven Development (Red → Green → Refactor). No implementation without a failing test first.
**Why this part exists:** a gap audit against LightCraft found **36 gaps**; **34 are usable** (they elevate ApertureX without copying Lightroom/LightCraft), and **18 of them are wiring gaps** — the Rust engine already has the code and the app never calls it. Phases 28–30 additionally surface **2 format-depth gaps (C14, C15)** found while executing the plan; tracking total: **38 gaps, 36 usable**. Part I chased feature parity; Part II chases **fidelity, wiring, and engineering grade**.

**Identity rule for Part II:** never clone a competitor's feature set. Take the *engineering idea* (a cache key, a parity invariant, a model manifest, an equivalence test) and build it in ApertureX's own architecture — the Rust engine owns the pixels, Dart owns the interaction, one recipe, one truth, one preview == export guarantee.

### Gap ledger → phase map

| Gap | Summary | Phase |
|---|---|---|
| A1 | Background export writes **unedited** source pixels for PNG/TIFF16/DNG/HEIC | 14 |
| A2 | B&W treatment / HDR edit / red-eye never reach export pixels | 15 |
| A3 | The export parity oracle omits stages the banded path applies | 15 |
| A4 | DNG export feeds decoded RGBA into a RAW writer | 14 |
| A5 | ExportOptions (resize/ppi/limit/metadata/watermark/destination) never enforced | 18 |
| A6 | XMP/metadata dropped on export | 14, 18 |
| B1 | `previewRenderWindow` / `quickView` / `prefetch` / `decodeJpegLevel` / joint NR unused | 17 |
| B2 | Query APIs return constants and empties | 16 |
| B3 | Mask-effect CRUD is Rust-only | 17 |
| B4 | Before/After + copy/paste mutate the Rust map, not the recipe | 17 |
| B5 | Point colour + camera calibration never reach Rust | 15, 17 |
| B6 | Manual transform missing from `GeometrySpec.fromRecipe` | 17 |
| B7 | treatment/HDR/process/XMP commands poke a map nobody renders from | 15, 17 |
| B8 | `advanced.rs` / `export_options.rs` / `session.rs` have no `api/` mirror | 17 |
| B9 | Rust library API unused; app keeps a parallel Dart catalogue | 16, 27 |
| B10 | `develop.redeye.apply` is a no-op stub; no recipe field | 15 |
| B11 | `autoBwMix` result discarded; recipe cannot store a B&W mix | 15 |
| C1 | No promptable (click / text) segmentation | 20 |
| C2 | No people workflow (cluster / name / people masks) | 21 |
| C3 | No pluggable denoise model manager | 26 |
| C4 | No persistent content-addressed preview cache | 19 |
| C5 | RAW depth: highlight reconstruction, semantic mattes, gain tables | 22 |
| C6 | No runtime lensfun database | 23 |
| C7 | No reverse geocoding / GPX auto-tagging | 24 |
| C8 | HDR merge without deghost / linear-DNG output | 25 |
| C9 | Panorama without RANSAC / bundle adjustment / multi-band blend | 25 |
| C10 | No contact sheet / print packages | 28 |
| C11 | No slideshow / video export | 28 |
| C12 | Catalogue without stacks, date runs, folders, labels | 27 |
| C13 | No GPU↔CPU equivalence harness | 29 |
| D1 | Docs claim completeness while gaps are open | 29 |
| D2 | No automated preview↔export equivalence test | 29 |
| D3 | `settings_hash64` never called → no cache invalidation | 19 |
| D4 | Bridge surface split (crate-root modules vs `api/`) | 17, 29 |
| D5 | Memory budget + decode pyramid unused | 17, 19 |
| D6 | No CI gate on export-format validity | 14, 29 |
| C14 | No true HEVC/HEIF pixel decode — only embedded JPEG previews extracted from ISO-BMFF containers | 30 |
| C15 | WebP / JXL export encoders declared but unimplemented (`check_implemented` returns an error) | 30 |

**Order of execution:** Phase 14 → 15 → 16 → 17 → 18 → 19 → 20 → 21 → 22 → 23 → 24 → 25 → 26 → 27 → 28 → 29 → 30.

**Fidelity first:** Phases 14–19 are *fidelity and wiring* and must land before any new capability. A feature that never reaches the pixels is worse than no feature — it is a lie the user can see.

---

## Phase 14: Export Fidelity — Every Format Carries the Edit

### Goal
Make the export path honest. A PNG/TIFF16/HEIC/AVIF/PSD export must contain the **edited** image; a DNG export must be a **valid** DNG (original sensor data + the recipe as XMP); every export must carry metadata. Today the background worker hands the *unedited* decoded source to the encoders, so a user who grades a photo and exports PNG gets the original back — and a user who exports DNG gets a corrupt container built from RGBA bytes.

### Gap IDs
A1, A4, A6, D6.

### Context files to read
- `/home/prit_vasani/projects/adobe/app/lib/features/editor/background_export_worker.dart:578-720` — `_processTask`: decode → format switch → atomic write
- `/home/prit_vasani/projects/adobe/app/lib/features/editor/editor_screen.dart:789-876` — the **correct** DNG path (original file bytes + `writeXmp(recipe)`)
- `/home/prit_vasani/projects/adobe/app/lib/features/editor/editor_screen.dart:878-940` — the correct TIFF-16 graded path
- `/home/prit_vasani/projects/adobe/app/lib/edit/xmp_writer.dart` — `writeXmp(recipe)`
- `/home/prit_vasani/projects/adobe/app/lib/edit/xmp_sidecar.dart` — `emitXmpSidecar(sink, name, recipe)`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:357-408` — `export_encode_format` (the format-parameterised encoder that already exists)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:665-768` — `export_full_with_branding`, `export_full_from_handle`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:770-996` — `export_full_with_branding_inner` (pipeline → branding → encode → C2PA)
- `/home/prit_vasani/projects/adobe/app/rust/src/export_options.rs:11-90` — `ExportFormat` + `encode_rgba`
- `/home/prit_vasani/projects/adobe/app/rust/src/export_pipeline.rs:191-314` — `run_export_tiled` (the banded renderer)
- `/home/prit_vasani/projects/adobe/app/rust/src/export_pipeline.rs:316-339` — `finish_export_frame` (clone-on-demand sharpen/border)
- `/home/prit_vasani/projects/adobe/app/rust/src/raw.rs:203-233` — `export_dng(raw_bytes, xmp)` (expects **sensor** data, not RGBA)
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/export.rs:1-120` — LightCraft's `export` command: one pipeline, one encoder switch, metadata always attached
- `/tmp/opencode/lightcraft-android/crates/codecs/src/print.rs` — per-format metadata / ICC attachment

### Red — Write failing tests first

**Rust test:** create `app/rust/src/export/fidelity_test.rs` and wire it with `#[cfg(test)] #[path = "export/fidelity_test.rs"] mod fidelity_test;` in `app/rust/src/export.rs`, next to the existing `options_test` / `sharpen_test` modules (`app/rust/src/export.rs:50-57`).

```rust
// test: export_encoded_png_carries_the_grade
// a +2 EV exposure must change the encoded PNG pixels, not just the container
let src = solid_rgba(8, 8, 120, 90, 60);
let bytes = crate::api::export::export_full_encoded(
    src.clone(), 8, 8, spec_with_exposure(2.0), vec![], vec![],
    color_params(), curve_params(), vec![], vec![], default_branding(),
    default_c2pa(), "png".into(), 95,
).expect("png export");
let decoded = decode_png(&bytes).expect("valid png");
assert_ne!(decoded, src, "PNG export must contain the graded pixels");
```

```rust
// test: export_encoded_dng_is_rejected_with_a_clear_error
// 'dng' must not silently encode RGBA as a DNG
let err = crate::api::export::export_full_encoded(
    solid_rgba(4, 4, 10, 20, 30), 4, 4, default_spec(), vec![], vec![],
    color_params(), curve_params(), vec![], vec![], default_branding(),
    default_c2pa(), "dng".into(), 95,
).unwrap_err();
assert!(err.contains("dng"), "error must name the format: {err}");
```

```rust
// test: export_encoded_unknown_format_errors
let err = crate::api::export::export_full_encoded(
    solid_rgba(4, 4, 10, 20, 30), 4, 4, default_spec(), vec![], vec![],
    color_params(), curve_params(), vec![], vec![], default_branding(),
    default_c2pa(), "bmp".into(), 95,
).unwrap_err();
assert!(err.contains("unknown export format"), "{err}");
```

**Dart test:** create `app/test/export/export_fidelity_test.dart`

```dart
test('background export writes graded pixels for PNG, not the raw source', () async {
  // Given: a queued PNG export whose source decodes to a red frame
  // When: the worker drains the queue
  // Then: the written file decodes to pixels that differ from the raw source
});
```

### Green — Implement
1. **Rust — one renderer, many encoders.** In `app/rust/src/api/export.rs`:
   - `pub struct ExportBytes { pub cancelled: bool, pub bytes: Vec<u8>, pub mime: String }`
   - `pub fn export_full_encoded(rgba, width, height, spec, layers, retouch_patches, params, curves, hsl, exif, branding, c2pa, format: String, quality: u8) -> Result<ExportBytes, String>`
   - Split `export_full_with_branding_inner` into `render_export_frame(...) -> Result<Option<RenderedExport>, String>` (pipeline + branding + colour space) so the JPEG path and the encoded path share **one** renderer. Never re-implement the grade per format.
   - Encode through `crate::export_options::ExportFormat::parse(&format)` + `encode_rgba`; refuse `original` and `dng` with an explicit message (they need the original file, not pixels).
   - Keep the JPEG-only extras (ultra-HDR gain map, P3 APP2 segment, C2PA APP11 injection) on the JPEG path.
2. **Rust — DNG stays a RAW path.** `export_raw_dng` keeps taking sensor bytes; validate the input and fail loudly instead of writing a corrupt DNG. Phase 14 step 3 supplies the original bytes.
3. **Dart — worker routes every format through the graded frame** (`background_export_worker.dart:641-691`):
   - `jpeg` → existing `AxEngine.exportJpegFull` (unchanged behaviour).
   - `png` / `tiff16` / `heic` / `avif` / `psd` → new `AxEngine.exportEncoded(format: …)`.
   - `dng` → original file bytes + `writeXmp(task.recipe)` through `AxEngine.exportDng` (the `editor_screen.dart:808-815` pattern), then `emitXmpSidecar` when the sidecar sink is enabled.
   - Attach `writeXmp(task.recipe)` as metadata for every format whose encoder supports it (PNG `tEXt`/iTXt, TIFF `XMP` tag, HEIC/AVIF item, JPEG APP1).
4. **Dart — facade.** In `app/lib/engine/engine.dart` add `exportEncoded({...})` next to `exportJpegFull` (`engine.dart:1616-1771`), reusing the same `ExportSpec` construction so the two paths cannot drift.
5. **Dart — metadata.** `writeXmp` output must reach the encoders; the metadata *policy* (strip camera / copyright / location) is Phase 18.

### Refactor
- One renderer, many encoders — a format is a container choice, never a second pipeline.
- `ExportBytes.mime` must match the encoder (`image/png`, `image/tiff`, `image/heic`, `image/avif`, `image/vnd.adobe.photoshop`, `image/jpeg`).
- Keep the worker's "no decoded frame in the queue" invariant: the persisted manifest carries a path, never pixels.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test export_encoded
cargo test export_fidelity
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/export/export_fidelity_test.dart
flutter analyze
```

### Definition of Done
- PNG/TIFF16/HEIC/AVIF/PSD exports contain the graded pixels (Rust test proves PNG).
- `dng` and `original` fail loudly in the pixel path and succeed through the original-file path.
- DNG export carries the recipe as XMP; the Dart test proves the written file differs from the raw source.
- `flutter analyze` clean; `cargo clippy --all-targets -- -D warnings` clean.

## Phase 15: Advanced Grade in the Canonical Pipeline — B&W, HDR, Red Eye

### Goal
Put the **advanced grade** into one canonical, point-wise pipeline so the editor, the GPU LUT preview and the export agree: black & white treatment (with its 8-band mix), the HDR → SDR tone mapping, and red-eye correction. Today `api/export.rs:857-860` hardcodes `Treatment::Color`, `HdrEdit::default()` and an empty red-eye list, so those controls are decorative; and `run_export_single` (the parity oracle) omits stages that `run_export_tiled` applies, which makes the "byte-for-byte identical" guarantee false.

### Gap IDs
A2, A3, B5 (point colour rides the same stage), B7, B10, B11.

### Context files to read
- `/home/prit_vasani/projects/adobe/app/rust/src/color.rs:20-59` — `GradeParams` (the core tone/colour struct)
- `/home/prit_vasani/projects/adobe/app/rust/src/color.rs:969-1010` — `grade_pixel_u8` (the per-pixel colour stage)
- `/home/prit_vasani/projects/adobe/app/rust/src/color.rs:1047-1120` — `bake_lut3d_curves` (the LUT baker = the preview path)
- `/home/prit_vasani/projects/adobe/app/rust/src/advanced.rs:106-132` — `Treatment` + `apply_treatment`
- `/home/prit_vasani/projects/adobe/app/rust/src/advanced.rs:134-159` — `HdrEdit` + `apply_hdr_edit` (4 of its 7 fields are currently ignored)
- `/home/prit_vasani/projects/adobe/app/rust/src/advanced.rs:218-260` — `RedEyeSpot` + `apply_redeye`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/color.rs:14-69` — `ColorParams` (bridge struct) + `to_core`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/color.rs:148-181` — `bake_lut3d`, `grade_rgba`
- `/home/prit_vasani/projects/adobe/app/rust/src/preview.rs:872-957` — `render` (the CPU/texture preview grade)
- `/home/prit_vasani/projects/adobe/app/rust/src/preview.rs:978-1057` — `run_base` (the base bake the shader grades)
- `/home/prit_vasani/projects/adobe/app/rust/src/export_pipeline.rs:255-272` — fast path grade
- `/home/prit_vasani/projects/adobe/app/rust/src/export_pipeline.rs:283-300` — banded path grade
- `/home/prit_vasani/projects/adobe/app/rust/src/export_pipeline.rs:343-397` — `grade_in_place` + `apply_advanced_grade_in_place`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:789-861` — `ExportRecipe` construction (where treatment/HDR/red-eye are pinned to defaults)
- `/home/prit_vasani/projects/adobe/app/lib/color/grade_spec.dart` — `GradeSpec` (Dart mirror of `ColorParams`)
- `/home/prit_vasani/projects/adobe/app/lib/engine/engine.dart:509-583` — `_colorParams`, `bakeLut3d`, `gradeRgba`
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe.dart:264-267,505-513` — `treatment`, `hdr*` fields and their JSON persistence
- `/home/prit_vasani/projects/adobe/app/lib/ui/common/hsl_mixer.dart:195-210` — the auto B&W mix whose result is discarded
- `/tmp/opencode/lightcraft-android/crates/develop/src/settings.rs` — `Treatment`, `HDR` structs
- `/tmp/opencode/lightcraft-android/crates/pipeline/src/finish.rs` — gamut mapping / B&W conversion in the finish stage
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/develop.rs` — `develop.treatment`, `develop.hdr` commands

### Red — Write failing tests first

**Rust test:** create `app/rust/src/color/advanced_grade_test.rs` (wire with `#[cfg(test)] #[path = "color/advanced_grade_test.rs"] mod advanced_grade_test;` in `app/rust/src/color.rs`).

```rust
// test: bw_treatment_produces_neutral_pixels
let adv = AdvancedGrade { treatment: Treatment::Bw, bw_mix: [0.0; 8], ..Default::default() };
let out = apply_advanced([0.8, 0.3, 0.1], &adv);
assert!((out[0] - out[1]).abs() <= 0.002 && (out[1] - out[2]).abs() <= 0.002, "{out:?}");
```

```rust
// test: bw_mix_shifts_band_luminance
// an orange pixel must land differently under a red-leaning mix than a flat mix
let flat = apply_advanced([0.9, 0.5, 0.1], &bw_mix([0.0; 8]));
let red = apply_advanced([0.9, 0.5, 0.1], &bw_mix([0.8, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]));
assert!((red[0] - flat[0]).abs() > 0.01, "mix must change the tone: {red:?} vs {flat:?}");
```

```rust
// test: hdr_edit_tone_maps_above_one
let hdr = HdrEdit { max_ev: 1.0, ..Default::default() };
let out = apply_hdr_edit([2.0, 2.0, 2.0], &hdr);
assert!(out[0] <= 1.0 && out[0] < 2.0, "{out:?}");
```

**Rust test:** extend `app/rust/src/export/fidelity_test.rs` (Phase 14 file)

```rust
// test: export_single_matches_tiled_with_advanced_grade
// the parity oracle must apply the same stages as the banded path
let recipe = recipe_with(treatment_bw(), hdr_edit(), vec![redeye_spot()]);
let single = run_export_single(&recipe, &src, w, h);
let tiled = run_export_tiled(&recipe, &src, w, h, 16, None, None).unwrap().into_frame().unwrap();
assert_eq!(single.rgba, tiled.rgba, "single and tiled exports must agree");
```

```rust
// test: export_bw_treatment_reaches_pixels
let frame = export_frame_with(recipe_with(treatment_bw()));
assert!(frame.rgba.chunks_exact(4).all(|px| px[0] == px[1] && px[1] == px[2]));
```

**Rust test:** in `app/rust/src/api/color.rs` test module

```rust
// test: lut_bake_includes_bw_treatment
let lut = bake_lut3d(65, color_params_with(treatment_bw()), curve_params(), vec![0.0; 24]);
// every sampled LUT entry must be neutral
```

**Dart test:** create `app/test/color/advanced_grade_spec_test.dart`

```dart
test('gradeSpecFromRecipe carries the B&W treatment', () {
  final recipe = EditRecipe.neutral.copyWith(treatment: 'bw');
  expect(GradeSpec.fromRecipe(recipe).treatment, 1);
});

test('recipe round-trips the 8-band B&W mix through JSON', () {
  final recipe = EditRecipe.neutral.copyWith(bwMix: List<double>.filled(8, 0.25));
  expect(EditRecipe.fromJson(recipe.toJson()).bwMix, recipe.bwMix);
});
```

### Green — Implement
1. **Rust — one advanced stage.** In `app/rust/src/color.rs`:
   - `pub struct AdvancedGrade { pub treatment: crate::advanced::Treatment, pub bw_mix: [f32; 8], pub hdr: crate::advanced::HdrEdit }` with `Default`.
   - `pub fn apply_advanced(rgb: [f32; 3], adv: &AdvancedGrade) -> [f32; 3]` — HDR mapping, then B&W treatment (the mix needs the **graded** chroma, so the canonical order is *grade → advanced*).
2. **Rust — bridge the advanced stage.** In `app/rust/src/api/color.rs` add `pub struct AdvancedGradeSpec { treatment: u8, bw_mix: Vec<f32>, hdr_max_ev: f32, hdr_sdr_brightness: f32, hdr_sdr_contrast: f32, hdr_sdr_highlights: f32, hdr_sdr_shadows: f32, hdr_sdr_whites: f32, hdr_sdr_clarity: f32 }` and a `ColorParams.advanced: AdvancedGradeSpec` field (or a sibling argument — pick one and keep it flat for the bridge).
3. **Rust — the three consumers share it:**
   - `bake_lut3d_curves` → LUT = grade → advanced (preview, GPU path).
   - `preview.rs::render` → grade → advanced (preview, CPU/texture path).
   - `export_pipeline::grade_in_place` → grade → advanced, replacing `apply_advanced_grade_in_place` with the shared helper (export path).
4. **Rust — honest parity oracle.** `run_export_single` must apply red-eye, treatment and HDR exactly like `run_export_tiled`; extract the shared tail into one function so the two paths cannot drift again. Update the module doc comment (`export_pipeline.rs:11-16`) to state the invariant that is now actually tested.
5. **Rust — export carries the advanced grade.** `api/export.rs:789-861` must take treatment / B&W mix / HDR / red-eye from the request instead of hardcoding them.
6. **Rust — implement the ignored HDR fields.** `apply_hdr_edit` must honour `sdr_highlights`, `sdr_shadows`, `sdr_whites` and `sdr_clarity` as **point-wise** tone shaping (the preview LUT is point-wise; a neighbourhood op would break preview == export).
7. **Rust — red-eye becomes real.** `develop.redeye.apply` (`api/engine.rs:430-439`) applies `advanced::apply_redeye` to the resident frame instead of echoing a count.
8. **Dart — carry the values.** `GradeSpec` gains `treatment` (int), `bwMix` (8 doubles) and the HDR scalars; `GradeSpec.fromRecipe` maps them; `engine.dart:_colorParams` builds the advanced spec. `EditRecipe` gains `bwMix` + `redeyeSpots` with JSON persistence, `copyWith`, equality and hash.
9. **Dart — stop discarding the auto mix.** `hsl_mixer.dart:195-210` writes the 8 values returned by `autoBwMix` into `recipe.bwMix` instead of dropping them.

### Refactor
- The advanced stage stays **point-wise** so it can live inside a 3D LUT — that is what keeps preview == export at 120 fps.
- One `apply_advanced` helper; no second implementation of treatment or HDR anywhere.
- Red-eye spots use the same normalised post-geometry coordinate convention as masks and retouch patches.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test advanced_grade
cargo test bw_treatment
cargo test export_single_matches_tiled
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/color/advanced_grade_spec_test.dart
flutter analyze
```

### Definition of Done
- B&W treatment renders in the preview (LUT + texture path) **and** in the export, and the three agree.
- The auto B&W mix survives a recipe round-trip and changes the rendered tone.
- All seven HDR controls change the output; the four previously ignored ones are implemented.
- `run_export_single` and `run_export_tiled` produce identical bytes for a recipe with treatment + HDR + red-eye.
- `develop.redeye.apply` changes pixels.
- `flutter analyze` clean.

## Phase 16: Query API Completion — Real Answers, Not Constants

### Goal
Turn the read-side of the engine into a real API. Today `api/query.rs` answers with constants and empties: `crop_frame` returns a fixed frame, `view_geometry` returns zeros, `upright_guides`/`spots`/`masks` return empty lists, `library_overview` reports empty facets, `presets` returns four hardcoded entries and `apply_preset` echoes JSON without applying anything. Every panel that wants engine truth (crop tool, masking, retouch, library facets, preset browser) is therefore either guessing or blocked.

### Gap IDs
B2, B9 (first half: the catalogue's single owner).

### Context files to read
- `/home/prit_vasani/projects/adobe/app/rust/src/api/query.rs:55-100` — `tone_curve`, `point_curve`, `white_balance_modes`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/query.rs:161-231` — `presets`, `apply_preset`, `profiles`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/query.rs:232-289` — `crop_frame`, `view_geometry`, `upright_guides`, `guide_point`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/query.rs:291-362` — `spots`, `selected_spot`, `masks`, `selected_mask`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/query.rs:363-430` — `photos`, `photo`, `library_overview`, `open_photo`, `active_photo`
- `/home/prit_vasani/projects/adobe/app/rust/src/session.rs:7-95` — `EngineSession`, `CatalogPhoto`, `CatalogAlbum`, `LibraryCatalog`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/import.rs:20-243` — the Rust catalogue mutations (import, rate, flag, meta, albums, keywords)
- `/home/prit_vasani/projects/adobe/app/rust/src/geometry.rs:229-320` — `GeometrySpec`, `GuidedTransformResult`
- `/home/prit_vasani/projects/adobe/app/rust/src/upright.rs` — the upright solver and guide lines
- `/home/prit_vasani/projects/adobe/app/lib/edit/library_catalog.dart` — the parallel Dart-only catalogue
- `/home/prit_vasani/projects/adobe/app/lib/features/presets/preset_catalog.dart` — the real preset catalogue (55+ entries)
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:549-577` — `photos()`, `photo()`, `active_photo()`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:634-687` — `library_overview()` with album/camera/keyword/people/place facets
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:689-738` — `presets()`, `apply_preset()`, `profiles()`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1106-1164` — `upright_guides()`, `guide_point()`, `crop_frame()`, `view_geometry()`
- `/tmp/opencode/lightcraft-android/apps/lightcraft-android/src/lib.rs:1167-1225` — `spots()`, `masks()`, `selected_mask()`, `tone_curve()`, `selected_spot()`
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/curves.rs` — `all_presets()`, `matching_preset()`, `ParametricCurve`
- `/tmp/opencode/lightcraft-android/crates/develop/src/controls.rs` — `CONTROLS`, `ControlSpec`, `Section`, `Track`

### Red — Write failing tests first

**Rust test:** extend `app/rust/src/api/query_test.rs` (the file already exists)

```rust
// test: crop_frame_reflects_the_session_geometry
let session = session_with_crop(0.1, 0.2, 0.8, 0.9);
let frame = crop_frame(session.active_photo.unwrap());
assert!((frame.width_norm - 0.7).abs() < 1e-3, "{frame:?}");
```

```rust
// test: view_geometry_reports_the_applied_transform
// a 90° rotation must swap the reported aspect
let session = session_with_geometry(GeometrySpec { turns: 1, ..Default::default() });
let geo = view_geometry(session.active_photo.unwrap());
assert!(geo.width < geo.height, "{geo:?}");
```

```rust
// test: masks_and_spots_return_the_session_state
let session = session_with_mask_and_spot();
assert_eq!(masks(session.active_photo.unwrap()).len(), 1);
assert_eq!(spots(session.active_photo.unwrap()).len(), 1);
assert!(selected_mask().is_some());
```

```rust
// test: library_overview_reports_facets
let session = session_with_catalogue();
let overview = library_overview();
assert!(overview.total > 0);
assert!(!overview.albums.is_empty(), "album facet must not be empty");
```

```rust
// test: apply_preset_applies_resolved_parameters
let before = session.controls.get("light.exposure").copied();
apply_preset(r#"{"light.exposure":1.0}"#.into(), 0.5).expect("preset applies");
let after = session.controls.get("light.exposure").copied().unwrap_or(0.0);
assert!((after - 0.5).abs() < 1e-3, "preset must blend at the requested amount: {after}");
```

**Dart test:** create `app/test/query/query_api_test.dart`

```dart
test('cropFrame mirrors the active photo crop', () async {
  // Given: a session with a known crop
  // When: cropFrame is queried
  // Then: the normalised frame matches the crop
});

test('preset browser reads the real catalogue', () async {
  expect(PresetCatalog.all, isNotEmpty);
});
```

### Green — Implement
1. **Rust — the session is the source of truth.** Extend `EngineSession` (`session.rs:7-20`) with the per-photo state the queries need: `photos: Vec<CatalogPhoto>`, `active_photo`, `crop`, `geometry`, `masks`, `spots`, `selected_mask`, `selected_spot`, `controls`. Every mutating command updates it (the command registry in `api/engine.rs` already funnels edits through `engine_execute`).
2. **Rust — implement the geometry queries.** `crop_frame` and `view_geometry` read the session's crop + `GeometrySpec` and report the post-transform frame; `upright_guides` / `guide_point` read the upright solver state (`upright.rs`, `geometry.rs:287-320`).
3. **Rust — implement the mask/retouch queries.** `masks`, `spots`, `selected_mask`, `selected_spot` project the session state into `MaskInfo` / `SpotInfo` (same shape the Dart panels already consume).
4. **Rust — implement the library queries.** `library_overview` reports counts (all / edited / unedited / recently added / deleted) and the album, camera and keyword facets from the Rust catalogue that `api/import.rs` already mutates.
5. **Rust — make `apply_preset` real.** Change the contract to `apply_preset(params_json: String, amount: f32)`: the engine blends a **resolved** parameter set into the current controls at `amount`. Dart resolves `preset id → parameters` from `preset_catalog.dart` and calls the engine. The Rust `presets()` list is deprecated in favour of the Dart catalogue (the catalogue is UI data; the engine is the applier).
6. **Rust — real `profiles()`** reports the camera/ICC profiles the engine actually knows (including imported `.cube` LUTs).
7. **Dart — panels read the engine.** The crop tool reads `cropFrame` / `viewGeometry`; the masking panel reads `masks()`; the retouch panel reads `spots()`; the library reads `libraryOverview()`; the preset browser uses `preset_catalog.dart` and applies through `applyPreset`.
8. **Dart — one catalogue owner.** `library_catalog.dart` becomes a read-through cache over the Rust catalogue (or is deleted); ratings, flags, albums and keywords stop being stored twice.

### Refactor
- Queries are **read-only projections** of the session; a query never mutates state and never reaches the filesystem.
- The preset catalogue lives in Dart (it is UI data with copy/paste semantics); the engine applies values. One direction of flow only.
- The catalogue has exactly one owner (Rust) — the Dart copy is a cache with an invalidation signal.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test crop_frame
cargo test view_geometry
cargo test library_overview
cargo test apply_preset
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/query/
flutter analyze
```

### Definition of Done
- `crop_frame`, `view_geometry`, `upright_guides`, `guide_point` return the session's real geometry.
- `masks`, `spots`, `selected_mask`, `selected_spot` return the session's real state.
- `library_overview` reports counts and non-empty facets.
- `apply_preset` changes the session controls at the requested amount.
- The crop, masking, retouch, library and preset panels consume these APIs (no panel-local guesses).
- `flutter analyze` clean.

## Phase 17: Wire the Built Engine — Dead Capability → Live Feature

### Goal
Eighteen capabilities already exist in the Rust engine and are never called. This phase converts them into features: region/quick/prefetch preview, the decode pyramid, joint colour NR, mask-effect presets, before/after and copy/paste, point colour, camera calibration, manual transform, red-eye, the bridge surface for `advanced.rs` / `export_options.rs` / `session.rs`, and memory-budget enforcement. Nothing here is new engine work — it is wiring, contracts and ownership.

### Gap IDs
B1, B3, B4, B6, B7, B8, B10, B11, D4, D5.

### Context files to read
- `/home/prit_vasani/projects/adobe/app/lib/engine/engine.dart:1419-1456` — `previewRenderWindow`, `previewQuickView`, `previewPrefetch` (facade only, no callers)
- `/home/prit_vasani/projects/adobe/app/lib/engine/engine.dart:2257-2260` — `decodeJpegLevel` (facade only)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/preview.rs:262-298` — `preview_render_window`, `preview_quick_view`, `preview_prefetch`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/decode.rs:59-77` — `decode_jpeg_level`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/spatial.rs:146-170` — `spatial_apply_joint_nr`
- `/home/prit_vasani/projects/adobe/app/lib/viewport/image_canvas.dart:1334-1367` — `_scheduleBake` (base vs grade split, 16 ms base throttle)
- `/home/prit_vasani/projects/adobe/app/lib/viewport/image_canvas.dart:1505-1544` — `_rebuildBase`
- `/home/prit_vasani/projects/adobe/app/lib/viewport/image_canvas.dart:1635-1682` — `_rebuildTexture` (the zero-copy path)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/engine.rs:259-299` — `develop.before.*`, `develop.copySettings`, `develop.pasteSettings`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/engine.rs:311-429` — the ten `mask.*Effect*` commands
- `/home/prit_vasani/projects/adobe/app/rust/src/mask_effects.rs:85-198` — `MaskEffect`, `BrushSettings`, per-tool effect slotting
- `/home/prit_vasani/projects/adobe/app/lib/edit/mask_effect.dart:39` — the Dart-local preset list that shadows the engine
- `/home/prit_vasani/projects/adobe/app/rust/src/color.rs:508-560` — `PointColor`, `apply_point_color`
- `/home/prit_vasani/projects/adobe/app/rust/src/color.rs:673-712` — `apply_point_colors`, `apply_camera_calibration`
- `/home/prit_vasani/projects/adobe/app/lib/ui/snapseed/snapseed_tools_sheet.dart:285-330` — the point-colour and calibration controls that never call the engine
- `/home/prit_vasani/projects/adobe/app/rust/src/geometry.rs:229-245` — `GeometrySpec` (manual transform fields)
- `/home/prit_vasani/projects/adobe/app/rust/src/transform.rs` — `manual(...)` homography
- `/home/prit_vasani/projects/adobe/app/lib/edit/geometry_spec.dart:21-31` — `GeometrySpec.fromRecipe` (the mapping that drops the fields)
- `/home/prit_vasani/projects/adobe/app/rust/src/advanced.rs:178-216` — `SettingsGroup` (the 15 copy/paste groups)
- `/home/prit_vasani/projects/adobe/app/rust/src/advanced.rs:391` — `settings_hash64` (never called)
- `/home/prit_vasani/projects/adobe/app/rust/src/preview.rs:314-348` — `lock_store` + `enforce_memory_budget`
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/previews.rs:484-996` — `library.buildPreviews`, `library.smartPreviews`, `photo.smartPreview`, progress + cancel
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/mask_effects.rs` — the effect CRUD command set and `FIELDS` filtering

### Red — Write failing tests first

**Rust test:** in `app/rust/src/api/engine.rs` test module

```rust
// test: engine_execute_mask_effects_round_trip
engine_execute("mask.saveEffect".into(), r#"{"name":"Warm","adjust":{}}"#.into()).expect("save");
let list = engine_execute("mask.effects".into(), "{}".into()).expect("list");
assert!(list.contains("Warm"));
engine_execute("mask.deleteEffect".into(), r#"{"name":"Warm"}"#.into()).expect("delete");
```

```rust
// test: engine_execute_paste_settings_applies_requested_groups_only
engine_execute("develop.copySettings".into(), "{}".into()).expect("copy");
engine_execute("develop.pasteSettings".into(), r#"{"groups":["light"]}"#.into()).expect("paste");
```

**Rust test:** in `app/rust/src/api/color.rs` test module

```rust
// test: apply_point_colors_moves_only_the_sampled_range
// a saturated orange pixel inside the sample range shifts; a blue pixel does not
```

```rust
// test: apply_camera_calibration_shifts_the_shadows
```

**Dart test:** extend `app/test/edit/command_registry_test.dart`

```dart
test('mask effect CRUD round-trips through the engine', () async {
  // save → list → apply → delete, all through engineExecute
});

test('paste settings mutates the Dart recipe, not only the engine map', () async {
  // Given: a recipe with exposure 0 and a copied source recipe
  // When: pasteSettings(groups: ['light']) runs
  // Then: the visible recipe's exposure changed
});
```

**Dart test:** create `app/test/geometry/manual_transform_test.dart`

```dart
test('geometrySpecFromRecipe carries the manual transform fields', () {
  final recipe = EditRecipe.neutral.copyWith(vertical: 0.2, scale: 1.1);
  final spec = GeometrySpec.fromRecipe(recipe);
  expect(spec.vertical, 0.2);
  expect(spec.scale, 1.1);
});
```

**Dart test:** create `app/test/color/point_color_test.dart`

```dart
test('point colour controls reach the engine', () async {
  // Given: a recipe with a point-colour sample
  // When: the sample is changed
  // Then: the engine received applyPointColors
});
```

### Green — Implement
1. **Viewport — use the preview capabilities that exist.**
   - During an active scrub, show `previewQuickView` (cheap placeholder) instead of re-baking the full proxy (`image_canvas.dart:1334-1367`).
   - After the settle window, run the full bake; call `previewPrefetch` for the next gallery item so the next open is instant.
   - Use `previewRenderWindow` to render only the visible crop region when the viewport is zoomed in (region render, same idea as LightCraft's `render_view_window`).
2. **Gallery — use the decode pyramid.** Thumbnails and grid cells call `decodeJpegLevel` with the target long edge instead of decoding full frames; the resident store keeps one level per photo (bounded by the memory budget).
3. **Dart — joint colour NR.** When the process version is V6+ and chroma NR is engaged, call `spatialApplyJointNr` instead of the classical chroma blur; the preview and the export must use the same switch.
4. **Dart — mask effects.** The masking panel calls `mask.effects` / `mask.saveEffect` / `mask.applyEffect` / `mask.deleteEffect` / `mask.favoriteEffect` / `mask.setEffectGroup` / `mask.toolEffect`; `edit/mask_effect.dart:39` becomes a cache seeded by the engine list, not a parallel source.
5. **Dart — before/after and copy/paste mutate the recipe.** `RecipeController` owns the visible state: `develop.before.capture` snapshots the **Dart** recipe, `develop.copySettings` copies it, `develop.pasteSettings` blends the requested `SettingsGroup`s into the current recipe and then notifies the engine. The engine's `controls` map becomes a mirror for cross-call state only.
6. **Dart — point colour and calibration.** Wire `applyPointColors` / `applyCameraCalibration` into the preview bake and the export path (Phase 15 folds them into the canonical grade so preview == export).
7. **Dart — manual transform.** `GeometrySpec.fromRecipe` maps `vertical`, `horizontal`, `aspect`, `scale`, `offsetX`, `offsetY`; the geometry panel's sliders then change the rendered frame.
8. **Rust — bridge the internal modules.** Add `api/advanced.rs`, `api/export_options.rs`, `api/session.rs` that re-export the bridge-facing types (`AdvancedGradeSpec`, `ExportOptions`, `SettingsGroup`, `settings_hash64`, session queries) so Dart can reach them without string commands (gap D4).
9. **Rust — memory budget.** `enforce_memory_budget` (`preview.rs:319-348`) evicts the oldest resident handle over budget and **never** the active photo; expose the current usage and budget through the session query so the settings screen can show it (gap D5).
10. **Rust — red-eye.** `develop.redeye.apply` applies the real correction (Phase 15), and the recipe stores the spots.

### Refactor
- **Ownership rule:** Dart owns the recipe (what the user sees); Rust owns the pixels. The engine's control map is a mirror, never the owner of visible state.
- Every wired capability must be reachable from a UI action — a bridge function with no caller is a gap, not a feature.
- Preview and export must call the *same* Rust entry point for each stage (joint NR, point colour, calibration, treatment) so the two paths cannot diverge.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test mask_effects
cargo test apply_point_colors
cargo test apply_camera_calibration
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/edit/command_registry_test.dart
flutter test test/geometry/manual_transform_test.dart
flutter test test/color/point_color_test.dart
flutter analyze
```

### Definition of Done
- Quick view, prefetch, region render and the decode pyramid have live call sites in the viewport/gallery.
- Joint NR is reachable and matches the export path.
- Mask-effect CRUD, before/after and copy/paste run through the engine **and** update the visible recipe.
- Point colour, calibration and manual transform change rendered pixels.
- `advanced.rs` / `export_options.rs` / `session.rs` are reachable from Dart.
- The memory budget is enforced and never evicts the active photo.
- `flutter analyze` clean.

## Phase 18: Export Options Enforcement — Make the Sheet's Choices Real

### Goal
The `ExportOptions` model already describes format, quality, resize modes, ppi, size cap, output sharpening, naming, destination mode, conflict policy, metadata policy, bit depth, HDR transfer, watermark and border — but the export path honours only `quality`, `maxDim` and output sharpening. Every other control in the export sheet is decorative. This phase makes the model the single contract between the sheet and the engine.

### Gap IDs
A5, A6 (policy half).

### Context files to read
- `/home/prit_vasani/projects/adobe/app/rust/src/export_options.rs:11-90` — `ExportFormat` + `encode_rgba`
- `/home/prit_vasani/projects/adobe/app/rust/src/export_options.rs:293-420` — `ResizeMode`, `Resize`, `MetadataPolicy`, `SharpenFor`, `SharpenAmount`, `HdrCurve`, `DestinationMode`, `ConflictPolicy`
- `/home/prit_vasani/projects/adobe/app/rust/src/export_options.rs:422-669` — `ExportOptions`, `from_params`, `known_keys_only`, `builtin_presets`
- `/home/prit_vasani/projects/adobe/app/rust/src/export_options.rs:669-780` — `ExportPreset`, `output_sharpen`, `add_border`, `finish_8bit`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:317-355` — `export_options_validate`, `export_size`, `export_builtin_presets`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:203-307` — `ExportSpec` (the bridge struct the options must map onto)
- `/home/prit_vasani/projects/adobe/app/lib/features/editor/export_screen.dart:470-510` — the sheet's only engine interaction today (validates a *default* options object)
- `/home/prit_vasani/projects/adobe/app/lib/edit/export_preset.dart:60-120` — the Dart `ExportOptionsModel`
- `/home/prit_vasani/projects/adobe/app/lib/edit/xmp_writer.dart` — `writeXmp(recipe)`
- `/home/prit_vasani/projects/adobe/app/lib/gallery/gallery_export.dart:220-340` — the sidecar sink and the gallery export flow
- `/tmp/opencode/lightcraft-android/crates/engine/src/export.rs:57-178` — the reference `ExportOptions` field set
- `/tmp/opencode/lightcraft-android/crates/engine/src/export/options.rs:213-243` — `from_params` strict validation, `known_keys_only`, `drop_unfit_depth`
- `/tmp/opencode/lightcraft-android/crates/engine/src/export/options.rs` `builtin_presets()` — JPEG Small/Large, Original+Settings, DNG, Instagram Feed/Story, Web/Portfolio, Full Resolution Master
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/export.rs:1-120` — preset shadowing/rename (`<name> (mine)`), preset + caller override merge
- `/tmp/opencode/lightcraft-android/crates/codecs/src/encoding.rs` — `encode_jpeg_with_limit` (binary-searched quality for a size cap)

### Red — Write failing tests first

**Rust test:** extend `app/rust/src/export/options_test.rs`

```rust
// test: export_options_resize_percent_applies
let opts = ExportOptions::from_params(&json!({"format":"jpeg","resize":{"mode":"percent","value":50}})).unwrap();
let (w, h) = opts.resize.apply(4000.0, 3000.0);
assert_eq!((w, h), (2000, 1500));
```

```rust
// test: export_options_limit_kb_binary_searches_quality
// a JPEG exported with limit_kb=200 must stay under 200 KB and be the largest such image
let bytes = export_jpeg_with_limit(&src, 4000, 3000, 200 * 1024, 95);
assert!(bytes.len() <= 200 * 1024);
```

```rust
// test: export_options_metadata_policy_none_strips_exif
let opts = ExportOptions::from_params(&json!({"format":"jpeg","metadata":"none"})).unwrap();
assert!(opts.metadata == MetadataPolicy::None);
```

```rust
// test: export_options_builtin_presets_are_valid
for preset in ExportOptions::builtin_presets() {
    assert!(ExportOptions::from_params(&preset.options).is_ok(), "invalid built-in preset: {}", preset.name);
}
```

**Dart test:** extend `app/test/export/export_options_test.dart`

```dart
test('export preset JSON round-trips through the engine validator', () async {
  final preset = ExportPreset.builtIns.first;
  await AxEngine.exportOptionsValidate(preset.optionsJson);
});

test('export sheet previews the resized dimensions', () async {
  final size = await AxEngine.exportSize(4000, 3000, optionsJson);
  expect(size.width, 2048);
});
```

### Green — Implement
1. **Rust — options are the contract.** Add `export_options_to_spec(options_json, base_spec) -> ExportSpec` in `api/export.rs`; `ExportSpec` gains the missing knobs: `resize` (mode, value, height, dont_enlarge), `ppi`, `limit_kb`, `sharpen` / `sharpen_amount`, `naming` / `start_number`, `destination_mode` / `subfolder` / `conflict`, `metadata` policy, `remove_location`, `bit_depth`, `hdr_transfer`.
2. **Rust — resize at the right moment.** Apply `Resize::apply` to the **final graded frame** (after geometry and the grade, before branding/encoding) so the output dimensions match the preview.
3. **Rust — size cap by quality search.** Implement `encode_jpeg_with_limit` (binary search over JPEG quality, highest quality that fits `limit_kb`); formats without a quality knob report the cap as unsupported instead of ignoring it.
4. **Rust — metadata policy.** Implement `All` / `AllExceptCamera` / `Copyright` / `None`: strip the EXIF APP1 block, drop the camera/lens tags when asked, drop GPS when `remove_location` is set, and keep the copyright tag only under `Copyright`.
5. **Rust — naming and destination.** Implement naming templates with `start_number`, `destination_mode` (folder / subfolder), and the conflict policy (overwrite / rename / skip). The engine returns the resolved target name; the Dart side performs the move.
6. **Rust — watermark and border.** Route the options' watermark/border/sharpen through `export_pipeline::finish_export_frame` (`export_pipeline.rs:316-339`) so the clone-on-demand finish is reused rather than re-implemented.
7. **Dart — the sheet builds the real options.** `export_screen.dart` assembles the options JSON from the sheet's controls (format, quality, resize mode + value, ppi, size cap, metadata policy, watermark/border, naming), validates it with `exportOptionsValidate`, previews the output size with `exportSize`, and loads the preset dropdown from `exportBuiltinPresets`.
8. **Dart — presets and overrides.** A chosen preset seeds the sheet; user overrides are merged on top (preset first, caller second) — the same precedence LightCraft uses, with user presets shadowing built-ins as `<name> (mine)`.
9. **Dart — sidecars follow the policy.** `emitXmpSidecar` runs only when the metadata policy allows it; the embedded XMP in the file is stripped for `None`.

### Refactor
- One validation entry point (`export_options_validate`) and one conversion (`export_options → ExportSpec`); the Dart sheet never hand-builds an `ExportSpec`.
- Unknown keys are **rejected** for live input and **dropped** (`known_keys_only`) for stored presets, so an old preset never hard-fails.
- The size cap is a quality search, never a post-hoc resize.
- Options are validated once, at the sheet boundary, and the validated JSON is what the worker persists — so a queued export cannot drift from what the user saw.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test export_options
cargo test limit_kb
cargo test metadata_policy
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/export/export_options_test.dart
flutter analyze
```

### Definition of Done
- Resize modes (long edge, short edge, width, height, width+height, dimensions, megapixels, percent) all affect the output size.
- `limit_kb` produces a file under the cap at the highest quality that fits.
- The metadata policy strips EXIF/camera/location as configured, in the file and in sidecars.
- Naming, start number, subfolder and conflict policy produce the expected target file.
- Watermark, border and output sharpening are applied through the shared finish stage.
- The export sheet drives every control through the validated options JSON.
- `flutter analyze` clean.

## Phase 19: Persistent Content-Addressed Preview Cache

### Goal
Make reopening a photo instant and background preparation cheap. Today the preview cache lives only in RAM (`StageCache`), so every cold start re-decodes and re-bakes every image the user opens. This phase adds a **content-addressed disk cache** whose key is the source content hash + the settings hash + the renderer version, with LRU eviction by bytes, staleness expiry, atomic writes and a deduplicating worker pool.

### Gap IDs
C4, D3, D5 (cache half).

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/preview/src/lib.rs:46-60` — `PreviewCache`, `Hash128`, `Lru`, `JobPool`
- `/tmp/opencode/lightcraft-android/crates/preview/src/disk.rs:70-180` — `DiskCache`: key = content hash + settings hash + size + renderer version, LRU prune, 7-day staleness, `CACHEDIR.TAG`, deferred writes capped at 128 MB
- `/tmp/opencode/lightcraft-android/crates/preview/src/pool.rs:60-140` — worker pool with job dedup and priorities
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/previews.rs:484-996` — `library.buildPreviews`, `library.smartPreviews`, `photo.smartPreview`, progress + cancel
- `/home/prit_vasani/projects/adobe/app/rust/src/preview.rs:153-245` — `StageCache` (the RAM cache to mirror)
- `/home/prit_vasani/projects/adobe/app/rust/src/preview.rs:281-348` — `Resident`, `lock_store`, `enforce_memory_budget`
- `/home/prit_vasani/projects/adobe/app/rust/src/advanced.rs:391` — `settings_hash64` (the settings half of the key)
- `/home/prit_vasani/projects/adobe/app/rust/src/sha256.rs` — the content hash
- `/home/prit_vasani/projects/adobe/app/lib/engine/engine.dart:1419-1456` — the facade the new calls join
- `/home/prit_vasani/projects/adobe/app/lib/gallery/gallery_screen.dart` — the grid that benefits most
- `AGENTS.md` — the ~512 MB device memory budget and the zero-copy residency rules

### Red — Write failing tests first

**Rust test:** create `app/rust/src/preview/cache_test.rs` (wire with `#[cfg(test)] #[path = "preview/cache_test.rs"] mod cache_test;` in `app/rust/src/preview.rs`)

```rust
// test: preview_cache_key_changes_with_the_settings_hash
let a = PreviewCacheKey::new(content_hash, 1, 1024, 1024, RENDERER_VERSION);
let b = PreviewCacheKey::new(content_hash, 2, 1024, 1024, RENDERER_VERSION);
assert_ne!(a, b);
```

```rust
// test: preview_cache_key_is_stable_for_identical_inputs
let a = PreviewCacheKey::new(content_hash, 1, 1024, 1024, RENDERER_VERSION);
let b = PreviewCacheKey::new(content_hash, 1, 1024, 1024, RENDERER_VERSION);
assert_eq!(a, b);
```

```rust
// test: preview_cache_key_changes_with_the_renderer_version
// an engine upgrade must never serve stale pixels
let a = PreviewCacheKey::new(content_hash, 1, 1024, 1024, 7);
let b = PreviewCacheKey::new(content_hash, 1, 1024, 1024, 8);
assert_ne!(a, b);
```

```rust
// test: disk_cache_round_trips_an_entry
let dir = tempdir();
let cache = DiskCache::open(dir.path(), 8 * 1024 * 1024).unwrap();
cache.put(key, &pixels).unwrap();
assert_eq!(cache.get(key).unwrap(), Some(pixels));
```

```rust
// test: disk_cache_evicts_lru_over_the_byte_budget
// inserting past the budget evicts the least recently used entry first
```

```rust
// test: disk_cache_drops_entries_older_than_the_staleness_window
```

```rust
// test: job_pool_deduplicates_identical_keys
// two requests for the same key run the producer once
```

**Dart test:** create `app/test/viewport/preview_cache_test.dart`

```dart
test('reopening a photo reuses the cached preview instead of re-baking', () async {
  // Given: a photo baked once
  // When: it is closed and reopened
  // Then: the bake call count does not increase
});
```

### Green — Implement
1. **Rust — new module `app/rust/src/preview_cache.rs`:**
   - `pub struct PreviewCacheKey { content_hash: [u8; 32], settings_hash: u64, width: u32, height: u32, renderer_version: u32 }` with `Hash`, `Eq`, and a hex encoding for the file name.
   - `pub struct DiskCache { root: PathBuf, budget_bytes: u64 }` with `open`, `get`, `put`, `evict_to_budget`, `prune_stale(max_age)`, `stats`, `clear`. Writes are atomic (`.part` → rename); the directory carries a `CACHEDIR.TAG`.
   - `pub const RENDERER_VERSION: u32` — bumped whenever the pixel pipeline changes, so an upgrade invalidates old entries automatically.
2. **Rust — the key halves.** Content hash = SHA-256 of the decoded source buffer (`rust/src/sha256.rs`); settings hash = `advanced::settings_hash64` (bridged in Phase 17); size = the baked frame dimensions.
3. **Rust — worker pool.** A small thread pool (`app/rust/src/preview_cache.rs`) with job dedup by key and priorities (active photo > prefetch > background batch). Deferred writes are capped (128 MB queued) so a burst cannot balloon memory.
4. **Rust — bridge.** `preview_cache_get`, `preview_cache_put`, `preview_cache_stats`, `preview_cache_clear`, and `library_build_previews(paths, target_long, progress_token, cancel_token)` for batch warming with progress and cancel.
5. **Dart — use it.** The gallery warms the cache for the visible window and prefetches the next page; the editor reuses a cached preview on open and writes the new base when it settles; the settings screen shows the cache size and offers "clear cache".
6. **Dart — never block the editor.** A cache read/write failure is logged and ignored; the editor falls back to the normal bake path.

### Refactor
- The cache key always contains the **settings hash** and the **renderer version** — a cache that can serve stale pixels is worse than no cache.
- Eviction is by bytes (LRU), never by entry count, because preview sizes vary by an order of magnitude.
- The cache is optional infrastructure: every path must work with it disabled.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test preview_cache
cargo test disk_cache
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/viewport/preview_cache_test.dart
flutter analyze
```

### Definition of Done
- The cache key includes content hash, settings hash, size and renderer version.
- Entries round-trip on disk, evict LRU over the byte budget and expire after the staleness window.
- Identical concurrent requests run the producer once.
- Reopening a photo reuses the cached preview (no second bake) in the Dart test.
- The settings screen can show and clear the cache.
- `flutter analyze` clean.

## Phase 20: Promptable Segmentation — Click and Text Mask Selection

### Goal
Let the user select *anything* by tapping it or naming it, instead of choosing from a fixed list of AI mask kinds. The pipeline is: image encoder → cached per-image features → prompt decoder (click points and/or a text phrase) → alpha plane → the existing mask algebra. The heavy encoder runs **once per image**; every subsequent prompt is a cheap decoder pass.

### Gap IDs
C1 (with the Phase 26 model manager as its dependency).

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/segment/src/lib.rs:76-129` — `INPUT = 1008`, `MASK_SIDE = 288`, `Sam3`, `Encoded`, `Prediction`
- `/tmp/opencode/lightcraft-android/crates/segment/src/tracker.rs:18-99` — `LOW_RES = 288`, `Features`, `Click`, `Prediction`, `Tracker` (the cached-feature decoder)
- `/tmp/opencode/lightcraft-android/crates/segment/src/mask.rs:32-103` — `preprocess` (letterbox to 1008) and `alpha` (logits → alpha)
- `/tmp/opencode/lightcraft-android/crates/segment/src/vit.rs:14-113` — `Vit` image encoder, `IMAGE = 1008`, `PATCH = 14`, `HIDDEN = 1024`
- `/tmp/opencode/lightcraft-android/crates/segment/src/clip.rs:27` — `TextEncoder`
- `/tmp/opencode/lightcraft-android/crates/segment/src/tokenizer.rs:17` — `Tokenizer` (`CONTEXT = 32`)
- `/tmp/opencode/lightcraft-android/crates/segment/src/detector.rs:69` — `Detector` (the automatic/semantic path)
- `/tmp/opencode/lightcraft-android/crates/segment/src/fetch.rs:19-63` — `SAM3_FILES`, `SAM3_WEIGHTS_SIZE = 3_439_938_512`, the mirror/token policy
- `/tmp/opencode/lightcraft-android/crates/segment/src/remote.rs:10` — the remote worker control protocol (`CONTROL_LIMIT = 16 * 1024`)
- `/home/prit_vasani/projects/adobe/app/rust/src/u2netp.rs:13-30` — the bundled U²-NetP segmenter (`INPUT_SIZE = 320`) that today backs `segment_subject`
- `/home/prit_vasani/projects/adobe/app/rust/src/ml.rs:72-140` — `segment_subject_mask`, `preprocess_image_chw`, `preprocess_image_chw_letterbox`
- `/home/prit_vasani/projects/adobe/app/rust/src/ml.rs:397` — `SaliencySegmenter`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/mask.rs:214-229` — `segment_subject`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/mask.rs:235-276` — `refine_mask` (guided-filter re-matte that a prompt result must pass through)
- `/home/prit_vasani/projects/adobe/app/rust/src/ort_runtime.rs:128` — `run_f32` (the ONNX entry point available today)
- `/home/prit_vasani/projects/adobe/app/lib/ui/mask/ai_mask_actions.dart:308-327` — `addObjectMask` (the entry point that becomes promptable)

### Red — Write failing tests first

**Rust test:** create `app/rust/src/segment/prompt_test.rs` (wire with `#[cfg(test)] #[path = "segment/prompt_test.rs"] mod prompt_test;` in `app/rust/src/segment.rs`)

```rust
// test: prompt_features_are_cached_per_image
// Two prompts against the same handle run the encoder once
let h = Segmenter::open(&rgba, w, h);
let f1 = h.features();
let f2 = h.features();
assert_eq!(f1.encoder_runs, 1); // the second call reuses the cache
```

```rust
// test: click_prompt_returns_an_alpha_plane_of_the_requested_size
let alpha = h.segment(&Prompt { text: None, clicks: vec![Click::new(0.3, 0.4, ClickLabel::Positive)] }, 512, 512);
assert_eq!(alpha.len(), 512 * 512);
assert!(alpha.iter().any(|&v| v > 0.5));
```

```rust
// test: negative_click_removes_the_region
// a positive click plus a negative click on the same blob yields a smaller positive area
```

```rust
// test: text_prompt_is_tokenized_into_the_decoder_context
assert_eq!(tokenize("red car").len(), 3); // BOS + tokens + EOS, CONTEXT = 32
```

```rust
// test: prompt_result_passes_through_refine_mask_without_changing_its_meaning
// the refined alpha stays within 0.05 mean absolute difference of the raw logits alpha
```

**Dart test:** extend `app/test/mask/ai_mask_test.dart`

```dart
test('object mask can be created from a tap on the canvas', () async {
  // Given: a photo with a subject
  // When: the user taps the subject and chooses "Select object"
  // Then: a mask layer of kind Object exists with a non-empty alpha
});
```

### Green — Implement
1. **Rust — new module `app/rust/src/segment.rs`:**
   - `pub struct Segmenter` holding the decoded image, the encoder session (ONNX), the **cached** encoder features, and the decoder session.
   - `pub enum Prompt { Text(String), Clicks(Vec<Click>), Both(String, Vec<Click>) }` with `Click { x, y, label: Positive | Negative }`.
   - `features()` → runs the ViT encoder **once**, caches the tensor (keyed by the source handle + the model id), and returns a handle to it.
   - `segment(prompt, out_w, out_h)` → runs the decoder against the cached features, produces logits, converts to alpha with `mask::alpha` semantics, and hands the result to `refine_mask` for the guided re-matte.
2. **Model choice — ONNX, user-supplied.** LightCraft ships a 3.4 GB safetensors bundle with a download-token policy. ApertureX takes a different route: use the **ONNX export** of a mobile SAM-class model (MobileSAM / EfficientSAM / SAM2-tiny, 10–40 MB), loaded through the existing `ort_runtime.rs` (`run_f32`), and register it in the Phase 26 model manager. The weights are **not bundled** — the user points the app at a model directory, and the app stays small and FOSS-distribution-friendly. `THIRD_PARTY.md` gains the entry for the runtime dependency.
3. **Rust — the existing subject path stays.** `segment_subject` continues to use U²-NetP (fast, always available); the promptable path is an *additional*, opt-in source. If no model is registered, the UI explains that a model is required instead of failing silently.
4. **Rust — bridge.** `segment_open`, `segment_prompt(handle, prompt_json, out_w, out_h)`, `segment_reset(handle)`, `segment_model_status()`. The prompt travels as JSON (`{"text":"red car","clicks":[{"x":0.3,"y":0.4,"label":1}]}`) so the bridge stays a simple string type.
5. **Dart — prompt UI.** The masking panel gains a "Select object" mode: a tap on the canvas adds a positive click, long-press adds a negative click, and a text field accepts a phrase. Each prompt re-runs only the decoder, so the feedback is interactive. The result becomes an `Object` mask layer through the existing `MaskLayer` path, so mask algebra, invert, feather and the overlay all work unchanged.
6. **Dart — caching in the UI.** The prompt UI holds the segmenter handle for the open photo and releases it on close (`segment_reset`), so switching photos does not leak encoder features.

### Refactor
- **One encoder, many prompts:** the expensive part is cached; the decoder is cheap. This is the difference between a toy and a tool.
- The prompt path produces the same `Vec<f32>` alpha contract as `segment_subject` and `refine_mask` — no new mask type, no special case downstream.
- Model weights are user-supplied and optional; every existing mask feature keeps working without them.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test segment
cargo test prompt
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/mask/ai_mask_test.dart
flutter analyze
```

### Definition of Done
- Click and text prompts both produce an alpha plane.
- The encoder runs once per image; a second prompt is decoder-only.
- Positive and negative clicks behave correctly.
- The prompt result flows through the existing refine → mask algebra path.
- The model is optional, user-supplied and reported through `segment_model_status`.
- `flutter analyze` clean.

## Phase 21: People Workflow — Group, Name and Mask by Person

### Goal
Turn face detection into a *people* workflow: detect faces, align and embed each one, cluster the embeddings into people, let the user name a person, and then select that person across the whole library as a mask. One tap to skin a subject or blur every photo of them.

### Gap IDs
C2.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/faces/src/lib.rs` — the crate's module layout (`align`, `catalog`, `known`, `matching`, `manifest`, `net`, `onnx`, `runtime`, `suggest`, `synthetic`, `yunet`)
- `/tmp/opencode/lightcraft-android/crates/faces/src/align.rs:12-156` — `TEMPLATE_112` (the 5-point ArcFace template), `fit_similarity`, `warp`, `align_to_template`, `crop_box`
- `/tmp/opencode/lightcraft-android/crates/faces/src/matching.rs:12-108` — `cosine`, `rank`, `person_score`, `suggest` (threshold + margin)
- `/tmp/opencode/lightcraft-android/crates/faces/src/catalog.rs` — the people catalogue (per-person face list, naming)
- `/tmp/opencode/lightcraft-android/crates/faces/src/manifest.rs:10-264` — `ModelManifest`, `validate`, `parse` (licence, input spec, output spec)
- `/tmp/opencode/lightcraft-android/crates/faces/src/known.rs` — the known-people registry
- `/tmp/opencode/lightcraft-android/crates/faces/src/suggest.rs:8-66` — `suggest` / `suggest_with` (model → role resolution)
- `/tmp/opencode/lightcraft-android/crates/faces/src/graph.rs:355` — `load` (LightCraft's own ONNX graph parser)
- `/home/prit_vasani/projects/adobe/app/rust/src/yunet.rs:15-101` — the bundled YuNet detector (`INPUT_SIZE = 640`, `SCORE_THRESHOLD`, `NMS_THRESHOLD`, `detect`, `detect_largest_face`)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/mask.rs:136-209` — `DetectedFace` (with `landmarks`), `detect_faces`, `face_detection_available`
- `/home/prit_vasani/projects/adobe/app/rust/src/head_pose.rs` — the existing head-pose estimator (a parallel landmark consumer)
- `/home/prit_vasani/projects/adobe/app/lib/ui/mask/ai_mask_actions.dart:113-197` — `addAiFaceMask`

### Red — Write failing tests first

**Rust test:** create `app/rust/src/faces/people_test.rs` (wire in `app/rust/src/faces.rs`)

```rust
// test: face_alignment_warps_the_5_point_template
// a synthetic face crop aligns to TEMPLATE_112 within 2 px
```

```rust
// test: cosine_similarity_ranks_the_same_person_first
let ranked = rank(&embedding_a, &[("a", &embedding_a), ("b", &embedding_b)]);
assert_eq!(ranked[0].id, "a");
```

```rust
// test: person_score_is_the_mean_of_the_top_two_matches
```

```rust
// test: cluster_assigns_faces_to_stable_person_ids
// the same face embedded twice lands in the same cluster
```

```rust
// test: suggest_requires_threshold_and_margin
// a close match with a close runner-up is not suggested
```

**Rust test:** extend `app/rust/src/api/mask.rs` test module

```rust
// test: detect_faces_returns_normalised_boxes
// x/y/w/h are in pixels and cx/cy/rx/ry are normalised to 0..1
```

**Dart test:** extend `app/test/mask/ai_mask_test.dart`

```dart
test('a named person can be selected as a mask', () async {
  // Given: two photos of the same person, clustered and named "Ana"
  // When: the user picks the People mask source and selects Ana
  // Then: the mask spans both photos
});
```

### Green — Implement
1. **Rust — new module `app/rust/src/faces.rs`:**
   - `pub struct FaceEmbedding { face_id: u64, photo_id: u64, vector: Vec<f32>, bbox: (f32,f32,f32,f32) }`
   - `align_to_template` (ArcFace 112×112, 5-point similarity warp) — a direct port of the reference math, ~120 lines.
   - `embed(crop) -> Vec<f32>` — runs the recognition ONNX model through the existing `ort_runtime.rs` (LightCraft's hand-written graph parser is not needed here; we already depend on `ort`).
   - `cosine`, `rank`, `person_score`, `suggest` — the matching primitives, with the same threshold + margin semantics.
   - `cluster(embeddings, threshold) -> Vec<Cluster>` — agglomerative clustering over cosine distance; cluster ids are derived from the sorted member ids so they stay stable across runs.
2. **Rust — the people catalogue.** A small on-disk store (`app/rust/src/faces/catalog.rs`): people (id, display name, cover thumbnail), their member faces, and the per-photo face index. JSON, atomic writes, loaded lazily — mirroring `session.rs`'s `LibraryCatalog` ownership rules.
3. **Rust — the face index is a background task.** Detection + embedding runs off the UI thread over a downscaled proxy (the existing `decodeJpegLevel` path from Phase 17 feeds it), with progress and cancel through the Phase 16 session.
4. **Rust — people masks.** A `MaskKind::People(person_id)` source resolves to the union of that person's face-derived regions across the current photo; it plugs into the existing mask algebra unchanged.
5. **Dart — the People panel.** In the library: a "People" section listing discovered people with cover crops; tapping one shows their photos; renaming is inline. In the editor: the mask source list gains "People", and picking a person applies the union mask.
6. **Dart — consent and privacy.** Face detection/embedding is **opt-in**, off by default, and the UI states plainly that identities stay on the device. The people index can be deleted wholesale from the settings screen.

### Refactor
- Detection (YuNet) and recognition (embedding) are separate stages with separate models — a user can have detection without ever installing a recognition model.
- People are a **catalogue of identities**, not a new mask primitive: the mask pipeline stays unaware of faces.
- Embeddings are stored, never the raw crops; the catalogue stores the minimum needed to rebuild the mask.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test faces
cargo test people
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/mask/ai_mask_test.dart
flutter analyze
```

### Definition of Done
- Faces align to the ArcFace template and produce stable embeddings.
- The same person in two photos clusters together; different people do not.
- A person can be named and then used as a mask source.
- The people index is local, opt-in and deletable.
- `flutter analyze` clean.

## Phase 22: RAW Depth — Highlight Reconstruction, Semantic Mattes, Gain Tables

### Goal
RAW support currently stops at a bilinear demosaic plus a simple clipped-highlight path. A pro RAW pipeline needs four more pieces: **highlight reconstruction** that recovers colour from clipped channels, **DNG semantic mattes** (sky / subject / foliage masks straight from the file), **Apple ProRAW-style gain tables** for local tone mapping, and **DNG opcode lists** so vendor-specific tone and colour transforms are honoured instead of ignored.

### Gap IDs
C5.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/raw/src/highlight.rs:29-77` — `clip_neutral` and the reconstruction constants (`SOURCE_LO/HI`, `EDGE_LO/HI`, `PRIOR`, `REACH`, `SUPPORT`, `FLOOR_LO`, `RIM_LO`, `NEAR_RIM`, `DEPTH`, `AGREE`)
- `/tmp/opencode/lightcraft-android/crates/raw/src/semantic.rs:17-58` — `MAX_MASKS = 16`, `MaskSubArea`, `SemanticMask`, `semantic_masks(bytes)`
- `/tmp/opencode/lightcraft-android/crates/raw/src/gaintable.rs` — the Apple gain-table (local tone-mapping) reader
- `/tmp/opencode/lightcraft-android/crates/raw/src/spectral_table.rs` — the spectral (ProRAW) table reader
- `/tmp/opencode/lightcraft-android/crates/raw/src/opcodes.rs` — DNG opcode lists 1 / 2 / 3
- `/tmp/opencode/lightcraft-android/crates/raw/src/color.rs` — the raw colour matrix and white-balance handling
- `/tmp/opencode/lightcraft-android/crates/raw/src/lib.rs:375-442` — `decode`, `decode_reduced`, `probe_info`, `lift_clipped`
- `/home/prit_vasani/projects/adobe/app/rust/src/raw.rs:192-242` — `decode_raw`, `export_dng`
- `/home/prit_vasani/projects/adobe/app/rust/src/raw.rs:478-533` — `extract_embedded_preview_jpeg`, `flat_to_mat3`, `parse_hue_sat_map`
- `/home/prit_vasani/projects/adobe/app/rust/src/raw.rs:582-629` — `parse_opcode_list` (partial: hue/sat maps and the first opcode form)
- `/home/prit_vasani/projects/adobe/app/rust/src/raw.rs:900-1122` — `demosaic_bilinear`, `reconstruct_highlights`, `apply_white_balance`
- `/home/prit_vasani/projects/adobe/app/rust/src/raw.rs:1473-1560` — `pub mod lens` (`undistort_radius`, `vignette_gain`)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/raw.rs` — the raw bridge surface

### Red — Write failing tests first

**Rust test:** create `app/rust/src/raw/highlight_reconstruct_test.rs`

```rust
// test: reconstruct_highlights_recovers_colour_in_a_clipped_channel
// R and G clipped at 1.0, B at 0.2 → the result keeps a plausible blue tint
```

```rust
// test: clip_neutral_preserves_the_neutral_axis
// a grey ramp stays grey after reconstruction
```

```rust
// test: reconstruct_highlights_leaves_unclipped_pixels_untouched
```

**Rust test:** create `app/rust/src/raw/semantic_matte_test.rs`

```rust
// test: semantic_masks_reads_the_dng_masks_subifd
// a synthetic DNG with one mask yields a SemanticMask with the right bounds
```

```rust
// test: semantic_masks_returns_empty_for_a_file_without_masks
```

**Rust test:** create `app/rust/src/raw/gain_table_test.rs`

```rust
// test: gain_table_tone_maps_local_exposure
// a bright patch under a strong gain table is compressed relative to a mid-grey patch
```

```rust
// test: opcode_list_2_applies_the_wb_and_color_transforms
```

### Green — Implement
1. **Rust — highlight reconstruction.** Port the reconstruction maths into `app/rust/src/raw/highlight.rs`: `clip_neutral` (pull the clipped channel toward a neutral estimate along the colour ratios) and the edge-aware fill that grows the reconstructed region outward (`REACH`, `SUPPORT`, `FLOOR_LO`, `RIM_LO`). The existing `reconstruct_highlights` (`raw.rs:971`) becomes a thin call into the new module, keeping one implementation.
2. **Rust — DNG semantic mattes.** Implement `semantic_masks(bytes) -> Vec<SemanticMask>` by walking the DNG's MasksSubIFD: each mask has a bit depth, a sub-area and a payload that expands into a mask plane. Register them as mask sources (`MaskKind::Sky`, `MaskKind::Subject`, `MaskKind::Foliage`) that the editor can consume directly from the file — before any AI inference runs.
3. **Rust — gain tables.** Implement the Apple gain-table reader (`gaintable.rs`): a per-region gain map that drives **local** tone mapping, so a backlit face is lifted without washing out the sky. It plugs into the HDR/tonemap stage from Phase 15 as an additional local-gain input.
4. **Rust — spectral tables.** Implement the ProRAW spectral-table reader (`spectral_table.rs`) and wire it into the demosaic: the table supplies the per-pixel spectral response, improving colour on ProRAW files.
5. **Rust — DNG opcode lists.** Complete `parse_opcode_list` (`raw.rs:582`) to cover **lists 1, 2 and 3**: list 1 (legacy curve + parameters), list 2 (WB, colour transform, tone curve), list 3 (per-channel tone, colour). A DNG carrying opcodes is decoded *through* them instead of ignoring them.
6. **Rust — wiring.** `decode_with_metadata` returns the semantic mattes and the gain table alongside `RawLinearImage`; `api/raw.rs` exposes them. The decoder never blocks on this: matte extraction is cheap (file-resident), gain/spectral tables are parsed once per file and cached by content hash.
7. **Dart — surface.** The mask source list gains the DNG-provided mattes when present ("from file"), and the HDR panel shows "local gain (ProRAW)" when the source carries a gain table.

### Refactor
- One decoder, one truth: the reconstruction, opcode and table logic all live in `raw/` modules, not inside `decode.rs`, and every path (preview, export, thumbnail) uses the same decoded result.
- Vendor-specific behaviour is **feature-detected from the file**, never assumed from the camera model.
- Every new capability is additive: a DNG without semantic masks or gain tables decodes exactly as before.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test raw
cargo test highlight_reconstruct
cargo test semantic_matte
cargo test gain_table
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/engine/raw_test.dart
flutter analyze
```

### Definition of Done
- Clipped highlights recover plausible colour and neutral ramps stay neutral.
- DNG semantic mattes are read from the file and usable as mask sources.
- ProRAW gain tables drive local tone mapping.
- DNG opcode lists 1/2/3 are applied during decode.
- Files without these features decode unchanged.
- `flutter analyze` clean.

## Phase 23: Lens Database Runtime — Real Profiles, Not Guessed Coefficients

### Goal
`apply_lens_profile` currently invents generic coefficients (`k_dist = [-0.04·s, 0.01·s, 0]`) and applies the same distortion to every lens. A real lens database matches the actual camera + lens from EXIF and applies that lens' **own** distortion model (poly3 / poly5 / PTLens), lateral chromatic aberration, and vignetting correction, interpolated at the shot's focal length and aperture.

### Gap IDs
C6.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/lensdb/src/lib.rs:30-119` — `MAX_FILE_BYTES`, `MAX_FILES`, `MAX_PROFILE_COPY_BYTES`, `MAX_WARP_ERROR = 0.001`, `MAX_VIGNETTE_ERROR = 0.01`, `Camera`, `Profile`, `Shot`, `LensDb`
- `/tmp/opencode/lightcraft-android/crates/lensdb/src/lib.rs:263-520` — `strip_maker`, `exif_focal_range`, `name_score`, `maker_matches`, `spec_name`, the camera/lens parsers, `by_focal` interpolation
- `/tmp/opencode/lightcraft-android/crates/lensdb/src/model.rs:10-150` — `Distortion` (poly3 / poly5 / PTLens), `Tca`, `Vignetting`, `fit_even4`, `fit_gain5`
- `/tmp/opencode/lightcraft-android/crates/lensdb/src/xml.rs` — the bounded XML parser (`MAX_NODES`, `MAX_DEPTH`)
- `/tmp/opencode/lightcraft-android/crates/lensdb/src/tests.rs:76-240` — `distortion_matches_the_model_within_half_a_pixel_on_a_grid`, `straight_lines_stay_straight_after_correction`, `tca_scales_red_and_blue_planes`, `vignetting_interpolates_in_aperture_and_focal`, `crop_factor_scales_the_profile`, `fisheyes_get_no_rectilinear_warp`
- `/home/prit_vasani/projects/adobe/app/rust/src/optics.rs:226-291` — `apply_lens_profile` (the invented-coefficient path)
- `/home/prit_vasani/projects/adobe/app/rust/src/raw.rs:1473-1560` — `pub mod lens` (`undistort_radius`, `vignette_gain`)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/optics.rs:73-87` — `optics_lens_profile`
- `/home/prit_vasani/projects/adobe/app/rust/src/exif.rs` — the EXIF reader that supplies make/model/lens strings

### Red — Write failing tests first

**Rust test:** create `app/rust/src/optics/lensdb_test.rs`

```rust
// test: lensdb_finds_a_camera_and_lens_by_exif_strings
let db = LensDb::from_xml(LENSFUN_XML);
let hit = db.match_shot(&Shot { exif: vec!["NIKON CORPORATION".into(), "NIKON Z 6_2".into(), "NIKKOR Z 50mm f/1.8 S".into()], focal: 50.0, aperture: 1.8 });
assert!(hit.is_some());
```

```rust
// test: poly5_distortion_matches_the_model_within_half_a_pixel
// corrected coordinates land within 0.5 px of the reference grid
```

```rust
// test: straight_lines_stay_straight_after_correction
```

```rust
// test: tca_scales_red_and_blue_planes_independently
```

```rust
// test: vignetting_interpolates_in_aperture_and_focal
// the gain at f/2.8 sits between the f/2.0 and f/4.0 gains
```

```rust
// test: fisheye_lenses_get_no_rectilinear_warp
```

```rust
// test: crop_factor_scales_the_profile
```

**Dart test:** extend `app/test/engine/optics_test.dart`

```dart
test('the lens profile source can be set to a matched database profile', () async {
  // Given: a photo with a known EXIF lens
  // When: the user picks "Match lens profile"
  // Then: the engine reports the matched camera/lens name
});
```

### Green — Implement
1. **Rust — new module `app/rust/src/optics/lensdb.rs`:**
   - `pub enum Distortion { Poly3([f64;4]), Poly5([f64;6]), PTLens([f64;4]), None }`
   - `pub struct Tca { red: [f64;2], blue: [f64;2] }`
   - `pub struct Vignetting { model: f64, terms: [f64;4] }` with `fit_even4` / `fit_gain5` fitting helpers.
   - `pub struct Profile { camera, lens, distortion, tca, vignetting, crop, calibration }` and `pub struct LensDb { cameras, lenses }`.
   - `pub struct Shot { exif: Vec<String>, focal: f64, aperture: f64 }` with `match_shot` returning the best profile and a confidence score.
2. **Rust — the XML parser.** Port the bounded lensfun XML reader (`xml.rs`): entity unescaping, a depth and node cap, and a clean error for malformed documents. The parser must never panic on hostile input — there is a test for that.
3. **Rust — the matching.** `name_score`, `maker_matches`, `strip_maker`, `exif_focal_range`, `by_focal` interpolation and `spec_name`, plus the built-in fallback profiles. A tied score is broken by the calibration crop, never by guesswork.
4. **Rust — the optics stage.** `apply_lens_profile` grows a new signature that takes an optional `&Profile`: distortion from the profile's model (not invented coefficients), per-channel TCA scaling, and vignetting gain interpolated at the shot's focal and aperture. The old synthetic path stays as the fallback when no profile matches.
5. **Rust — bridge + UI.** `optics_lens_db_status`, `optics_match_lens(exif_strings, focal, aperture)`, `optics_apply_profile(...)`. The optics panel gains a "Match lens profile" action that shows the matched camera/lens and lets the user override the selection.
6. **Rust — data.** The lensfun database ships as a **separate user-importable file** (not a 40 MB XML in the APK): the settings screen points at a `lensfun` XML or a `lensfun` data directory, and the app parses it on demand with the file-size and file-count caps.

### Refactor
- The lens profile becomes **data-driven**: the optics code implements models, not cameras.
- The synthetic coefficients remain as a documented fallback so the feature degrades gracefully instead of disappearing.
- Matching is explainable: the UI shows which EXIF strings matched, so a wrong match is the user's to correct.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test lensdb
cargo test optics
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/engine/optics_test.dart
flutter analyze
```

### Definition of Done
- A camera + lens pair from EXIF resolves to its real profile.
- poly3, poly5 and PTLens models are supported; straight lines stay straight.
- TCA and vignetting are applied from the profile and interpolated at the shot's focal/aperture.
- Fisheye lenses are excluded from rectilinear warping.
- The malformed-XML and hostile-input tests pass with errors, never panics.
- `flutter analyze` clean.

## Phase 24: Place Awareness — Offline Reverse Geocoding and GPX Tagging

### Goal
Turn the GPS coordinates already parsed from EXIF into something a photographer cares about: a place name, and a trip. The geocoder is **fully offline** — a GeoNames city dump is imported once by the user, indexed in a spatial grid, and queried locally; no coordinate ever leaves the device. GPX tracks from a camera or phone are parsed and matched to photos by capture time, producing a route and per-photo place tags.

### Gap IDs
C7.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/geocode/src/lib.rs:16-129` — `MAX_KM = 50.0`, `GEONAMES_FILES`, `GEONAMES_ZIP`, `GEONAMES_BASE`, `GEONAMES_ATTRIBUTION`, `MAX_PLACES = 2_000_000`, `distance_m`, `LatLon`, `Place`, `GeoNames`, the `cell(i32, i32)` grid index and the `short()` name normaliser
- `/tmp/opencode/lightcraft-android/crates/geocode/src/unzip.rs:23-79` — `extract` (a bounded zip reader for the GeoNames dump)
- `/tmp/opencode/lightcraft-android/crates/meta/src/gpx.rs:97` — `parse_gpx` (track parsing)
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/geocode.rs:127` — `metadata.reverseGeocode` (the command surface)
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/geocode.rs:252` — `metadata.downloadPlaceNames`
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/manage.rs:72` — `photo.autoTagTracklog`
- `/home/prit_vasani/projects/adobe/app/rust/src/exif.rs:554-556` — `gps_latitude`, `gps_longitude`, `gps_altitude`
- `/home/prit_vasani/projects/adobe/app/rust/src/exif.rs:862-978` — `parse_gps_ifd` and the public metadata entry point
- `/home/prit_vasani/projects/adobe/app/rust/src/api/exif.rs:47` — the metadata bridge
- `/home/prit_vasani/projects/adobe/app/rust/src/session.rs:57-79` — `CatalogPhoto` (where a `place` field belongs)

### Red — Write failing tests first

**Rust test:** create `app/rust/src/place/geocode_test.rs`

```rust
// test: distance_m_matches_the_haversine_reference
// London → Paris is ~343 km
```

```rust
// test: nearest_place_within_the_cap_is_found
let db = GeoNames::from_text(CITIES_TXT);
let hit = db.nearest(LatLon { lat: 51.5074, lon: -0.1278 }, 50.0);
assert_eq!(hit.unwrap().name, "London");
```

```rust
// test: a_far_away_point_returns_none
// a coordinate 200 km from any city yields None, not the nearest city
```

```rust
// test: place_names_are_normalised_for_matching
assert_eq!(short("München"), "munchen");
```

```rust
// test: the_geonames_index_is_bounded
// a dump above MAX_PLACES is rejected rather than loaded
```

**Rust test:** create `app/rust/src/place/gpx_test.rs`

```rust
// test: parse_gpx_reads_track_points_with_timestamps
let track = parse_gpx(GPX).unwrap();
assert_eq!(track.len(), 3);
assert!(track[0].timestamp <= track[1].timestamp);
```

```rust
// test: a_photo_is_matched_to_the_nearest_track_point_by_capture_time
let hit = match_track_point(&track, "2026-04-12T09:15:00Z");
assert_eq!(hit.unwrap().name, "Aarhus");
```

**Dart test:** extend `app/test/edit/library_catalog_test.dart`

```dart
test('a geocoded place appears in the library facets', () async {
  // Given: a photo with GPS and an imported city dump
  // When: reverse geocoding runs
  // Then: the place facet lists the city and the photo carries it
});
```

### Green — Implement
1. **Rust — new module `app/rust/src/place.rs`:**
   - `pub struct LatLon { lat: f64, lon: f64 }` with `distance_m` (haversine, `EARTH_RADIUS_M = 6_371_008.8`).
   - `pub struct Place { name: String, admin: String, country: String, lat: f64, lon: f64, population: u32 }`.
   - `pub struct GeoNames { cells: HashMap<(i32, i32), Vec<usize>>, places: Vec<Place> }` — the grid index makes a lookup O(cell neighbours), not O(all places). The import cap is enforced (`MAX_PLACES`).
   - `nearest(point, max_km) -> Option<Place>` — **within the cap or nothing**; never return a nearest city 200 km away.
2. **Rust — the dump importer.** A bounded zip reader (port of `unzip.rs::extract`) plus a line parser for `cities15000.txt`, `admin1CodesASCII.txt` and `countryInfo.txt`. The importer validates the file size, the place count and the field count, and reports a clear error for a malformed dump. Attribution (`Place names: GeoNames (geonames.org), CC-BY 4.0`) is stored and surfaced in the UI.
3. **Rust — GPX.** `pub struct TrackPoint { lat, lon, elevation, timestamp, name }` and `parse_gpx(bytes)` supporting `<trkpt>` / `<rtept>` / `<wpt>`, ISO-8601 timestamps, and self-closing tags. A photo matches the track point nearest its capture time (within a configurable window).
4. **Rust — tagging.** `place_of_photo(photo_id) -> Option<Place>` and `auto_tag_tracklog(photo_ids, gpx_bytes)` write the place into `CatalogPhoto` (`session.rs:57`). Both are idempotent.
5. **Rust — bridge.** `place_import_dump(path)`, `place_status()`, `place_reverse_geocode(lat, lon)`, `place_parse_gpx(bytes)`, `place_auto_tag(photo_ids, gpx_bytes)`.
6. **Dart — UI.** The info panel shows the place under the photo's metadata; the library gains a "Places" facet (fed by the Phase 16 query completion); a "Tag from track" action imports a GPX and applies it to the current selection. The import is explicit — the app never downloads a dump on its own.

### Refactor
- **Offline by construction.** The geocoder is a local database query; there is no network call in the code path at all.
- Attribution is part of the data model, not a comment in the source.
- Place matching is conservative: within the cap, or nothing.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test place
cargo test geocode
cargo test gpx
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/edit/library_catalog_test.dart
flutter analyze
```

### Definition of Done
- A GeoNames dump imports with validation and a bounded memory footprint.
- Reverse geocoding returns the right city within 50 km and nothing beyond it.
- GPX tracks parse and match photos by capture time.
- The place appears in the metadata panel and the library facets.
- No network path exists in the geocoding code.
- `flutter analyze` clean.

## Phase 25: HDR Merge and Panorama — Real Reconstruction, Real Stitching

### Goal
Both entry points exist but the algorithms behind them are placeholders: the HDR merge averages exposures without deghosting, and the panorama aligns frames by a luma-profile correlation instead of feature matching. This phase replaces both with proper algorithms — saturation-aware deghosting with log-ratio alignment, exposure-weighted merging and a linear DNG output for HDR; Harris-corner features with RANSAC homography, bundle adjustment, flow-based refinement and multi-band blending for panoramas.

### Gap IDs
C8, C9.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/merge/src/hdr.rs:38-113` — `Deghost`, `HdrOptions`, `HdrResult`, `DEGHOST_EDGE = 2048`
- `/tmp/opencode/lightcraft-android/crates/merge/src/hdr.rs:345-513` — `log_ratio`, `shrink`, `deghost_maps`, `dilate`, `saturation`
- `/tmp/opencode/lightcraft-android/crates/merge/src/frame.rs:113-160` — `consensus_multipliers`, `detect_clip`
- `/tmp/opencode/lightcraft-android/crates/merge/src/output.rs:26-67` — `DngSamples`, `write_linear_dng`
- `/tmp/opencode/lightcraft-android/crates/merge/src/features.rs:24-268` — `DESC_LEN = 64`, `detect` (Harris + ANMS), `match_features`
- `/tmp/opencode/lightcraft-android/crates/merge/src/ransac.rs:114-252` — `dlt`, `transfer_error2`, `ransac`
- `/tmp/opencode/lightcraft-android/crates/merge/src/linalg.rs:64-156` — `rodrigues`, `solve`, `sym_eigen`
- `/tmp/opencode/lightcraft-android/crates/merge/src/pano.rs:36-233` — `PanoOptions`, `MAX_MEGAPIXELS = 512.0`, `MAX_FRAMES = 256`, `register`, `stitch`
- `/tmp/opencode/lightcraft-android/crates/merge/src/refine.rs:246-258` — `ALL_MODELS`, `fit` (bundle refinement)
- `/tmp/opencode/lightcraft-android/crates/merge/src/flow.rs:73-157` — `estimate`, `warp` (optical-flow refinement)
- `/home/prit_vasani/projects/adobe/app/rust/src/hdr_merge.rs:11-98` — `HdrExposure`, `merge_exposures`, `tone_map_to_sdr`
- `/home/prit_vasani/projects/adobe/app/rust/src/panorama.rs:9-118` — `PanoramaProjection`, `PanoramaInput`, `correlation_score`, `find_horizontal_overlap`, `stitch_panorama`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/export.rs:150` — `export_hdr_merge`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/panorama.rs:23` — `stitch_panorama` (the bridge)
- `/home/prit_vasani/projects/adobe/app/rust/src/ultrahdr.rs:63-440` — the gain-map pipeline the HDR result can feed

### Red — Write failing tests first

**Rust test:** create `app/rust/src/merge/hdr_test.rs`

```rust
// test: merge_exposures_normalises_exposure_differences
// a 4-stop bracket merges to a balanced image: the mid-grey is within 2% across the frame
```

```rust
// test: deghost_removes_a_moving_subject
// a bright object present in one frame only does not appear in the merged result
```

```rust
// test: saturation_weighting_prefers_the_colourful_frame
// a saturated, correctly exposed frame wins over a desaturated one in the overlap
```

```rust
// test: merge_writes_a_linear_16bit_dng
let dng = write_linear_dng(&frames, DngSamples::Sixteen).unwrap();
assert_eq!(&dng[0..2], b"II");
```

**Rust test:** create `app/rust/src/merge/pano_test.rs`

```rust
// test: features_are_detected_and_matched_between_overlapping_views
```

```rust
// test: ransac_finds_the_homography_from_synthetic_features
let h = ransac(Model::Homography, &a, &b, 2.0, 8, seed).unwrap();
assert!(transfer_error2(&h.h, a[0], b[0]).sqrt() < 1.0);
```

```rust
// test: bundle_adjustment_reduces_reprojection_error
```

```rust
// test: stitch_has_no_visible_seam
// the luma difference across the seam column is below the local gradient
```

**Dart test:** extend `app/test/engine/panorama_test.dart`

```dart
test('a stitched panorama keeps its full width', () async {
  final result = await AxEngine.stitchPanorama(inputs);
  expect(result.width, greaterThan(inputs.first.width * 2));
});
```

### Green — Implement
1. **Rust — new module `app/rust/src/merge.rs`** with submodules `hdr`, `features`, `ransac`, `pano`, `flow`:
   - **Features:** Harris corner detection with ANMS non-maximum suppression, an orientation-normalised descriptor (`DESC_LEN = 64`) and ratio-tested matching.
   - **Geometry:** `dlt` homography estimation, a deterministic RANSAC (seeded RNG, so results are reproducible), and `plausible` sanity checks on the fitted homography.
   - **Refinement:** bundle adjustment via Levenberg-style `solve` on the symmetric eigenproblem, then flow-based warp refinement on the overlaps.
2. **Rust — HDR merge.** `merge_exposures` becomes `merge_hdr`:
   - Align the frames by their log luminance ratio (`log_ratio`), so the merge is stable.
   - Estimate per-channel consensus multipliers (`consensus_multipliers`) to remove colour casts from the auto WB.
   - Detect clipping (`detect_clip`) and weight each frame by how unsaturated it is (`saturation`).
   - Deghost with `deghost_maps`: build a per-pixel validity map, dilate it (`DEGHOST_EDGE`), and pick the best frame per pixel — a moving subject is dropped instead of ghosted.
   - Merge in linear radiance, then either tone-map to SDR (`tone_map_to_sdr`, the existing function) or write a **linear 16-bit DNG** (`write_linear_dng`) for a downstream HDR workflow.
3. **Rust — panorama.** `stitch_panorama` becomes the real pipeline: register the frames (feature matching + RANSAC + refinement), choose the projection (`choose_projection`: equirectangular / cylindrical / mercator) from the estimated field of view, compute the canvas bounds, warp each frame into the canvas, blend the overlaps with a multi-band (Laplacian pyramid) blend, and compensate the exposure differences between frames (`compensate_gains`).
4. **Rust — safety limits.** `MAX_FRAMES = 256`, `MAX_MEGAPIXELS = 512`, `MAX_EDGE = 65_000`; a request that exceeds them returns a clear error instead of exhausting memory. Progress and cancellation run through the existing export progress token.
5. **Dart — UI.** The merge and panorama entry points gain a progress state and an options sheet (projection, blend mode, deghost strength, output type: SDR JPEG / linear DNG / gain-map JPEG via `ultrahdr.rs`).

### Refactor
- Merge and panorama share one geometry stack (`features` → `ransac` → `refine` → `warp` → `blend`); neither re-implements alignment.
- Merging happens in **linear radiance**, always — the sRGB-space shortcut is gone.
- Every merge is deterministic: the same inputs produce the same bytes (seeded RANSAC).

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test merge
cargo test hdr
cargo test pano
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/engine/panorama_test.dart
flutter analyze
```

### Definition of Done
- A bracket merges with balanced exposure and no ghosting from a moving subject.
- The merge can output a linear 16-bit DNG or an SDR image.
- A panorama registers by features, refines by bundle adjustment, and blends without a visible seam.
- Over-limit requests fail cleanly with a clear message.
- The merge is deterministic.
- `flutter analyze` clean.

## Phase 26: Denoise Model Manager — Pluggable Denoisers with a Real Contract

### Goal
The NR pipeline has classical luminance/chroma NR, joint colour NR and an optional neural denoiser, but there is no **contract** for what a denoiser is: no manifest, no capability description, no way to know which model suits which sensor, no way to reuse a result. This phase introduces a denoiser manifest (domain, gain, input/output spec, licence, checksum), a model registry, a tiled execution model with clipped-pixel protection and seamless tile blending, a persisted denoise product cache, and a UI that lets the user choose a model per camera.

### Gap IDs
C3, D5 (peak-memory half).

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/denoise-core/src/manifest.rs:12-142` — `MAX_MANIFEST_BYTES`, `MAX_MODEL_BYTES`, `Domain`, `Gain`, `DenoiserManifest`, `validate`, `parse`
- `/tmp/opencode/lightcraft-android/crates/denoise-core/src/known.rs:78` — `by_sha256` (model → known identity)
- `/tmp/opencode/lightcraft-android/crates/denoise-core/src/run.rs:17-323` — `MAX_PIXELS = 110_000_000`, `grid`, `tile_count`, `denoise_bayer`, `finish_tile`, `protect_clipped`, `blend_tile`
- `/tmp/opencode/lightcraft-android/crates/denoise-core/src/product.rs:19-416` — the `LCDN` product format, `write`, `read_header_at`, `is_current`, `read_window`, `blend`
- `/tmp/opencode/lightcraft-android/crates/denoise-core/src/tiles.rs:11-24` — `starts`, `weight` (the overlap fade weights)
- `/tmp/opencode/lightcraft-android/crates/denoise-core/src/bm3d.rs:17` — the BM3D parameters
- `/tmp/opencode/lightcraft-android/crates/denoise-core/src/builtin.rs:33-193` — `manifest`, `estimate_noise`, `NoiseProbe`
- `/tmp/opencode/lightcraft-android/crates/denoise-core/src/licence.rs:5-30` — `Commercial`, `Licence`
- `/tmp/opencode/lightcraft-android/crates/denoise/src/{net.rs,cpu.rs,onnx.rs,runtime.rs,remote.rs}` — the CPU, ONNX and remote runners
- `/home/prit_vasani/projects/adobe/app/rust/src/nr.rs:29-320` — `nr_radius`, `apply_luminance_nr`, `apply_chroma_nr`, `joint_colour_nr`, `dust_detection`, `blemish_detection`
- `/home/prit_vasani/projects/adobe/app/rust/src/ort_runtime.rs:128` — `run_f32` (the ONNX runner available today)
- `/home/prit_vasani/projects/adobe/app/rust/src/ml.rs:586-607` — `find_bundled_denoise_model`, `try_neural_denoise`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/blur.rs:258` — `set_active_ml_model` (the current model registry, task-keyed)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/spatial.rs:146` — `spatial_apply_joint_nr`
- `/home/prit_vasani/projects/adobe/app/rust/src/raw/denoise_twin_test.rs` — the existing twin-buffer denoise test

### Red — Write failing tests first

**Rust test:** create `app/rust/src/nr/manifest_test.rs`

```rust
// test: manifest_validation_rejects_a_model_with_a_bad_input_spec
// a model whose input shape is not a Bayer plane is refused with a field-level error
```

```rust
// test: manifest_validation_accepts_a_well_formed_model
```

```rust
// test: model_selection_prefers_the_user_choice_over_the_builtin
```

```rust
// test: a_model_with_a_non_commercial_licence_is_flagged
```

**Rust test:** create `app/rust/src/nr/tile_runner_test.rs`

```rust
// test: tile_runner_blends_plain_and_denoised_per_amount
// amount 0.0 returns the input, 1.0 returns the denoised output
```

```rust
// test: protect_clipped_keeps_clipped_pixels_unchanged
```

```rust
// test: tile_weights_sum_to_one_across_the_overlap
```

**Rust test:** create `app/rust/src/nr/product_test.rs`

```rust
// test: denoise_product_round_trips_through_the_cache
// write → read → blend reproduces the denoised image within 1/255
```

```rust
// test: a_product_from_a_different_settings_hash_is_not_reused
```

### Green — Implement
1. **Rust — the manifest.** New module `app/rust/src/nr/manifest.rs`:
   - `pub enum Domain { Bayer, Rgb, HalfFloat }`, `pub enum Gain { Linear, Log }`.
   - `pub struct DenoiserManifest { id, name, version, domain, gain, input: InputSpec, output: OutputSpec, licence, checksum, tile, overlap, speed }` with `validate` and `parse` (bounded manifest size, per-field ranges, checksum format).
   - The manifest is the **only** way a denoiser enters the app — a model without a valid manifest is not runnable.
2. **Rust — the registry.** `DenoiserRegistry` holds the builtin (classical + joint NR) and every registered external model, keyed by id, with `by_checksum` lookup. `set_active_ml_model` (`api/blur.rs:258`) is generalised: the key becomes `(task, sensor/domain)` and the value is a manifest id, not a file path.
3. **Rust — the tile runner.** `app/rust/src/nr/tile_runner.rs`: `grid`, `tile_count`, `starts`, `weight`, per-tile execution with `protect_clipped` (clipped pixels are never "denoised" into colour) and `blend_tile` (weighted overlap blending so no tile seam is visible). `MAX_PIXELS` caps the work.
4. **Rust — the CPU runner.** A BM3D-style implementation over the Bayer mosaic (`nr/bm3d.rs`), operating on tiles with the manifest's domain and gain. Noise level is **estimated** from the image (`estimate_noise`) rather than assumed, so one model works across ISO levels.
5. **Rust — the ONNX runner.** Reuse `ort_runtime::run_f32`; the manifest's input/output spec drives the tensor marshalling, so any compatible model works without code changes. The neural path stays optional (it already is: `try_neural_denoise`).
6. **Rust — the product cache.** `app/rust/src/nr/product.rs`: the `LCDN` container (half-float strips + a CRC header) storing the denoised result keyed by the **content hash + settings hash** (Phase 19's `settings_hash64`). `is_current` decides reuse; `read_window` serves a windowed read so the preview does not load the whole full-res product.
7. **Rust — bridge.** `denoise_models_list`, `denoise_model_register(manifest_json)`, `denoise_model_select(id)`, `denoise_run(photo_id, model_id, amount)`, `denoise_product_status`.
8. **Dart — UI.** The NR panel lists the available denoisers with their speed/licence badges; the user can pin a denoiser per camera body; a long-running denoise shows tile progress and is cancellable; the cache status is visible in the settings screen.

### Refactor
- **One contract.** Every denoiser — builtin, CPU, ONNX — is described by the same manifest and executed by the same tile runner.
- The denoise result is **cached by content + settings**, so a slider scrub does not re-run the model.
- Clipped pixels are protected everywhere: a denoiser can never invent colour in a blown highlight.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test nr
cargo test manifest
cargo test tile_runner
cargo test product
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/ui/noise_reduction_test.dart
flutter analyze
```

### Definition of Done
- A denoiser without a valid manifest cannot be registered or run.
- The tile runner blends tiles seamlessly and protects clipped pixels.
- The amount slider blends plain and denoised output correctly.
- A denoise result is cached by content + settings hash and reused.
- The model list shows licence and speed information.
- `flutter analyze` clean.

## Phase 27: Catalogue Depth — Stacks, Date Runs, Rules and an Op-Based Journal

### Goal
The library currently has two half-catalogue systems: a Rust one (`session.rs::LibraryCatalog` + `api/import.rs`) and a Dart one (`app/lib/edit/library_catalog.dart`) that owns ratings, flags, colour labels, keywords, stacks and virtual copies in the UI. That split is the root of gap B9: the Rust library API is unused because the app's real catalogue lives in Dart. This phase makes the **Rust catalogue the single owner**, gives it the missing depth (stacks, date runs, folder records, smart-album rules, an op-based undo journal, saved searches), and turns the Dart catalogue into a projection.

### Gap IDs
C12, B9 (second half).

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/catalog/src/model.rs:8-120` — `PhotoId`, `AlbumId`, `StackId`, `Stack`, `MediaKind`, `Flag`, `ColorLabel`, `Source`, `CopyrightStatus`
- `/tmp/opencode/lightcraft-android/crates/catalog/src/query.rs:9-80` — `RatingOp`, `Filter` (text search with fielded tokens like `rating:>=3`, `camera:x2`)
- `/tmp/opencode/lightcraft-android/crates/catalog/src/dates.rs:11-237` — `civil`, `normalize_iso`, `GroupBy`, `DateRun`, `group_label`, `date_runs_of`
- `/tmp/opencode/lightcraft-android/crates/catalog/src/journal.rs` — the op-based undo journal
- `/tmp/opencode/lightcraft-android/crates/catalog/src/stacks.rs:290` — `iso_seconds`
- `/tmp/opencode/lightcraft-android/crates/catalog/src/keywords.rs` — hierarchical keywords
- `/tmp/opencode/lightcraft-android/crates/catalog/src/folders.rs` — folder records and their labels
- `/tmp/opencode/lightcraft-android/crates/catalog/src/rules.rs` — smart-album rule sets
- `/tmp/opencode/lightcraft-android/crates/catalog/src/store.rs:74-309` — `FsStore`, `MemStore`
- `/tmp/opencode/lightcraft-android/crates/catalog/src/{safe_file.rs,lock.rs,log_writer.rs,index.rs,local.rs,tally.rs}` — atomic writes, the single-writer lock, the append-only log, the stack index, local mode, the counters
- `/home/prit_vasani/projects/adobe/app/rust/src/session.rs:57-110` — `CatalogPhoto`, `CatalogAlbum`, `LibraryCatalog`, `lock_catalog`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/import.rs:117-243` — `rate_photo`, `flag_photo`, `set_photo_meta`, `create_album`, `add_photos_to_album`, `remove_photos_from_album`, `add_keyword`, `remove_keyword`, `discard_photo`, `delete_permanently`
- `/home/prit_vasani/projects/adobe/app/lib/edit/library_catalog.dart:23-669` — the Dart catalogue: `CatalogEntryKind`, `ColorLabel`, `CatalogEntry`, `LibraryCatalogStore`, `JsonLibraryCatalogStore`, `LibraryCatalog` (the Notifier) with `syncRecipes`, `setRating`, `setFlag`, `setColorLabel`, `setKeywords`, `createStack`, `unstack`, `exportLibraryBackup`, `importLibraryBackup`
- `/home/prit_vasani/projects/adobe/app/rust/src/api/query.rs:337-417` — `Facet`, `AlbumInfo`, `LibraryOverview`, `photos`, `library_overview`

### Red — Write failing tests first

**Rust test:** create `app/rust/src/catalog/catalog_test.rs`

```rust
// test: stack_groups_related_photos
let cat = catalog_with(vec![1, 2, 3]);
cat.stack(vec![1, 2], 2).unwrap();
assert_eq!(cat.stacks().len(), 1);
assert_eq!(cat.stacks()[0].photos, vec![1, 2]);
```

```rust
// test: date_runs_group_by_capture_day
let runs = date_runs_of(&photos, SortKey::Captured, GroupBy::Day);
assert_eq!(runs.len(), 2);
```

```rust
// test: color_label_round_trips_through_the_journal
cat.set_label(1, ColorLabel::Red);
cat.undo();
assert_eq!(cat.photo(1).unwrap().label, None);
```

```rust
// test: catalog_stats_counts_edited_photos
```

```rust
// test: query_filter_by_camera_and_keyword
// a fielded query "rating:>=3 camera:x2" returns only the matching photos
```

```rust
// test: a_smart_album_rule_set_updates_when_its_photos_change
```

```rust
// test: the_catalogue_survives_a_reopen
// write → close → reopen → the same state
```

**Dart test:** extend `app/test/edit/library_catalog_test.dart`

```dart
test('the Dart catalogue is a projection of the engine catalogue', () async {
  // Given: the engine catalogue owns the state
  // When: the Dart notifier is rebuilt
  // Then: ratings, labels, stacks and keywords match the engine
});
```

### Green — Implement
1. **Rust — promote the catalogue.** Move `session.rs::LibraryCatalog` into a dedicated module `app/rust/src/catalog.rs` with a proper model:
   - `CatalogPhoto` gains: `label: Option<ColorLabel>`, `place: Option<String>`, `people: Vec<String>`, `stack_id: Option<u64>`, `media_kind: MediaKind`, `copyright_status`, `source`, `analysis` (the AI results: faces, semantic masks, depth map presence).
   - `CatalogAlbum` gains: `parent: Option<u64>`, `is_folder: bool`, `rule_set: Option<RuleSet>`, `order: Option<u32>`.
   - `Stack { id, photos, collapsed }` with the top-photo convention.
2. **Rust — the op-based journal.** Every catalogue mutation is an `Op` with an inverse (`journal.rs`): set label, set rating, set flag, set keywords, stack, unstack, move album, add/remove photo, delete, restore. `undo` / `redo` walk the journal; the journal is persisted alongside the catalogue and is bounded in length.
3. **Rust — the query engine.** `Filter` (the LightCraft field set: text, rating op, flag, labels, kind, edited, album, date range, keyword (hierarchical), person, place, camera, lens, folder, merged kind) and `SortKey` + `GroupBy` (`Day`, `Month`, `Year`, `Weekday`) producing `DateRun`s. `library_overview` (`api/query.rs:392`) then returns real facets — cameras, keywords, people, places — instead of empty vectors.
4. **Rust — storage.** A `CatalogStore` trait with an `FsStore` (atomic file writes via temp + rename, an append-only op log, a single-writer lock) and a `MemStore` for tests. The catalogue survives a crash mid-write.
5. **Rust — bridge.** Every `api/import.rs` command now operates on the real catalogue, and new commands cover the new features: `catalog.stack`, `catalog.unstack`, `catalog.setLabel`, `catalog.query`, `catalog.journalUndo`, `catalog.journalRedo`, `catalog.rules`, `catalog.dateRuns`.
6. **Dart — the catalogue becomes a projection.** `library_catalog.dart` stops owning state: `LibraryCatalog` becomes a Riverpod notifier that **loads from the engine** and **writes through** the engine commands, with the local `library.json` kept only as an offline fallback / cache. `syncRecipes` stays (the recipe is still Dart-owned per the architecture), but ratings, flags, labels, keywords and stacks move to Rust.
7. **Dart — UI.** The gallery gains stack grouping (a stack shows its top photo with a badge), date-run headers in the grid, colour-label chips, hierarchical keyword entry, and saved searches (smart albums with rules).

### Refactor
- **One catalogue.** Rust owns it; Dart projects it. Two catalogues is why the Rust library API was unused.
- Every mutation is an op with an inverse, so library operations are undoable like edits.
- The query engine is data, not UI code: the same filter powers the grid, the facets and the saved searches.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test catalog
cargo test journal
cargo test query
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/edit/library_catalog_test.dart
flutter analyze
```

### Definition of Done
- The Rust catalogue is the single owner; the Dart side is a projection with a fallback.
- Stacks, colour labels, date runs, hierarchical keywords and smart-album rules work.
- Library operations are undoable through the op journal.
- `library_overview` returns real facets.
- The catalogue survives a reopen and a crash mid-write.
- `flutter analyze` clean.

## Phase 28: Output Depth — Contact Sheet, Print Packages, Reel/Story Export

### Goal
Ship ApertureX-native outputs: a contact sheet (client proof sheet), multi-photo print package layouts on standard paper sizes, and reel/story export (a short vertical sequence built from graded stills). These are deliberately our own take — not a clone of Lightroom's Print module or Slideshow — scoped so they don't require patent-encumbered codecs.

### Gap IDs
C10, C11.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/engine/src/contact_sheet.rs:12-75` — `Options` (paper, landscape, columns, rows, captions), 150 dpi grid layout, `Document`/`Prepared`
- `/tmp/opencode/lightcraft-android/crates/engine/src/print.rs:14-38` — `MIN_PPI=72`, `MAX_PPI=720`, `MAX_JOB_PAGES=100`, `MAX_PAGE_PIXELS=100_000_000`, `MAX_JOB_PIXELS=200_000_000`, `PageRaster`, `PrintJob`
- `/tmp/opencode/lightcraft-android/crates/engine/src/cmd/print.rs:124-383` — cell add/move/resize/delete/stack/photo/page, auto-layout, new page, export PDF, template save/apply/delete/export/import
- `/tmp/opencode/lightcraft-android/crates/engine/src/slideshow_export.rs:40-749` — `MAX_SECONDS=2h`, `MAX_SLIDES=10_000`, size range 64–8192, video range 64–2160, FPS [24,25,30,60], `Format`, `ExportSettings`, `Request`, `prepare`, `run_to_end`, `blend`
- `/tmp/opencode/lightcraft-android/crates/slideshow/src/settings.rs:8-329` — `Aspect`, `SlideSettings`, `KEYS` (margins, stroke, shadow, backdrop)
- `/tmp/opencode/lightcraft-android/crates/slideshow/src/compose.rs:16-213` — `Rect`, `Layout`, `layout`, `photo_size`, `compose`, `compose_with`
- `/tmp/opencode/lightcraft-android/crates/codecs/src/video.rs:24-832` — `Container`, `Mp4Writer`, `WebmWriter`, `VideoWriter`, `yuv420`, `quantizer`, `Av1Encoder`, `AV1_AVAILABLE`
- `/home/prit_vasani/projects/adobe/app/lib/features/print/print_model.dart:11-313` — `PaperSize`, `PrintOrientation`, `PrintLayoutMode`, `PrintMargins`, `ContactSheetGrid`, `PrintColorManagement`, `PrintJobConfig`, `PrintPhotoItem`
- `/home/prit_vasani/projects/adobe/app/lib/features/print/print_pdf_generator.dart:13-269` — `PrintPdfGenerator`, `_PdfDocumentBuilder` (Dart-side PDF writer, embeds whatever bytes it is given — no grade pass)
- `/home/prit_vasani/projects/adobe/app/lib/features/print/print_screen.dart:11-123` — `printJobConfigProvider`, page/grid preview
- `/home/prit_vasani/projects/adobe/app/lib/features/video/video_model.dart:4-416` — `VideoAudioSettings`, `VideoFramingPreset`, `VideoFitMode`, `VideoTransform`, `VideoTransitionType`, `VideoTransition`, `VideoTextOverlay`, `VideoKeyframe`, `KeyframeTrack`, `VideoClip`
- `/home/prit_vasani/projects/adobe/app/lib/features/video/video_grading_controller.dart:451-464` — `exportCubeLut` (real, to clipboard)
- `/home/prit_vasani/projects/adobe/app/lib/features/video/video_editor_screen.dart:80-96` — `_exportGradedVideo` (300 ms `Future.delayed` + snackbar claiming "Rendered video sequence … at {codec}" — the button lies; no frames are rendered, no encoder exists)
- `/home/prit_vasani/projects/adobe/app/test/features/print/{print_model_test.dart,print_pdf_generator_test.dart,print_screen_test.dart}`, `/home/prit_vasani/projects/adobe/app/test/features/video/{video_model_test.dart,video_editor_screen_test.dart,video_sequence_test.dart,video_grading_controller_test.dart}`

### Red — Write failing tests first
**Rust test:** create `app/rust/src/export/contact_sheet_test.rs`
- `contact_sheet_grid_fits_page_bounds` — A4/Letter page, grid cells within printable area, margins respected
- `contact_sheet_respects_columns_rows_cap` — 1–8 columns, 1–10 rows rejected outside range

**Rust test:** create `app/rust/src/export/print_package_test.rs`
- `print_auto_layout_fills_pages_without_overlap` — cells tile pages, no page exceeds `MAX_PAGE_PIXELS`
- `print_job_pages_cap` — >`MAX_JOB_PAGES` photos rejected

**Rust test:** create `app/rust/src/export/reel_test.rs`
- `reel_emits_decodable_frame_sequence` — N graded frames + manifest; each frame decodes to correct dimensions
- `reel_fades_are_rendered_frames` — crossfade between two stills is baked into the frame sequence, not a metadata hint

**Dart test:** extend `app/test/features/print/print_screen_test.dart` / create `app/test/features/video/reel_export_test.dart`
- `contact_sheet_action_uses_engine_rendered_pages` — tapping contact sheet triggers engine render of each cell
- `reel_export_offers_only_available_codecs` — MP4/WebM offered only when an encoder is configured; otherwise frame-sequence manifest

### Green — Implement
1. **Rust — `app/rust/src/export/contact_sheet.rs`:** paginated contact sheet renderer (paper sizes A4/Letter, 1–8 columns × 1–10 rows, captions, 150 dpi default). Each cell calls the export pipeline so printed pages carry the grade.
2. **Rust — `app/rust/src/print.rs`:** cell-based page-layout engine (add/move/resize/delete cells, cell stack with photos, auto-layout fills pages without overlap, page/paper caps, JSON template save/load).
3. **Rust — `app/rust/src/reel.rs`:** reel export writes a numbered frame sequence + JSON manifest from graded stills. MP4/WebM muxing is **not** fabricated: if no vendored encoder is configured, the UI offers frame-sequence export and the MP4/WebM path returns a clear "encoder not configured" error (the current stub's fake "Rendered video sequence" snackbar is removed).
4. **Dart:** print screen wired to the Rust cell/layout engine (replacing the Dart-only `PrintPdfGenerator` payload path); contact sheet action in the gallery; reel action in the video studio with honest codec availability; print packages/contact sheet share the "render page cell → JPEG" primitive from the export pipeline.

### Refactor
Contact sheet is a specialization of print layout (uniform cell grid). Print/reel share one cell-render primitive. No fake exports: every export button either produces real pixels or reports unavailability honestly.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test contact_sheet print_package reel
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter test test/features/print/contact_sheet_test.dart test/features/video/reel_export_test.dart
flutter analyze
```

### Definition of Done
- Contact sheet honors paper size, columns/rows, captions, margins.
- Print package auto-layout fills pages without overlap within `MAX_PAGE_PIXELS` / `MAX_JOB_PAGES` caps.
- Reel export emits decodable frames + manifest; MP4/WebM only when an encoder is configured.
- No export button lies about rendering.
- `flutter analyze` clean.

## Phase 29: Engineering Grade — Parity Harness, GPU↔CPU Equivalence, Doc Truth, Bridge Surface, CI Gate

### Goal
Make correctness measurable and permanent: an automated preview↔export equivalence harness across a golden recipe matrix; a GPU-shader vs CPU-grade equivalence test; doc truth so the plan and parity docs can't silently drift while gaps are open; a unified bridge surface behind `api/`; and a CI gate that fails on export-format validity regressions. Phase 15 fixes the false oracle claim; Phase 29 turns equivalence into a gated, runnable harness.

### Gap IDs
C13, D1, D2, D4, D6 (D5 memory ceiling partially — the export peak-memory test lands here).

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/gpu/src/lib.rs:72-491` — fallback machinery (`unavailable_reason`, `last_fallback`, `record_fallback`, `available`, `ready`, `set_enabled`, `memory`, `trim_pool`)
- `/tmp/opencode/lightcraft-android/crates/gpu/src/render.rs:505-574` — `try_render`/`render_display` with `OutputDepth`, device proof, overlay
- `/home/prit_vasani/projects/adobe/app/rust/src/export_pipeline.rs:11-16` — the false "byte-for-byte identical" oracle claim; `run_export_tiled` (191-314), `finish_export_frame` (316-339), `grade_in_place`/`apply_advanced_grade_in_place` (343-397)
- `/home/prit_vasani/projects/adobe/app/rust/src/color.rs:2183-2240` — golden corpus (`golden` module, `MACBETH_24`, `generate_test_chart`)
- `/home/prit_vasani/projects/adobe/app/rust/src/api/mod.rs` — the 24 `api/` modules vs crate-root modules (`advanced.rs`, `export_options.rs`, `session.rs`, `color.rs`, `optics.rs`, `raw.rs`, `preview.rs`, `mask.rs`, `spatial.rs`, …)
- `/home/prit_vasani/projects/adobe/app/shaders/lut.frag`, `/home/prit_vasani/projects/adobe/app/lib/color/lut_texture.dart`, `/home/prit_vasani/projects/adobe/app/lib/engine/engine.dart:552-566` (`bakeLut3d`, `gradeRgba`)
- `/home/prit_vasani/projects/adobe/docs/PARITY.md`, `/home/prit_vasani/projects/adobe/docs/IMPLEMENTATION_PLAN.md:85,94` (stale "Partial — none"/"Not started — none" claims), `/home/prit_vasani/projects/adobe/docs/ROADMAP.md`
- `/home/prit_vasani/projects/adobe/.github/workflows/ci.yml` (analyze-and-test job: `flutter analyze`, `flutter test`, `cargo build/test/fmt/clippy`; android_build; release), `/home/prit_vasani/projects/adobe/app/tool/ci/*` (rust_vendor.sh etc.)
- `/home/prit_vasani/projects/adobe/app/rust/examples/gen_corpus.rs` (>100 MP JPEG corpus for tile/seam profiling)

### Red — Write failing tests first
**Rust test:** create `app/rust/src/export/parity_test.rs`
- `preview_equals_export_for_golden_recipe_matrix` — bake the preview base + grade and run `export_full_encoded` for a matrix of recipes (treatment/HDR/redeye/point colour/calibration/LUT); compare within ΔE ≤ 1 mean / MAE ≤ 1/255 per `docs/GOLDEN.md`
- `banded_equals_single_frame_oracle` — `run_export_tiled` matches `run_export_single` (rewritten oracle incl. all stages)

**Rust test:** create `app/rust/src/api/bridge_coverage_test.rs`
- `every_api_module_has_a_dart_counterpart` — list `api/mod.rs` modules; assert no Dart-facing `pub fn` lives outside `api/` (allow-list for internal-only)

**Dart test:** create `app/test/color/gpu_lut_equivalence_test.dart`
- `baked_lut_matches_cpu_grade_within_tolerance` — `bakeLut3d` → trilinear sample vs `gradeRgba`; ΔE ≤ 1 mean

**Dart test:** create `app/test/engine/export_format_validity_test.dart`
- `every_advertised_export_format_decodes_back` — encode each `ExportFormat`, decode back with the `image` Dart package, assert dimensions + header magic

### Green — Implement
1. **Rust — export parity oracle:** rewrite `export_pipeline.rs:11-16` (drop the false byte-for-byte claim); add `run_export_oracle` single-frame reference; property test comparing banded vs oracle across the recipe matrix. Gate in CI: `cargo test parity`.
2. **Dart — GPU↔CPU equivalence:** `bakeLut3d` → sample trilinearly vs `gradeRgba`; assert ΔE ≤ 1 mean / ≤ 2 max per `docs/GOLDEN.md`. Run in `flutter test`.
3. **Rust — bridge coverage:** mirrors for `advanced.rs`/`export_options.rs`/`session.rs` under `api/` (Phase 17 adds them); add a test asserting `api/` is the only Dart-facing surface (cross-check `frb_generated.rs` bindings against crate-root module fns).
4. **CI — export validity gate:** add `tool/ci/check_export_formats.sh` step in `ci.yml` (encode each format, decode back, validate header + dimensions); CI fails on garbage exports.
5. **Memory ceiling:** export path peak memory — when spatial is engaged, avoid allocating the second full-frame `out` buffer (banded geometry/out-buffer); test peak RSS with the `gen_corpus` corpus under the memory budget.
6. **Docs:** update `docs/PARITY.md` and `docs/IMPLEMENTATION_PLAN.md` with Part II status (remove stale "Partial — none"/"Not started — none"); `docs/ROADMAP.md` update; add `tool/ci/check_doc_truth.py` failing when docs claim "fully operational" for a gap still open in the plan ledger.

### Refactor
Single source of truth for export (one `run_export` used by preview and export); oracle and banded path diverge → fail fast in tests; bridge surface is `api/`-only.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test parity test bridge_coverage
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter test test/color/gpu_lut_equivalence_test.dart test/engine/export_format_validity_test.dart
flutter analyze
```

### Definition of Done
- Golden recipe matrix passes preview↔export equivalence.
- Shader vs CPU grade within tolerance.
- Bridge surface is `api/`-only with coverage test.
- CI blocks export-format regressions (new step in `ci.yml`).
- Export peak memory measured under budget on the corpus.
- `docs/PARITY.md` / `docs/IMPLEMENTATION_PLAN.md` match the plan; doc-truth CI check passes.
- `flutter analyze` clean.

## Phase 30: Format Depth — HEVC/HEIF Decode, Missing Encoders, Known-Gaps Closure

### Goal
Close the remaining open loops: a real HEIC/AVIF decode path (today only the embedded JPEG preview is extracted — files without a preview throw, per the AGENTS.md policy we keep), WebP encode so the "export breadth" claim (PSD/JXL/AVIF/RenderedDNG + WebP) is honest, double exposure (Dart recipe field `DoubleExposureLayer` exists with no Rust implementation — Part I "Known Gaps"), and camera calibration wiring into the canonical grade.

### Gap IDs
C14, C15, plus Part I "Known Gaps" (double exposure, camera calibration) — see the addendum below the gap ledger.

### Context files to read
- `/tmp/opencode/lightcraft-android/crates/heif/src/lib.rs:40-101` — `Info`/`Options`/`Colour`/`Decoded`/`Error`; `probe:148`, `decode:239`, `decode_thumbnail:247`
- `/tmp/opencode/lightcraft-android/crates/heif/src/ycc.rs:112-232` — YCbCr upsampling/to_rgb16/put_alpha; `/tmp/opencode/lightcraft-android/crates/heif/src/orient.rs:85` — `irot`/`imir`/`clap` application; `vui.rs:31`, `census.rs:30`
- `/home/prit_vasani/projects/adobe/app/rust/src/decode.rs:77-83` — `decode_heic` (embedded preview only)
- `/home/prit_vasani/projects/adobe/app/rust/src/export.rs:141-305` — `encode_isobmff_container` (JPEG-in-ISOBMFF, honest `mif1`/`jpeg` branding), `encode_heic`/`encode_avif`
- `/home/prit_vasani/projects/adobe/app/rust/src/export_options.rs:71-73` — `Webp`/`Jxl` return "not yet implemented"
- `/home/prit_vasani/projects/adobe/app/rust/vendor/` — `image-0.25.10` (vendored, transitive via `rawler`; WebP encoder available), `jxl-oxide-0.12.6` (decode-only, no encoder)
- `/home/prit_vasani/projects/adobe/app/lib/edit/recipe.dart:1366` — `DoubleExposureLayer` (Dart-only)
- `/home/prit_vasani/projects/adobe/app/lib/edit/camera_calibration_editor.dart` — Dart UI; Rust `apply_camera_calibration` exists (`color.rs:610`, `api/color.rs:713`) but isn't wired into preview/export
- `/home/prit_vasani/projects/adobe/app/tool/ci/rust_vendor.sh` — offline vendor-tree check; any new direct dep needs re-vendor + THIRD_PARTY.md entry

### Red — Write failing tests first
**Rust test:** create `app/rust/src/decode/heif_test.rs`
- `heif_probe_reports_dimensions_and_orientation` — `ispe`/`irot` parsed
- `heif_decode_returns_orientation_applied_pixels` — primary item decoded with `clap` crop
- `heif_strict_validation_rejects_garbage` — malformed container errors, never blank/placeholder

**Rust test:** create `app/rust/src/export/webp_test.rs`
- `webp_encode_decodes_back` — encode via `image` crate, decode back, dimensions + content match

**Dart test:** extend `app/test/edit/double_exposure_test.dart`
- `double_exposure_blend_reaches_engine` — changing opacity/mode changes preview pixels
- `double_exposure_survives_export` — exported PNG contains the blended second layer

**Dart test:** extend `app/test/edit/camera_calibration_test.dart`
- `calibration_shadow_tint_reaches_export_pixels` — exported PNG shifted by calibration

### Green — Implement
1. **Rust — `app/rust/src/heif.rs`:** item-level HEIF decode — parse `ftyp`/`meta`/`iloc`/`iinf`/`ipco`/`ispe`/`irot`/`imir`/`clap`; decode primary item with YCbCr→RGB16 upsampling; honor orientation and crop; strict validation errors on malformed containers (no blank placeholders). The embedded-preview fast path stays preferred; this path handles files without previews.
2. **Rust — WebP encode:** add `image` crate as a direct dependency (already vendored as a transitive dep of `rawler`; `tool/ci/rust_vendor.sh --check` must pass), implement lossless WebP encode via `image::codecs::webp::WebPEncoder`. JXL decode honored; JXL encode stays "unsupported" with a clear error + capability flag (jxl-oxide is decode-only).
3. **Rust — `app/rust/src/double_exposure.rs`:** blend two RGBA frames (opacity + mode: normal/screen/multiply/soft-light/overlay) in the canonical pipeline (preview base + banded export).
4. **Rust — camera calibration:** wire `apply_camera_calibration` into the export pipeline and preview bake via recipe fields (shadow tint/red hue/etc.).
5. **Dart:** double exposure + calibration controls in the editor UI; preview==export parity for both (tie to Phase 15/29 oracle).
6. **Bridge:** new `api/` fns for HEIF decode status + double-exposure params; `flutter_rust_bridge_codegen generate`.
7. **THIRD_PARTY.md:** entry for `image` crate if added as a direct dependency.

### Refactor
HEIC/AVIF decode policy stays (embedded-preview fast path preferred, clear errors otherwise); HEIF item decode is an *additional* path. Export matrix honesty: formats advertise capabilities via `export_capabilities()`; UI hides unavailable ones.

### Commands
```sh
cd /home/prit_vasani/projects/adobe/app/rust
cargo test heif_test webp_test double_exposure camera_calibration
cargo fmt
cargo clippy --all-targets -- -D warnings
cd ../app
flutter_rust_bridge_codegen generate
flutter test test/edit/double_exposure_test.dart test/edit/camera_calibration_test.dart
flutter analyze
```

### Definition of Done
- HEIF containers decode or fail with a clear error (never blank/placeholder).
- WebP encodes and decodes back round-trip; JXL encode reports "unsupported" honestly.
- Double exposure and camera calibration change preview pixels AND export pixels.
- Bridge regenerated; `flutter analyze` clean.
- THIRD_PARTY.md updated for any new direct dep.

---

## Part II — Execution Order & Verification Summary

**Order:** 14 → 15 → 16 → 17 → 18 → 19 → 20 → 21 → 22 → 23 → 24 → 25 → 26 → 27 → 28 → 29 → 30. Phases 14–19 (fidelity + wiring) land before any new capability; 20–30 build capabilities on that foundation.

**Full gap closure:**
- A1/A4/A6 → 14; A2/A3 → 15; A5 → 18
- B1/B3–B8 → 17; B2 → 16; B9 → 16, 27; B10/B11 → 15
- C1 → 20; C2 → 21; C3 → 26; C4 → 19; C5 → 22; C6 → 23; C7 → 24; C8/C9 → 25; C10/C11 → 28; C12 → 27; C13 → 29; C14/C15 → 30
- D1/D2/D4/D6 → 29; D3 → 19; D5 → 17, 19 (+29 export memory ceiling)

**Command reference (run from `/home/prit_vasani/projects/adobe/app`):**
- Dart: `flutter pub get && flutter analyze && flutter test`
- Rust: `cd ../rust && cargo test && cargo fmt --check && cargo clippy --all-targets -- -D warnings`
- Bridge (after `rust/src/api/*` changes): `flutter_rust_bridge_codegen generate`
- CI-style: `flutter analyze && flutter test && (cd rust && cargo test && cargo fmt --check && cargo clippy --all-targets -- -D warnings)`

**Part II is complete when:** every phase's Definition of Done is met, the gap ledger shows every gap mapped to a phase with passing tests, `flutter analyze` + `flutter test` + `cargo test` + `cargo fmt --check` + `cargo clippy --all-targets -- -D warnings` are all green, and `docs/PARITY.md` / `docs/IMPLEMENTATION_PLAN.md` reflect the shipped status.

---

## Part II — IMPLEMENTATION COMPLETE

All phases (14–30) are implemented, tested, and committed on branch
`feat/engine-subsystems-and-i18n`.

**Commits:**
- `8990dbd9` feat(engine): Phase 24 place awareness + Phase 25 HDR merge and panorama
- `153ae798` feat(engine): Phase 26 Denoise Model Manager — pluggable denoiser contract
- `ac2d688f` feat(engine): Phase 27 Catalogue Depth — Rust catalogue as single owner
- `811c1013` feat(engine): Phase 28 Output Depth — Contact Sheet, Print Packages, Reel Export
- `b8b10620` feat(engine): Phase 29 Engineering Grade — parity harness, bridge coverage
- `35ee88b4` feat(engine): Phase 30 Format Depth — HEIC/HEIF decode, WebP encode round-trip

**Verification (all green at time of completion):**
- 724 Rust tests pass (`cargo test`)
- 1671 Dart tests pass (`flutter test`)
- `flutter analyze` clean
- `cargo fmt --check` clean
- `cargo clippy --all-targets -- -D warnings` clean

Gap ledger status:
- A1–A6 → closed via phases 14–15, 18
- B1–B11 → closed via phases 15–17, 27
- C1–C15 → closed via phases 20–30
- D1–D6 → closed via phases 17, 19, 29

Part II is complete. The plan is fully implemented.
