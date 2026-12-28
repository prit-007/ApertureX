# Changelog

All notable changes to ApertureX are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/), and this project adheres to
[Semantic Versioning](https://semver.org/).

## [0.6.0] - 2026-12-28

Modular Plugin & Control Studio, Rust math formula & declarative `RustPipelineSpec` execution, Lightroom/Photoshop-grade lighting & effects math, full-body segmentation refinement, and OpenGLES orientation fix.

### Important Notices
- **OpenGLES Editor Orientation Fix:** Removed the redundant `IMPELLER_TARGET_OPENGLES` `uv.y` flip in `shaders/lut.frag` so the live edited canvas stays upright across all Android/Impeller devices.
- **FOSS AI Model Catalog:** Replaced `rmbg-1.4` with Apache-2.0 `isnet-general-use`, added verified `.onnx` URLs + SHA-256 checksums, and upgraded Community Plugin #1 to `depth-anything-v2-base`.

### Added
- **Modular Plugin Studio & Workspace Customizer:** `PluginBuilderScreen` (Simple + Pro `RustPipelineSpec` modes), `WorkspaceCustomizerScreen`, strict manifest validation, and scoped per-plugin cards in both Lightroom and Snapseed shells.
- **Rust Formula & Generic ONNX Execution:** Parallel `formula.rs` synced to live preview & export, `upscale`/`inpaint` ONNX slots, `plugin_pipeline.rs` (`pad_canvas` AI Image Expansion), and `LogsScreen` copy/search/export/share.

### Improved
- **Pro Lighting, Effects & Segmentation:** Linear Exposure highlight shoulder, Oklab Highlights/Shadows, guided Texture, scene-linear Dehaze & Vignette, and letterboxed + guided full-body subject segmentation.

## [0.5.5] - 2026-12-27

Bug-fix release addressing upside-down camera images, Before/After alignment, stale preview/vignette/AI cache keys, crisp zoom, live export preview, ONNX plugin session caching, desktop gallery/export layout, and promotional site heroes.

### Fixed
- **EXIF Orientation & Before/After Alignment:** Applied `raw::apply_orientation` in `api/raw.rs` with RAW embedded preview orientation fallback in `preview.rs`/`decode.rs` so camera-captured portraits open upright instead of upside down, and aligned Before/After `_drawCompareImage` transforms in `canvas_painter.dart` / `image_canvas.dart`.
- **Stale Preview & Cache Keys:** Completed `plan_geo_hash` in `preview.rs`, added `depth_ptr` (`Arc::as_ptr`) to `BlurStageKey`, added `gradeGlobalHue/Sat/Lum` to `gradeKeyOf` (splitting wheels into their own `Object.hash` group), checked `shaderLabPreset == 0` in `SpatialSpec.isNeutral`, and completed `EditRecipe.settingsHash` across vignette/grain/sharpen/denoise/optics/grading/curves/film/shaderLab/blur/masks/patches.
- **Crisp Zoom & Live Export Preview:** Cached full-frame JPEG decode in `decode_jpeg_roi` (`api/decode.rs`), raised desktop `_maxPreviewDim` to `2560`, wired real `sourceWidth`/`sourceHeight`, and applied live geometry/spatial/quality updates in Export preview so watermarks match exported output.
- **AI Plugin Store & ONNX Session Caching:** Dropped stale persisted plugin IDs on launch (clearing the Rust engine slot instead of assigning an unrelated plugin), cached `ort::session::Session` instances by `(path, file_len, modified_secs)` in `ml.rs`, and accepted any square output plane for ONNX depth and segmentation models.

### Changed
- **Desktop Gallery & Calm Lightroom Export:** Added desktop `NavigationRail` and 7-column grid layout in `gallery_screen.dart` / `staggered_photo_grid.dart`, and streamlined `export_screen.dart` into a calmer Lightroom-style desktop split layout.
- **Promotional Site Darkroom Redesign & Heroes:** Redesigned `site/` with warm charcoal/brass editorial typography, a strictly circular 1:1 rotating f-stop aperture dial (`f/16 → f/1.2`, zero blade clipping), parallel counter-scrolling marquee ribbons, and warm darkroom styling in `ScreensDemo.vue`.
- Bumped application version to `0.5.5+13` and Rust crate `rust_lib_aperturex` to `0.5.5`.

## [4.5.1] - 2026-12-23

### Added
- **AI Lens Blur & Creamy Bokeh:** Depth Anything V2 inversion, guided upsampling, creamy optical bokeh synthesis, no-subject info dialog, and Draw Blur Layer control.
- **UX & Haptics Polish:** Selection haptics on sheet snaps/toggles, neutral-detent ticks, modified indicator dots across Tone Curve / Color Grading / HSL Mixer, light-mode master curve contrast (`scheme.onSurface`), and enriched tap-to-type `_ValueSheet` (parameter label, range, default, `Reset` button) with instant tap + long-press reset on `_ValueField`.

### Fixed
- **Editor Preview Aspect Ratio & Ruby Peeks / TAT:** Defaulted `ZeroCopyTextureSettings` (`zeroCopyTextureProvider`) to `false` so normal display uses the same GPU 3D-LUT `CanvasPainter` (`lut.frag`) path as the Before compare view, eliminating Android `SurfaceProducer` vertical stretching and keeping `_lut` and `_baseRgba` available for Ruby Peeks and Color Picker sampling.
- **Detailed ROI Zoom:** Prevented low-res scrub downscale when zoomed in and triggered ROI tiles on 100% zoom (`16ms` debounce).
- **Lightroom Bottom Sheet Usability:** Removed the rigid `75%` canvas `minHeight` floor in `app_shell.dart` and updated `_sheetFractions` (`peek: 0.28`, `half: 0.42`, `full: 0.72`, `_minPeekHeight: 220.0`) with sleeker header bars (`36/34/30px`) so sliders are immediately visible, draggable, and scrollable.
- **Color Range & Point Color Eyedroppers:** Added `MaskKind.colorRange` sampling to `NodeOverlay._place()` and wired `onPickFromImage` in `PointColorEditor`.
- **Drag Lifecycle, Undo History & Logging:** Fixed `FocusRingWidget` to commit once per drag, released `EditActivity` leases on dispose across sliders, jog dial, tone curve, and color grading wheels, and replaced remaining silent `catch` blocks with `axLog`.

### Changed
- **Lower Scrub-to-Display Latency & Multi-Core Engine:** Removed the 16ms `Timer` on `baseChanged` in `ImageCanvas._scheduleRebake`, lowered `_scrubLutSize` to `17` (`80ms` settle to `65³`), parallelized `_rebuildBase` + `_rebuildLut` via `Future.wait`, parallelized `spatial.rs` blur/sharpen/clarity/denoise/dehaze/film kernels with Rayon, and added Rayon chunked dispatch across all 7 NEON/SSE kernels in `simd.rs`.
- Bumped application version to `4.5.1+12` and Rust crate `rust_lib_aperturex` to `4.5.1`.

## [4.5.0] - 2026-12-20

Full Lightcraft→ApertureX engine parity, six-language localization, Android 11 gallery permission fix, and EXIF-accurate editor viewport.

### Added
- **Typed Engine Session & Subsystems (#186):** Persistent `EngineSession` command router, disk-backed decode cache with memory-budget eviction, full `api/query.rs` photo/geometry/mask/spot/facet queries, `DenoiseTwin` FFI blend, OkLCh partition-of-unity HSL mixer with 8-point Color cap, lensfun/DNG opcode optics, Highlight/Color/PaintOverlay vignette styles, Crystal grain, process-version migration, XMP auto-write, `.dcp` camera profile import, luminance/depth range masks, and stylus `PointerDeviceKind` + pressure support.
- **Phases 25–30 Studio Features (#188):** Point Color, Camera Calibration (Shadows Tint + RGB Primary Hue/Sat), Double Exposure (`blend_frames` in Rust + export pipeline), Guided Upright Transform, HDR/Panorama merge via `merge::{hdr, pano}`, Place Awareness offline reverse-geocoding (GeoNames) + GPX track matching, Denoise Manager, Print Auto-Layout & Contact Sheet, Video Reel frame-sequence export, and Catalog stacking/undo/redo sync.
- **Six-Language Localization (#186):** Full UI localization across English, Hindi, Gujarati, Japanese, German, and Spanish (`i18n_guard_test.dart` enforced).
- **CI & Bridge Verification:** Per-function `bridge_coverage_test.rs`, export format validity checks (`WebP`, `JPEG XL`, `AVIF`, `HEIC`), and `material_ui` migration.

### Fixed
- **Vivo Android 11 Gallery Permission (#189):** Removed concurrent `requestStoragePermissionIfNeeded()` race in `MainActivity.onCreate()`, added explicit `RequestType.image` + `getPermissionState()` & album-list fallback in `PhotoGallerySource`, updated `GalleryController` permission state on retry, and added `WidgetsBindingObserver` auto-reload on `AppLifecycleState.resumed`.
- **Stretched Editor Images (#189):** Applied EXIF orientation (`1..=8`) in Rust `decode::dimensions` and `decode::decode_rgba`, added `PreviewTextureChannel.resize` + dimension-mismatch fallback in `ImageCanvas`, and switched `RawImage` fallback to `BoxFit.contain`.
- **Code Audit Fixes (#187):** Resolved Place geocode tab/comma delimiter detection, GPX closing-tag parsing, and remaining Phase 14–24 UI wiring gaps.

### Changed
- Bumped application version to `4.5.0+11` and Rust crate `rust_lib_aperturex` to `4.5.0`.

## [0.4.0] - 2026-11-29

Pro Darkroom UI/UX overhaul, telephoto/Russian lens bokeh, and Rust ROI optimization.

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

Dual-Model AI UX Enhancement, Youth-Centric Presets, and Android 10 Gallery Permission Fix.

### Added
- **Dual-Model AI Depth Confidence** — `depth_confidence()` returns a [0,1] reliability score based on input image luminance variance, so the UI can warn when depth estimation is unreliable (textureless surfaces, uniform color).
- **Face Detection Availability** — `face_detection_available()` distinguishes "no faces detected" from "AI feature disabled" so the UI can gate face-aware features appropriately.
- **One-Tap AI Portrait Blur** — `blur_apply_portrait()` detects faces via YuNet, estimates depth via Depth Anything V2, places the focal plane on the highest-scoring face, and applies background blur (default amount 0.4) with the subject protected. Falls back to center-focused depth blur when no faces are detected.
- **Face-Aware Auto-Tone** — `auto_tone_with_faces()` weights pixels inside detected face boxes 2x in luminance and color-balance calculations, optimizing exposure and white balance for faces rather than the whole scene.
- **Smart Preset Chips** — `ContentClassifier.classify()` maps face count + depth confidence + brightness to preset category + specific preset IDs. `RecommendedPresetsChipRow` renders primary + alternate preset chips in the Looks Sheet catalog tab; tapping applies the preset via `RecipeController` (never auto-applies).
- **15 Youth-Centric Presets** — Gen Z Kodachrome, Y2K Bedroom Pop, Soft Core, Indie Sleaze, Main Character, Clean Girl, Dark Academia, VHS Camcorder, Digital Disposable, Cottagecore Youth, Neon Midnight, Sunset Picnic, Beach Day, Rooftop Hangout, K-Pop Concert, Street Fashion, Festival Glow, Anime Con.

### Fixed
- **Android 10 Gallery Permission** — `READ_MEDIA_IMAGES` / `READ_MEDIA_VISUAL_USER_SELECTED` are Android 13+ (API 33) permissions and are invalid on API 29; now correctly gated with `minSdkVersion="33"`. Added `android:requestLegacyExternalStorage="true"` so scoped storage doesn't block shared media access on API 29. Added runtime `READ_EXTERNAL_STORAGE` request in `MainActivity.kt` for API ≤ 32. Resolves the "Photo access denied" / empty gallery issue on Android 10.

### Changed
- **Version bumped to 0.3.9 across pubspec.yaml, Cargo.toml, and documentation.**

## [0.3.7] - 2026-10-31

Curated Master Preset Catalog, 3-Way Color Grading Wheels, 8-Band HSL Mix, Depth Anything V2 Bokeh & UI Ergonomics Polish.

### Added
- **Curated Master Preset Catalog (`PresetCatalog`)** — 55+ master-grade color grading presets categorized across Cinema, Anime, Nature, Indian Heritage, Travel, Portraits, and Analog Film.
- **Precision 3-Way Color Grading Wheels** — Full professional colorist control over shadows, midtones, and highlights (Hue, Saturation, Luminance, Blending, and Balance) across all presets and tools.
- **8-Band HSL Mix Vectors** — Dedicated Hue, Saturation, and Luminance shifts per primary/secondary color band (Red, Orange, Yellow, Green, Aqua, Blue, Purple, Magenta) integrated into `ToolDefinition` and `EditRecipe`.
- **Iconic Cinema & Anime Expansion** — 34 cinematic presets including *Oppenheimer*, *Interstellar*, *Pulp Fiction*, *Fight Club*, *La La Land*, *The Revenant*, *Drive*, *The Batman trilogy* (Bale, Pattinson, Affleck), *John Wick 1–4*, *The Terminator*, *Avatar*, *Ready Player One*, *Anime: Shinkai Sky*, *Anime: Spirited Away*, *Anime: Ghibli Garden*, *Anime: Neo-Tokyo Akira*, *Anime: 90s Retro Cel*, and *Anime: Cyberpunk Edgerunners*.
- **Indian Weddings, Cultural Festivals & Legendary Analog Film** — *Universal Brilliance*, *Royal Indian Wedding*, *Desi Festive: Diwali & Holi*, *Royal Heritage: Rajasthan*, *Kerala Monsoon & Backwaters*, *Bollywood Golden Hour*, *Leica M Monochrom*, *Vintage Kodachrome 64*, *Fuji Velvia 50*, and *Cinestill 800T*.
- **Dedicated About App & Developers Screen** — Dedicated screen celebrating Developer's Paradise and Prit Vasani, complete GPL-3.0 license viewer, and categorized third-party open-source components breakdown.
- **AI Neural Forge & Downloaded Plugin Lifecycle** — Automatic on-device model file persistence, multi-task engine synchronization (`AxEngine.setActiveMlModel`), and instant active status for community and custom AI models across Depth, Subject Masking, Portrait Hair, Sky Segmentation, and Denoise.
- **Depth Anything V2 Monocular Depth Bokeh Integration** — Optical thin-lens Circle-of-Confusion physical blur with 7 iris aperture blades: Circle, Pentagon, Hexagon, Septagon, Cat's Eye (anamorphic), Soap Bubble (optical bloom), and Swirl (petzval).
- **Calibrated Depth Convention Synchronization** — Synchronized monocular depth plane disparity calculations so near foreground objects accurately map to 0.0 and distant backgrounds map to 1.0, matching the thin-lens optical physics engine.
- **Depth Visualizer Heatmap** — Real-time false color depth map visualizer overlay (`generate_depth_visualizer_rgba`) aiding focal plane inspection.
- **Rubylith Mask Overlay Customization** — Adjustable mask inspection overlay color (Red, Green, Blue, Magenta) and opacity sliders in `BrushMaskSettings`.
- **Fast-Proxy Viewport Scrubbing** — Sub-sampled fast proxy routing (`_fastProxyHandle`) providing silky 120 FPS slider scrub responsiveness with seamless full-res switch on release.
- **Searchable Looks Sheet UI** — Multi-category filter chips (`Wrap` of `FilterChip`), instant search field, depth indicators, and one-tap open-standard QR code sharing.

### Changed
- **Version bumped to 0.3.7 across pubspec.yaml, Cargo.toml, and documentation.**
- **Community Hub & Navigation Polish** — Extended bottom padding and `SafeArea` for FAB buttons on Community Presets and Plugins tabs, preventing content obstruction.
- **Structured Settings UI** — Card-grouped sections in Settings Sheet with detailed image shooting telemetry (lens make, bit depth, 35mm equivalent focal length, altitude).
- **Dynamic Live App Versioning** — App version dynamically injected from `PackageInfo` / `pubspec.yaml` with automatic fallback.

## [0.3.5] - 2026-10-31

Pro Studio Editing Suite, Output Sharpening, Auto Upright, Smart Collections, Video Suite & Culling.

### Added
- **Targeted Output Sharpening** — Media-specific convolution profiles for Screen (3×3 unsharp), Print Matte (5×5 broad high-boost), Print Glossy (3×3 micro-contrast), and Web Compression (`outputSharpenMedia`, `outputSharpen` — ADR 0024).
- **Auto Upright Perspective Geometry** — Sobel vertical divergence gradient analysis automatically leveling horizon tilt and rectifying architectural keystone perspective (ADR 0024).
- **Edge-Aware Auto Mask Brush** — `MASK_AUTO_BRUSH` dynamically measuring Euclidean color distance to constrain brush strokes to subject boundaries (ADR 0024).
- **Depth Range Mask** — `MASK_DEPTH_RANGE` slicing monocular depth map planes with smooth feathering (ADR 0024).
- **Skin-Aware Auto Tone Refinement** — Chromatic skin prior protection ($10^\circ \le H \le 45^\circ$, $R > G > B$) preserving facial warmth, coupled with continuous $p_{99}/p_{99.9}$ highlight clipping recovery and $p_1/p_{0.1}$ shadow lift.
- **Dynamic Smart Collections** — Multi-rule catalog query engine supporting ratings, flags, color labels, keywords, camera models, dates, and edit state with built-in presets (ADR 0025).
- **Perceptual Duplicate Detection & Culling** — 64-bit dHash perceptual hashing with popcount Hamming distance clustering for duplicate and burst cleanup (ADR 0025).
- **Photo Quality Sharpness & Closed-Eye Culling** — Laplacian variance sharpness scoring and YuNet facial landmark eye openness confidence badges (ADR 0025).
- **Debounced Auto-Import Folder Watcher** — Continuous background directory watcher for tethering and desktop file ingestion with 500ms write debouncing (ADR 0025).
- **Print Studio & Contact Sheets** — Pure-Dart vector PDF 1.4 generator with custom margins, paper sizes, contact sheet grids, and printer ICC simulation (ADR 0021).
- **Video Color Studio & Timeline** — Multi-clip sequencing, Razor split, transitions, audio gain/fade envelopes, and Hollywood 3D `.CUBE` LUT export (ADR 0022).
- **Studio Tethered Shooting** — USB/PTP live telemetry streaming, remote shutter release, and automatic recipe application (ADR 0023).
- **Internationalization (i18n)** — Full multi-lingual localization across 6 languages (English, Spanish, German, French, Japanese, Chinese) using `flutter_localizations` and `intl`.
- **HEIC / AVIF Import Pipeline** — ISO-BMFF spatial parsing (`ispe`) with embedded JPEG/EXIF thumbnail and preview extraction in `AxEngine.decodeHeicRgba()` and `FolderGallerySource`.
- **Background Export Worker** — Dedicated Isolate worker with wake-lock persistence, queueing, and notification progress for uninterrupted background exports.
- **Face Detection (YuNet AI)** — On-device face detection powering one-tap portrait masks and face-aware portrait auto-framing composition.
- **Draggable Split Curtain Compare** — Interactive Before/After wiper curtain with draggable vertical/horizontal divider.
- **Soft Proofing & Gamut Warnings** — Target color profile simulation (sRGB, Display P3, Adobe RGB, CMYK SWOP) with customizable out-of-gamut false color overlays.
- **Digital Asset Management (DAM)** — Keywords tagging and Lightroom-compatible color labels (Red, Yellow, Green, Blue, Purple) integrated into Drift database catalog.
- **Google Photos-Style Modern Gallery** — Streamlined responsive layout, album picker with text truncation/ellipses, and batch sync edits.
- **Desktop Menu Bar** — Native macOS, Linux, and Windows `PlatformMenuBar` supporting File, Edit, and View menus with standard keyboard shortcuts.
- **Accessibility (a11y) Polish** — Comprehensive Semantics labels and hints across Editor and Gallery, with WCAG 44×44dp minimum touch targets.

### Changed
- **Version bumped to 0.3.5 across pubspec.yaml, Cargo.toml, and documentation.**
- **Top bar ergonomics** — Enhanced Undo/Redo button semantics with long-press history inspection and active mode immersion.

## [0.2.5] - 2026-10-20

HDR multi-exposure merge and Ultra HDR export engine.

### Added
- **HDR multi-exposure merge (#20)** — Merge bracketed exposures into linear HDR radiance using exposure-weighted averaging. Recover highlight detail from underexposed frames and shadow detail from overexposed frames.
- **Ultra HDR export (#20)** — Encode merged HDR radiance as ISO 21496-1 compliant Ultra HDR JPEG with embedded gain map and C2PA-ready provenance. Banded export pipeline for 200 MP images.
- **TIFF 16-bit export (#79)** — Uncompressed 16-bit-per-channel TIFF with full edit bake-in.
- **Color-range masks** — HSV hue/saturation/luminance bands with softness falloff, composable through mask-group algebra.
- **Advanced color grading** — 3-way shadow/midtone/highlight color wheels with blending and balance controls.
- **Hero gallery→editor transition** — Shared element animation when opening a photo from the gallery.
- **Animated shell switcher** — Smooth fade/slide transition between Lightroom and Snapseed shells.
- **Crop grid feathering** — Rule-of-thirds grid fades in during drag, out on release.
- **Shell switch haptics** — Tactile confirmation when switching editing shells.
- **WindowSizeClass adaptive layout (#101)** — Shell derives layout from `MediaQuery.sizeOf()` instead of device checks; `WindowSizeClass` enum (compact/medium/expanded/large/extraLarge) with Material 3 breakpoints (600/840/1200/1600 dp).
- **M3 Motion tokens (#101)** — `AppMotion` class with `Durations`/`Easing` constants replacing hardcoded `Duration`/`Curves` across all animations, fades, and sheet transitions.

### Changed
- **Version bumped to 0.2.5 across all crates and packages.**
- **Adaptive shell navigation (#101)** — Navigation affordance chosen by width class: compact → bottom bar, medium/expanded → rail, large → drawer; no `Platform.is*` layout checks anywhere.
- **Animation consistency (#101)** — `Timer`-based fades replaced with `AnimatedOpacity` + `AppMotion` tokens; all hardcoded `Duration(milliseconds:)` / `Curves.*` replaced with M3 tokens (`short1`, `short2`, `short3`, `medium2`, `medium4`).
- **Desktop CI + Inno Setup installer (#101)** — `build-windows`, `build-linux`, `build-macos` jobs; `tool/build_installer.dart` generates `.iss` (fresh AppId GUID, `../LICENSE` pathing, `--dry-run` validation); release job conditionally downloads desktop artifacts.
- **Stylus ergonomics (#126)** — Radial menu exposes `Semantics` button role + label; jog-dial, tool-dock, and retouch-delete buttons meet 48×48dp touch target; EditHud caps visible badges at 4 with `+N more` overflow chip.

### Fixed
- **Small-screen overflow (#126)** — Fixed 5px `RenderFlex` overflow at 2× text scale; `_PanelHandle` and `_HistogramDrawer` use content-sized `Column`s instead of fixed `SizedBox(height: 30)`.
- **Stylus pressure + palm rejection (#126)** — `brushPressureProvider` + dynamic opacity preview chip in `BrushToolbar`; canvas `Listener` reports stylus pressure and ignores touch for brushes (palm rejection); `invertedStylus` engages eraser mode.
- **Mask haptics (#127)** — Invert button fires `selectionClick` on toggle; Duplicate button fires `lightImpact` on creation; Delete button fires `mediumImpact` on destructive action.

## [0.2.4] - 2026-10-20

AI subject detection, real embedded depth, 16-bit TIFF export, and an Android
16 native-crash fix.

### Added
- **YuNet face detection** — the MIT 2023mar model decodes all 12 heads with
  greedy NMS; auto-subject placement prefers the largest face, then falls back
  to saliency.
- **On-device AI runtime** — optional `ai` builds bundle Apache-2.0 U²-NetP
  with ONNX Runtime Mobile, NNAPI/CoreML provider hooks, and saliency
  fallbacks for subject masks and depth.
- **Color-range masks** — HSV hue/saturation/luminance bands with softness and
  an eyedropper, composable through mask-group algebra.
- **16-bit TIFF export** — uncompressed 16-bit-per-channel TIFF with the full
  edit baked in.
- **Embedded GDepth blur** — parses JPEG XMP GDepth `Format`/`Near`/`Far`,
  inverts `RangeLinear` maps, caches a preview depth map, and aligns it
  through flip/rotate/crop before lens blur.

### Fixed
- **Android 16 native crash** — ORT 1.22 SIGSEGV'd during U²-NetP inference on
  arm64; vendor ORT 1.24.3 and bump the `ort` API to 24.
- **Hard-crash observability** — `ApplicationExitInfo` reconstructs
  `crash_marker.json` after native `SIGSEGV`/`SIGABRT`/ANR deaths, so the next
  launch still offers the log page.
- **AI fallbacks are logged** — U²-NetP and depth-estimation failures now
  append to the Rust JSONL log instead of being silently swallowed.
- **Auto Tone** — now applies the computed temperature and tint alongside the
  tonal adjustments.
- **Lens blur depth** — uses the embedded GDepth map when present instead of a
  synthetic gradient, and labels the focus-plane chip honestly.
- **Subject mask** — face-first placement falls back to saliency when YuNet
  finds no face.

### Technical
- ORT 1.24.3 vendored for `arm64-v8a`, `armeabi-v7a`, and `x86_64` with a
  reproducible SHA-256 fetch script.
- All tests green: 1047 Dart + 353 Rust, `flutter analyze`/clippy/fmt clean.

## [0.2.3] - 2026-10-19

Pro-level polish release: film/slate UI refinements, bottom sheet redesign,
auto-tone, AI depth blur for subjects, and compare-view fixes.

### Added
- **Ruby Peeks toggle** (default OFF) in Effects & Detail tab — auto-peek on
  detail sliders only activates when enabled, so you see the normal image
  during scrub.
- **Auto-Tone button** in the Light & Color tab — analyzes JPEG histogram and
  applies balanced exposure/contrast/highlights/shadows/whites/blacks in one
  tap.
- **ML Background Blur** — subject stays sharp while background blurs (separate
  from the DSLR optical blur). Power curve for creamier DSLR bokeh at 100%
  (max radius 24→60).
- **Compare view fix** — the "before" side now samples the unedited source
  texture instead of the graded base image; Wiper curtain and blend compare
  both show the true original.
- **Film tab sliders now work** — halation, bloom, dust, and scratches are
  wired through `SpatialSpec` → `PreviewBaseSpec` → Rust engine (were
  hardcoded to neutral).
- **Image Information sheet fixed** — loads original EXIF-bearing JPEG bytes
  via `loadImage()` instead of preview bytes (which had EXIF stripped).

### Fixed
- **Compare view** — Wiper curtain and blend now show the unedited "before"
  side instead of the graded image on both sides.
- **Film tab sliders** — halation/bloom/dust/scratches had no effect on the
  preview; now wired end-to-end through the render pipeline.
- **Ruby Peeks** — default OFF; opt-in via toggle in Effects & Detail tab.
- **Image Information** — was showing stale/null/fake EXIF data; now reads
  original image bytes for real metadata.
- **100% lens blur** — now produces a creamy DSLR blur (power curve, max
  radius 24→60).
- **Auto-mix on open** — verified code path; HSL defaults are all zeros.
- **Bottom-heavy test flakiness** — `bottom_heavy_test.dart` now drives
  `compareHoldProvider` directly instead of relying on gesture timing.

### Changed
- **Bottom sheet layout** — accordion-style `ExpansionTile` groups for
  Light/Color/Effects/Detail panels, tight 12×2 px spacing, compact chips;
  prominent Auto Tone button in the Light & Color panel header.
- **Prominent model-selection UI** — Active Model per Task router in the
  Plugins tab so you can choose which model runs for each AI task when
  multiple are installed.

### Technical
- `flutter_rust_bridge_codegen regenerate` after adding `blurBackgroundBlur`
  to `PreviewBaseSpec`/`ExportSpec`.
- All tests green: 1045 Dart + 320 Rust, `flutter analyze`/clippy/fmt clean.

## [0.2.2] - 2026-10-18

Film simulation, lens corrections, depth-aware lens blur, retouch preview, and
SIMD color math.

### Added
- **Film emulation physics**: halation, bloom, dust flecks, and scratches baked
  into the CPU preview base (`filmHalation`, `filmBloom`, `filmDust`,
  `filmScratches`) with radius/threshold controls; neutral-at-zero defaults.
- **Shader Lab**: selectable film presets (`shaderLabPreset`) plus three
  freeform user parameters (`shaderParam1..3`) and optional custom GLSL code.
- **Lens profile corrections**: distortion and vignetting
  (`profileCorrections`, `profileDistortion`, `profileVignetting`) in preview
  base + export.
- **Depth-aware lens blur**: bokeh shape, focal plane/range, and specular
  highlight boost (`blurAmount`, `blurFocalPoint`, `blurFocalRange`,
  `blurBokehShape`, `blurBokehBoost`).
- **Retouch patches**: healing brush & clone stamp applied in the CPU preview
  base (`retouchPatches`).
- **zune-jpeg SIMD direct decode**: `preview_open_jpeg` decodes JPEG straight
  into the resident store, eliminating the GPU readback stall and FFI copy;
  `preview_get_source_rgba` retrieves the source buffer.
- **NEON color math**: aarch64 `f32x4` SIMD kernels for sRGB↔linear conversion
  on Android.

### Fixed
- Gallery: photos load immediately; album metadata deferred to background.
- Gallery grid/export layout and batch-export determinate progress.
- Rust `blur.rs` / `preview.rs` formatting (rustfmt).

## [0.2.0] - 2026-10-17

Major milestone release: Look QR Open Standard, Pat David film emulation core,
Community Preset Hub, C2PA Content Credentials provenance, interactive Wiper
split curtain compare, Git-style non-linear edit history branching, and Zen
pro controls.

### Added
- **Look QR Open Standard (`apx://look/v1`)**:
  - Open URI protocol with sparse Deflate compression and URL-safe Base64 encoding.
  - Pure-FOSS offline optical QR image decoder (`zxing2`), reading presets from
    screenshots and downloaded photos without camera permissions or Google blobs.
  - Creator Preset Card Generator (1:1 Square & 9:16 Story formats) with
    frosted glass branding, live photo preview, watermark, and QR badge.
  - Direct "Export as Preset Card (QR)" action in editor export options.
- **Pre-Installed Film Simulation Core**:
  - Curated Pat David analog film profiles adding only ~0.04 MB to base APK:
    Kodak Portra 160 & 400, Kodak Ektar 100, Fuji Pro 400H, Fuji Velvia 50,
    Agfa Vista 200, Kodachrome 64, Ilford HP5 Plus, CineStill 800T, and Tri-X 400.
- **Community Preset Hub ("Plugin Store")**:
  - Live storefront browsing open GitHub repository (`devparadise/aperturex-presets`).
  - Category filter chips (`Film`, `Portraits`, `Moody`, `Landscape`), search,
    one-tap apply, and local offline saving.
- **C2PA Content Credentials & Authenticity Provenance**:
  - Offline Ed25519 signing key generation and SHA-256 pixel/recipe hashing.
  - In-app authenticity verification inspector and museum frame watermark.
- **Interactive Wiper Split Curtain Compare (120 FPS)**:
  - Drag-anywhere before/after split line with haptic boundary snaps.
- **Git-Style Non-Linear Edit Branching**:
  - Visual HistoryTreeSheet with commit snapshots, branching, and diff previews.
- **Zen Chrome, Exposure Assist & Precision Jog Dial**:
  - Zebra overexposure clipping stripes, 6 Master Tabs, and 120 FPS haptic Rotary
    Jog Dial with fine vernier gear steps.

## [0.1.0] - 2026-10-16

First public pre-release: a dual-UI (Lightroom panels + Snapseed gestures),
non-destructive, fully offline photo editor.

### Added
- **Launcher icon**: a camera-aperture shutter mark on a dark field, generated
  from committed 1024×1024 masters (`app/icons/`) via `flutter_launcher_icons`
  for every Android density (incl. adaptive + Android 13+ themed monochrome
  layers) and the full iOS app-icon set.
- **Dual shells over one recipe**: Lightroom-style panels and a Snapseed-style
  gesture "Ghost UI"; switching shells never changes the image.
- **Rust engine** (via `flutter_rust_bridge`): color pipeline (exposure,
  contrast, highlights/shadows/whites/blacks, WB, vibrance, saturation,
  split-tone, HSL mixer, tone curves), geometry (rotate/flip/straighten/crop),
  spatial ops (clarity, texture, sharpen, denoise, dehaze, vignette, grain),
  local-adjustment masks, JPEG decode/export, EXIF carry-over, ICC/P3 handling.
- **60fps preview**: proxy-resolution decode, split base/grade bakes, a baked
  65³ LUT sampled by one fragment shader; export grades at full resolution.
- **Crop tool** with aspect presets and rotate/flip.
- **Gallery**: date-grouped (newest first), album switching, multi-select batch
  paste/export, "edited" badges.
- **Non-destructive per-photo recipes**, persisted settings (theme, shell,
  export quality/size), preset import (`.cube`, Lightroom `.xmp`), shareable
  JSON looks, sidecar open.
- **On-device offline activity log** with a first-run guide and export.
- **Permissions**: asks on launch, re-prompts, and falls back to settings.
- Material 3 theming with neutral surfaces and a dynamic accent.

### Notes
- Android-first. iOS builds are not produced by the maintainers (no Xcode in
  CI) but the project targets both.
- RAW, Ultra HDR, and on-device ML are tracked and not in this release.
