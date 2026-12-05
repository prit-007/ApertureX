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

---
