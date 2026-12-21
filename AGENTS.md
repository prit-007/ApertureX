# ApertureX Agent Guide

## Project Overview
A mobile-native FOSS photo editor (Android + iOS) with Flutter UI + Rust engine via `flutter_rust_bridge`. Non-destructive editing with dual-UI shells (Lightroom-style precision panel + Snapseed-style gesture UI) over one shared recipe.

## Key Design Requirements
**Pro-level expectations from day one:**

### Responsive Layout (Cross-Device Native Feel)
- **Universal Coverage:** Compact phones to 14" Galaxy Tabs/iPad Pro
- **Portrait:** `ImageCanvas` top 75–80% (docked instrument tray in thumb reach zone, collapsible `_LightroomSheet` with `SafeArea(bottom: true)`)
- **Landscape/Tablet:** Split layout (image 70% left, controls 30% right sidebar with `SafeArea(right: true)`)
- **No hardcoded heights** - use `LayoutBuilder` + `WindowSizeClass` (Material 3 breakpoints: `compact <600`, `medium 600–840`, `expanded 840–1200`, `large 1200–1600`, `extraLarge >1600`)

### Advanced Stylus Input & Palm Rejection
- **Pressure Sensitivity:** `event.pressure` (0.0-1.0) for dynamic brush opacity/flow
- **Device Filtering:** `PointerDeviceKind` validation (accept only `stylus`, reject `touch` for brush tools)
- **Pro Pen Precision:** Support `invertedStylus` for eraser mode, pressure-graded masking

### Real-Time Geometry without Lag
- **GPU Offload:** Use Flutter `Matrix4` transforms for live crop/skew/perspective
- **Instant UI:** GPU warps rendered plane at 120FPS
- **Export Path:** Final `Matrix4` passed to Rust for CPU-intensive resampling

### Zero-Copy 60FPS Pipeline
- **Rust Holds:** Decoded image memory resident in Rust
- **Flutter Textures:** Zero-copy texture rendering for instant updates
- **3D LUT Magic:** Slider changes generate 65x65x65 LUTs (<1ms) rendered via Impeller shader
- **No Dart-Rust roundtrips** for edit previews

## Quick Start

### Environment Setup
- Flutter 3.44.x + Dart 3.12.x
- Rust 1.99.x (`. "$HOME/.cargo/env"`)
- Android SDK/NDK (for Android); Xcode only for iOS changes

### Core Commands
```sh
# Fresh clone setup
cd app
flutter pub get
flutter analyze

# Dart tests (unit tests)
flutter test

# Rust tests (engine tests)
cd rust
cargo test
cargo fmt --check
cargo clippy --all-targets -- -D warnings

# Android APK build
flutter build apk --debug

# On-device perf harness (issue #17) — manual run on a connected device
flutter test integration_test/perf_harness_test.dart -d <device-id>
#   PERF_STRICT=0   report-only (default: enforce the 60 fps frame gate)
#   PERF_IMAGE_MP   open size in megapixels (default 3)
#   PERF_SCRUB_STEPS scrub iterations (default 120)
# The Dart-only scrub budget also runs in plain `flutter test` (test/perf/).

# Bridge regeneration (after changing rust/src/api/*)
flutter_rust_bridge_codegen generate
```

## Testing Strategy
**TDD is the house standard.** Write a failing test first.

### Test Organization
- **Dart tests**: `app/test/` (Flutter unit tests)
  - `app/test/edit/` – recipe/engine core logic
  - `app/test/ui/` – UI/shell behavior
  - `app/test/viewport/` – tile compositing, zoom/pan
  - Integration tests in `app/integration_test/`
- **Rust tests**: `app/rust/src/` (engine logic)
- **Platform tests**: `app/android/` + `app/ios/` (native behavior)

### CI Workflow (from `.github/workflows/ci.yml`)
1. `flutter analyze` → type correctness
2. `flutter test` → Dart unit tests
3. `cargo fmt --check` → Rust formatting
4. `cargo clippy --all-targets -- -D warnings` → Rust linting
5. `cargo test` → Rust unit tests
6. `flutter build apk --debug` → build verification

## Architecture Highlights

### Layer Model
```
UI (Flutter + Material 3)
├── Lightroom panel shell (default)
└── Snapseed gesture shell
    
Viewport (Flutter/Impeller)
├── Tile compositor
├── Zoom/pan transforms
└── Fragment-shader chain (lut.frag 3D LUT preview)
    
Edit Core (Pure Dart)
├── EditRecipe (Lightroom-aligned schema)
├── RecipeController (single source of truth)
└── Non-destructive operations

Engine (Rust via flutter_rust_bridge)
├── JPEG/HEIC decode
├── ROI tile decode
├── Color pipeline (demosaic, lens correction)
└── Full-res export (LUT + grading)
```

### Key Directories
- `app/lib/` – Flutter source (shaders in `app/shaders/`)
- `app/rust/src/` – Rust engine (API in `app/rust/src/api/`)
- `app/rust_builder/` – Flutter `rust_lib_aperturex` package (Cargokit wrapper)
- `app/android/` / `app/ios/` – platform-specific native code

### Bridge Architecture
- Dart ↔ Rust boundary defined in `rust/src/api/*`
- Bindings generated to `lib/src/rust/` (Flutter)
- Config in `app/flutter_rust_bridge.yaml`
- Regenerate with `flutter_rust_bridge_codegen generate`

## Project Conventions

### Code Generation
- Engine API changes require bridge regeneration
- After editing `rust/src/api/*`, run `flutter_rust_bridge_codegen generate`
- Launcher icons are generated from the 1024px masters in `app/icons/`; after
  editing a master, run `dart run flutter_launcher_icons` (from `app/`) and
  commit the regenerated Android/iOS resources

### Third-Party Management
- All external dependencies tracked in `THIRD_PARTY.md`
- New dependencies require THIRD_PARTY.md entry

### Preset & Color Grading Conventions
- Preset families are modularized under `app/lib/features/presets/`:
  - `movie_presets.dart` (Cinema & Anime reference looks)
  - `nature_presets.dart` (Scenario-tuned landscape, forest, portrait, outdoor looks)
  - `cultural_travel_presets.dart` (Indian wedding, festive, travel, and analog film looks)
  - `preset_catalog.dart` (Unified catalog, category taxonomy, search engine)
- Every preset must supply complete 3-way color grading wheels (`gradeShadow*`, `gradeMid*`, `gradeHighlight*`), 8-band HSL mixes, and Depth Anything V2 optical parameters (`blurFocalPoint`, `blurFocalRange`, `blurBokehShape`, `blurAmount`).
- `BokehShape` enum indices are strictly synchronized between Dart (`app/lib/color/blur_spec.dart`) and Rust (`app/rust/src/blur.rs`): 0: circle, 1: pentagon, 2: hexagon, 3: septagon, 4: catsEye, 5: soapBubble, 6: swirl.

### Platform, Security & Format Conventions
- **HEIC / AVIF Format Architecture:** The decode pipeline extracts embedded JPEG previews from ISO-BMFF containers with strict format validation; unsupported files without embedded previews or ispe geometry throw clear errors rather than returning blank/placeholder buffers. Export paths package conformant ISO-BMFF wrappers.
- **C2PA Key Security Boundary:** In-memory C2PA Ed25519 signing keys reside in app memory only during the export signing pass. Private keys are never persisted unencrypted or transmitted across external boundaries; memory buffers are scoped and dropped after signature generation.
- **Engine Scope & Demo APIs:** Demonstration functions in `engine.rs` exist exclusively for isolated harness testing, benchmark smoke passes, and test fixtures. Production editor pathways route strictly through `AxEngine` and the dedicated `preview`/`export` subsystems.

### Testing Gotchas
- **Memory budget**: Tile LRU respects ~512MB device limit
- **Performance**: The Cargo `dev` profile sets `opt-level = 3` (see `app/rust/Cargo.toml`), so debug/`flutter run` builds are usable; only a truly unoptimized profile shows the 10-50x color/spatial penalty.
- **Shader compilation**: `flutter build apk --debug` verifies shaders compile
- **Preview == Export**: Grading math lives once in Rust, shared by preview LUT and export path

### Pull Request & Branch Convention (REQUIRED)

**`main` is protected — no direct pushes.** Every change must go through a pull request.

1. **Create a feature branch** from `main`: `git checkout -b feat/<issue-number>-short-description` or `fix/<issue-number>-short-description`
2. **Make small, focused commits** referencing the issue number (`Closes #<issue>` or `Fixes #<issue>`)
3. **Run baseline checks locally** before opening the PR:
   - `flutter analyze`
   - `flutter test`
   - `cd rust && cargo test && cargo fmt --check && cargo clippy --all-targets -- -D warnings`
4. **Open a PR against `main`** — fill in the PR checklist completely
5. **CI must pass** on the PR before merging
6. **Maintainers review and merge** — the PR author does not self-merge unless they are a maintainer

### Release Process
- Trunk is `main`; feature branches: `feat/<issue>` or `fix/<issue>`
- Small, focused commits referencing issue numbers
- CI must pass before merging
- `flutter analyze`, `flutter test`, `cargo test/fmt/clippy` must all pass
- **Per-ABI `versionCode` (Flutter 3.50+):** `app/android/app/build.gradle.kts`
  must override split-ABI `versionCode` via `androidComponents.onVariants`
  registered *after* `plugins { id("dev.flutter.flutter-gradle-plugin") }`
  (not legacy `applicationVariants.configureEach`), so our `baseCode * 10 + {1,2,3}`
  runs after `FlutterPlugin.kt`'s own `onVariants` callback (`abi * 1000 + base`)
  and wins.

## Migration Notes
- Application renamed from `tessera` to `aperturex` across the board: Dart
  package, applicationId/bundle id (`com.devparadise.aperturex`), Rust crate
  (`rust_lib_aperturex`), engine class (`AxEngine`), docs and F-Droid metadata
  (#33). "tessera" survives only in git history and `docs/adr/*` (kept as
  point-in-time records).

## Documentation
- `docs/ARCHITECTURE.md` – Detailed layer model, data flow
- `docs/ROADMAP.md` – Phase priorities and exit criteria
- `docs/PARITY.md` – Feature parity against Snapseed/Lightroom
- `CONTRIBUTING.md` – TDD workflow and ground rules
- `THIRD_PARTY.md` – License compliance for all dependencies
