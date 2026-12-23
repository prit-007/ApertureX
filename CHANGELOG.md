# Changelog

All notable changes to **ApertureX** are documented in this file.

## [4.5.2] - 2026-12-23

### Fixed
- **EXIF Orientation & Before/After Alignment:** Applied `raw::apply_orientation` in `api/raw.rs` with RAW embedded preview orientation fallback in `preview.rs`/`decode.rs` so camera-captured portraits open upright instead of upside down, and aligned Before/After `_drawCompareImage` transforms in `canvas_painter.dart` / `image_canvas.dart`.
- **Stale Preview & Cache Keys:** Completed `plan_geo_hash` in `preview.rs`, added `depth_ptr` (`Arc::as_ptr`) to `BlurStageKey` so swapping equal-size AI depth models invalidates cached blur, added `gradeGlobalHue/Sat/Lum` to `gradeKeyOf` (splitting wheels into their own `Object.hash` group), checked `shaderLabPreset == 0` in `SpatialSpec.isNeutral`, and completed `EditRecipe.settingsHash` across vignette/grain/sharpen/denoise/optics/grading/curves/film/shaderLab/blur/masks/patches.
- **Crisp Zoom & Live Export Preview:** Cached full-frame JPEG decode in `decode_jpeg_roi` (`api/decode.rs`), raised desktop `_maxPreviewDim` to `2560`, wired real `sourceWidth`/`sourceHeight`, and applied live geometry/spatial/quality updates in the Export screen preview (so watermarks match exported orientation).
- **AI Plugin Store & ONNX Session Caching:** Stopped `AiPluginNotifier._loadFromPrefs()` from falling back to an unrelated plugin when a persisted active ID is missing (now drops stale mappings and clears the Rust engine slot), cached `ort::session::Session` instances by `(path, file_len, modified_secs)` in `ml.rs`, and accepted any square output plane for ONNX depth and segmentation models.

### Changed
- **Desktop Gallery & Calm Lightroom Export:** Added desktop `NavigationRail` and 7-column grid layout in `gallery_screen.dart` / `staggered_photo_grid.dart`, and streamlined `export_screen.dart` into a calmer Lightroom-style desktop split layout.
- **Promotional Site Darkroom Redesign & Heroes:** Redesigned `site/` around charcoal (`#111110`), archival white (`#ECEAE4`), and optical brass (`#E2A44F`), upgraded `ApertureHero.vue` with a strictly circular 1:1 machined rotating f-stop dial (`f/16 → f/1.2`, curved iris blades with zero clipping), upgraded `Marquee.vue` to parallel counter-scrolling brass/charcoal ribbons, removed legacy cyan glows in `ScreensDemo.vue`, and cleaned up unused components.
- Bumped application version to `4.5.2+13` and Rust crate `rust_lib_aperturex` to `4.5.2`.

## [4.5.1] - 2026-12-23

### Added
- **AI Lens Blur & Creamy Bokeh:** Depth Anything V2 inversion, guided upsampling, creamy optical bokeh synthesis, no-subject info dialog, and Draw Blur Layer control.
- **UX & Haptics Polish:** Selection haptics on sheet snaps/toggles, neutral-detent ticks, modified indicator dots across Tone Curve / Color Grading / HSL Mixer, light-mode master curve contrast, and enriched tap-to-type numeric value sheet (label, range, default, Reset button) with zero-delay long-press reset.

### Fixed
- **Editor Aspect Ratio, Ruby Peeks & Color Picker:** Defaulted `zeroCopyTextureProvider` to `false` so normal display matches Before compare via `CanvasPainter` (`lut.frag`) with `_baseRgba` always populated, and fixed the Ruby Peeks toggle.
- **Detailed ROI Zoom:** Prevented low-res downscale shift when zoomed in and triggered ROI tiles on 100% zoom (`16ms` debounce).
- **Lightroom Bottom Sheet UX:** Removed the 75% canvas `minHeight` floor, adjusted `_sheetFractions` (`0.28 / 0.42 / 0.72`), and compacted header bars so controls are visible, draggable, and scrollable.
- **Color Range & Point Color Eyedroppers:** Wired `MaskKind.colorRange` tap sampling in `NodeOverlay` and `onPickFromImage` in `PointColorEditor`.
- **Undo & Activity Lifecycle:** Fixed `FocusRingWidget` to commit once per drag, released drag/edit-activity leases on dispose across sliders, jog dial, curve, and grading wheels, and replaced remaining silent `catch` blocks with `axLog`.

### Changed
- **Faster Scrubbing & Multi-Core Spatial Engine:** Leading-edge spatial rebake (0ms timer), `17³` scrub LUT (`80ms` settle to `65³`), parallel base + LUT rebuilds, Rayon parallelization across `spatial.rs` blur/sharpen/clarity/denoise/dehaze/film kernels, and chunked multi-core dispatch for NEON/SSE `simd.rs` kernels.
- Bumped application version to `4.5.1+12` and Rust crate `rust_lib_aperturex` to `4.5.1`.

## [4.5.0] - 2026-12-20

### Added
- **Typed Engine Session & Subsystems (#186):** Persistent `EngineSession` command router, disk decode cache with memory-budget eviction, full photo/geometry/mask/spot/facet queries, `DenoiseTwin` FFI blend, OkLCh HSL mixer with 8-point Point Color cap, lensfun/DNG opcode optics, Highlight/Color/PaintOverlay vignettes, Crystal grain, process migration, XMP auto-write, `.dcp` camera profile import, luminance/depth range masks, and stylus pressure/device filtering.
- **Phases 25–30 Studio Features (#188):** Point Color, Camera Calibration, Double Exposure, Guided Upright Transform, HDR/Panorama merge (`merge::{hdr, pano}`), offline GeoNames reverse-geocoding & GPX tagging, Denoise Manager, Print Auto-Layout & Contact Sheet, Video Reel export, and Catalog stacking/undo/redo sync.
- **Six-Language Localization (#186):** Complete UI translations for English, Hindi, Gujarati, Japanese, German, and Spanish.

### Fixed
- **Vivo Android 11 Gallery Permission (#189):** Eliminated startup permission race in `MainActivity.onCreate()`, added `getPermissionState()` and album-list fallbacks in `PhotoGallerySource`, and added `AppLifecycleState.resumed` auto-reload in `GalleryScreen`.
- **Stretched Editor Images (#189):** Applied EXIF orientation (`1..=8`) in Rust `decode::dimensions` and `decode::decode_rgba`, added `PreviewTextureChannel.resize` / mismatch fallback in `ImageCanvas`, and switched `RawImage` fallback to `BoxFit.contain`.
- **Code Audit & Wiring (#187):** Fixed Place geocode/GPX parsing and completed Phase 14–24 UI wiring.

### Changed
- Bumped application version to `4.5.0+11` and Rust crate `rust_lib_aperturex` to `4.5.0`.

## [0.4.0] - 2026-11-29

### Added
- **"Steal the Look" Reference Color & LUT Matcher:** Rust `match_reference_look` transfers linear-light tonal contrast, 3-zone shadow/mid/highlight palette, and saturation from any reference photo, with one-tap `.cube` 3D LUT export from the snackbar.
- **Broadcast Scopes Drawer:** Rust `BroadcastScopes` (`broadcast_scopes_graded`) and swipeable `Histogram → Luma Waveform → RGB Parade → Skin-Tone Vectorscope` drawer.
- **Optical & Cinema FX Lab:** `Black Pro-Mist`, `800T Halation`, `Anamorphic Streak`, and `Orton Glow` shaders in Rust (`shader_lab_effect`), styled with `ProSurface.pill` controls.
- **Plug-and-Play Neural Object Eraser:** `AiTask.inpainting` and community LaMa Fourier Inpainting (`lama-inpaint-512`, Apache-2.0) plugin entry.
- **Pro-Mark Crop Overlays & Burst Culling:** `Golden Triangle`, `Fibonacci`, `IG 4:5`, `9:16 Reels`, and `Print 3:2` safe-zone overlays; `PhotoQualityEvaluator.pickBestInBurst` and live Tether focus/sharpness badge.
- **Snapshot & History Parameter Diff Inspector:** `RecipeDiff.compute` & `RecipeDiffSheet` wired into History DAG nodes and Snapshots.
- **Parallax Hero History DAG (200+ Edits):** Multi-branch `_DagLanePainter` curved rails, scroll-driven Hero summary card with **"Root"** quick jump, and per-node A/B split compare & diff inspection.
- **Cross-Device Input & Agile Shells:** Cursor-anchored mouse scroll-wheel zoom, `MouseRegion` cursors, right-click canvas context menu, `J` (clipping zebras), `P` (pick), `Z` (100% zoom) shortcuts, foldable hinge-aware splitting, and persisted `sidebarSideProvider` / `layoutDensityProvider` preferences.

### Changed
- Bumped application version to `0.4.0+10` and Rust crate `rust_lib_aperturex` to `0.4.0`.
- Upgraded darkroom theme, Snapseed radial menu & tool ergonomics, Lightroom-style mask handles/overlays, and gallery-to-editor Hero transitions.

## [0.3.9] - 2026-11-01
- Initial public release with dual Lightroom/Snapseed shells, Depth Anything V2 bokeh, 16-bit scene-linear RAW pipeline, C2PA provenance, Pro Print Studio, Video Color Studio, and Tethered Capture.
