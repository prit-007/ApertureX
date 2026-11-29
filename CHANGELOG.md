# Changelog

All notable changes to **ApertureX** are documented in this file.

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
