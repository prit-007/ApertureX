# Changelog

All notable changes to **ApertureX** are documented in this file.

## [4.5.1] - 2026-12-21

### Fixed
- **Editor Aspect Ratio, Ruby Peeks & Color Picker:** Defaulted `zeroCopyTextureProvider` to `false` so normal display matches Before compare via `CanvasPainter` (`lut.frag`) with `_baseRgba` always populated.
- **Lightroom Bottom Sheet UX:** Removed the 75% canvas `minHeight` floor, adjusted `_sheetFractions` (`0.28 / 0.42 / 0.72`), and compacted header bars so controls are visible and scrollable.
- **Color Range & Point Color Eyedroppers:** Wired `MaskKind.colorRange` tap sampling in `NodeOverlay` and `onPickFromImage` in `PointColorEditor`.

### Changed
- **Faster Scrubbing:** Leading-edge spatial rebake (0ms timer), `25³` scrub LUT (`80ms` settle), and parallel base + LUT rebuilds.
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
