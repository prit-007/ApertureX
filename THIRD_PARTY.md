# Third-Party Components

ApertureX is licensed **GPL-3.0-or-later**. This file records the third-party
components we adopt or fork, their licenses, and the compatibility reasoning.
It is the human-readable companion to the machine license bundle that will ship
in the app (`flutter_licenses` / `LicenseRegistry`) once code exists.

> License-compatibility rule of thumb: permissive licenses (MIT, BSD, Apache-2.0)
> are **inbound-compatible** with a GPL-3 outbound project. The combined work is
> distributed under GPL-3; the original notices must be preserved.

---

## Adopted dependencies

| Component | Version | License | Use | Compatible |
|-----------|---------|---------|-----|------------|
| [`dynamic_color`](https://pub.dev/packages/dynamic_color) | ^2.1.0 | Apache-2.0 | Material You wallpaper theming (Android S+; seed fallback elsewhere) | ✅ |
| [`drift`](https://pub.dev/packages/drift) | ^2.35.2 | MIT | Local SQLite database abstraction & reactive query layer for catalog and edits gallery | ✅ |
| [`extended_image`](https://pub.dev/packages/extended_image) | ^10.1.0 | MIT | Gallery grid, pinch/pan gesture layer, `ExtendedRawImage.sourceRect` tile blits | ✅ |
| [`file_picker`](https://pub.dev/packages/file_picker) | ^13.1.0 | MIT | Native SAF file picker for importing HALD CLUT PNGs (federated: `android_file_picker` etc.; no Android permissions required — SAF user grant) | ✅ |
| [`flutter_riverpod`](https://pub.dev/packages/flutter_riverpod) | ^3.4.3 | MIT | Flutter-side Riverpod bindings (`ProviderScope`, widget consumers) for app-wide state: recipe controller, gallery, node editor | ✅ |
| [`riverpod`](https://pub.dev/packages/riverpod) | ^3.4.3 | MIT | Riverpod core; explicit version pin alongside `flutter_riverpod` (no direct imports yet) | ✅ |
| [`flutter_rust_bridge`](https://pub.dev/packages/flutter_rust_bridge) | v2.x | MIT / Apache-2.0 | Dart ↔ Rust FFI codegen | ✅ |
| [`freezed_annotation`](https://pub.dev/packages/freezed_annotation) | ^3.1.0 | MIT | Annotations for FRB-generated sealed union types (`EngineError`) | ✅ |
| [`image`](https://pub.dev/packages/image) | ^4.12.0 | MIT | Pure-Dart PNG decode for HALD CLUT LUT import (ADR 0009) | ✅ |
| [`intl`](https://pub.dev/packages/intl) | ^0.20.2 | BSD-3-Clause | Internationalization, pluralization, and localized date/number formatting | ✅ |
| [`flutter_localizations`](https://api.flutter.dev/flutter/flutter_localizations/flutter_localizations-library.html) | Flutter SDK | BSD-3-Clause | Multi-language localization delegates and material/cupertino text directions | ✅ |
| [`jpeg-encoder`](https://crates.io/crates/jpeg-encoder) | ^0.7.1 | (MIT OR Apache-2.0) AND IJG | Rust JPEG encode for full-res export | ✅ |
| [`rawler`](https://crates.io/crates/rawler) | ^0.8.0 | LGPL-2.1 | Pure-Rust RAW/DNG decode (ADR 0005, `rawler`-first) | ✅ |
| [`serde`](https://crates.io/crates/serde) | ^1.0.229 | MIT OR Apache-2.0 | Serialization/deserialization for engine command JSON and export options | ✅ |
| [`serde_json`](https://crates.io/crates/serde_json) | ^1.0.154 | MIT OR Apache-2.0 | JSON parsing and formatting for engine command dispatch | ✅ |
| [`thiserror`](https://crates.io/crates/thiserror) | ^2.0.21 | MIT OR Apache-2.0 | Ergonomic error enum derivation for `EngineError` | ✅ |
| [`share_plus`](https://pub.dev/packages/share_plus) | ^13.3.1 | BSD-3-Clause | System share sheet for exported JPEGs and activity logs | ✅ |
| [`sqlite3`](https://pub.dev/packages/sqlite3) | ^3.5.2 | BSD-3-Clause | Dart FFI bindings to SQLite for drift; since 3.5.2 its native-assets build hook bundles `libsqlite3` on every platform, replacing `sqlite3_flutter_libs` (#104; pinned via `dependency_overrides`, F-Droid vendoring tracked in #69) | ✅ |
| [`qr_flutter`](https://pub.dev/packages/qr_flutter) | ^4.1.0 | BSD-3-Clause | QR code generation and rendering for Look/QR open standard sharing | ✅ |
| [`zxing2`](https://pub.dev/packages/zxing2) | ^0.2.4 | Apache-2.0 | Pure-Dart port of ZXing for offline QR code detection and decoding from image buffers | ✅ |
| [`universal_io`](https://pub.dev/packages/universal_io) | ^2.2.2 | Apache-2.0 | Cross-platform drop-in abstraction for dart:io, enabling clean web compilation | ✅ |
| [`miniz_oxide`](https://crates.io/crates/miniz_oxide) | ^0.8.9 | MIT OR Zlib OR Apache-2.0 | Pure-Rust DEFLATE decompression for watermark PNG decoding & C2PA payload decompression | ✅ |
| [`ort`](https://crates.io/crates/ort) | =2.0.0-rc.15 | MIT OR Apache-2.0 | Safe Rust bindings for ONNX Runtime Mobile (`ai` feature; not in the default build) | ✅ |
| [`ort-sys`](https://crates.io/crates/ort-sys) | =2.0.0-rc.15 | MIT OR Apache-2.0 | Low-level ONNX Runtime bindings and native runtime (`ai` feature; not in the default build) | ✅ |
| [`zune-jpeg`](https://crates.io/crates/zune-jpeg) | ^0.5.15 | MIT OR Apache-2.0 OR Zlib | Rust JPEG decode for the ROI/proxy path | ✅ |
| [`image-webp`](https://crates.io/crates/image-webp) | ^0.2.5 | MIT OR Apache-2.0 | Pure-Rust WebP encode (VP8L lossless / VP8 lossy) for the WebP export path | ✅ |
| [`quick-xml`](https://crates.io/crates/quick-xml) | ^0.30 | MIT | Bounded XML parser for lensfun camera/lens profile databases | ✅ |
| [`zune-jpegxl`](https://crates.io/crates/zune-jpegxl) | ^0.5.3 | MIT OR Apache-2.0 OR Zlib | Pure-Rust modular JPEG XL encode for the JXL export path | ✅ |
| [`zune-core`](https://crates.io/crates/zune-core) | ^0.5.4 | MIT OR Apache-2.0 OR Zlib | Shared color/options types for the `zune-jpeg` and `zune-jpegxl` codecs | ✅ |
| [`Pat David Film Curves`](https://pixls.us) | PIXLS.US / G'MIC | CC-BY-SA-4.0 | Analog film curve reference models and color transfer profiles | ✅ |

Apache-2.0 and GPL-3.0 are mutually compatible (both are modern, patent-granting
licenses); the Apache NOTICE must be carried through, which we do here.

`rawler` is **LGPL-2.1**. LGPL-2.1 §3 permits converting the covered code to
GPL-2.0-or-later, which is compatible with this project's GPL-3.0-or-later
outbound license, so the combined work may be distributed under GPL-3 while
preserving rawler's notice.

`image-webp`, `zune-jpegxl` and `zune-core` are pure-Rust codecs under
MIT/Apache-2.0/Zlib, so they cross-compile unchanged for Android and iOS
without a native toolchain, and their permissive terms are compatible with
this project's GPL-3.0-or-later outbound license.

`jpeg-encoder` is `(MIT OR Apache-2.0) AND IJG`: it embeds the IJG
(Independent JPEG Group) JPEG reference implementation, whose permissive license
permits use in free and proprietary software provided the IJG notice is carried.
The IJG notice must be included in the app's license bundle.

`Pat David Film Curves` are mathematical spline control points and color response
datasets derived from analog film response curves published on PIXLS.US (licensed
under CC-BY-SA-4.0 / CC0 public domain derivations). Creative Commons officially
designates GPL-3.0 as a BY-SA-4.0 Compatible License for adapted material, so
distributing these curves within ApertureX under **GPL-3.0-or-later** is
license-compatible for F-Droid. These curves are embedded as
numerical LUT / parameter data in presets; appropriate attribution notices and look
origins are carried in `about_screen.dart` and `preset_catalog.dart` without asserting
false universal inbound GPL copyleft compatibility.

### Optional ONNX Runtime Mobile — release builds

The `ai` cargo feature links [`ort`](https://crates.io/crates/ort) against
ONNX Runtime (MIT). Plain `cargo` builds leave it off; Flutter builds enable it
through `app/rust/cargokit.yaml`. Android release APKs load a vendored
`libonnxruntime.so` 1.24.3 at runtime (`ort/load-dynamic`) and contain the
model weights below, so the build needs no network. Host tests use the
`download-binaries` convenience because there is no Android/iOS library to
load.

### Optional native fallback (LibRaw / lensfun) — not in the default build

`raw-libraw` (feature) links the Rust `libraw` crate (MIT) against the underlying
C++ **LibRaw** library (**LGPL-2.1/CDDL**). LibRaw is **not** part of the default
build (the default is pure-Rust `rawler`, see ADR 0005). If the optional feature
is ever shipped, LibRaw — and any lensfun-class profile library (**LGPL**) —
**must be dynamically linked** (`.so`/`.dylib`) so the GPL-3 app can link it
compatibly, with notices carried through. This packaging work is tracked in issue
#67; the `THIRD_PARTY.md` rows for those native libs are added only when the
feature is enabled.

## Forked component

| Component | Upstream | Version pinned | License | Role |
|-----------|----------|----------------|---------|------|
| `pro_image_editor` (fork) | [`hm21/pro_image_editor`](https://github.com/hm21/pro_image_editor) | 14.13.1 | BSD-3-Clause | Base for the Material 3 grading toolbar / slider / state scaffolding |

**BSD-3-Clause obligations we must honor in the fork and its binary distribution:**

1. Retain the upstream copyright notice, the list of conditions, and the
   disclaimer in source and documentation.
2. Do **not** use the upstream author's or contributors' names to endorse or
   promote our fork without permission.
3. Reproduce the notice in the app's license screen / NOTICE bundle.

The fork's provenance, strip-list, and update cadence are specified in
[`docs/FORK-STRATEGY.md`](docs/FORK-STRATEGY.md).

> The upstream README and package metadata advertise sponsor links. These are
> upstream references retained for attribution; they are not endorsements of
> ApertureX.

---

## Reference-only (not linked, not copied)

The following are studied for ideas only. No code is copied, so no license
obligation attaches. If that ever changes, they move to the fork/adopt tables
above with their notices.

| Project | License | What we study |
|---------|---------|---------------|
| Image Toolbox | Apache-2.0 | Material 3 visual language / layout density (Kotlin + Compose) |
| Snapseed (proprietary) | — | The invisible gesture interaction model (behavioral reference only) |
| darktable | GPL-3.0 | Color-op ordering and non-destructive pipeline design |

---

## Machine-learning models (optional AI module — ADR 0010)

Every model added to the optional AI module **must** get a row here — with its
**weights** license verified (not just the code) — before it is adopted. This is
a hard gate (ADR 0010). Bundled weights compile only with `--features ai`;
plain Cargo builds ship none, while Flutter release builds enable `ai`.

| Model | Purpose | Runtime | Code license | Weights license | Source | Status |
|---|---|---|---|---|---|---|
| U²-NetP | Salient object / subject mask | ONNX RT / in-tree | Apache-2.0 | Apache-2.0 | [xuebinqin/U-2-Net](https://github.com/xuebinqin/U-2-Net) | Bundled in `ai` builds (#87) |
| YuNet (2023mar) | Face detection for subject placement | ONNX RT / in-tree | MIT | MIT | [opencv/opencv_zoo](https://github.com/opencv/opencv_zoo/tree/main/models/face_detection_yunet) | Bundled in `ai` builds (#87) |
| Depth Anything V2 (ViT-S INT8) | Monocular depth estimation for lens blur | ONNX RT / in-tree | Apache-2.0 | Apache-2.0 | [Depth-Anything/Depth-Anything-V2](https://github.com/Depth-Anything/Depth-Anything-V2) | Bundled in `ai` builds / plugin downloadable |

Bundled file: `app/rust/assets/models/depth_anything_v2_vits.onnx` (27,258,801 bytes,
SHA-256 `fcf51f1b230362b28690bb9d1809bf0431f29cad20534e3f589bd7285547f20d`, Apache-2.0).
Input is RGB `[1,3,518,518]` with ImageNet normalization; output is single relative depth plane `[1,1,518,518]`.
Additional models can be downloaded via the in-app AI Plugin Store.

Bundled file: `app/rust/assets/models/u2netp.onnx` (4,574,861 bytes,
SHA-256 `309c8469258dda742793dce0ebea8e6dd393174f89934733ecc8b14c76f4ddd8`).
The ONNX export is the original U²-NetP weights republished in the
[`danielgatis/rembg` v0.0.0 release](https://github.com/danielgatis/rembg/releases/tag/v0.0.0)
(MIT build tooling; weights remain Apache-2.0). Input is RGB
`[1,3,320,320]` with ImageNet normalization; the first of the seven outputs is
the fused saliency map.

Bundled file: `app/rust/assets/models/face_detection_yunet_2023mar.onnx`
(232,589 bytes, SHA-256
`8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4`). The
[`opencv_zoo` YuNet directory](https://github.com/opencv/opencv_zoo/tree/main/models/face_detection_yunet)
is MIT-licensed, including the 2023mar ONNX weights. Input is BGR
`[1,3,640,640]` in `0..255`; the 12 `cls`/`obj`/`bbox`/`kps` heads are decoded
with the upstream grid formula and greedy NMS.

Candidate models (verify each model's weights license before adoption):
MobileSAM / SAM 2 small (tap-select), U²-Net-style salient (auto subject), sky
segmentation, MODNet-class matting, Depth Anything V2 small (depth). Explicitly
avoided: RMBG (non-commercial).

---

## License text availability

- Apache-2.0: https://www.apache.org/licenses/LICENSE-2.0
- MIT: https://opensource.org/license/mit
- BSD-3-Clause: https://opensource.org/license/bsd-3-clause
- Zlib: https://opensource.org/license/zlib
- IJG (libjpeg): https://www.ijg.org/files/README (IJG license)
- LGPL-2.1: https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html
- GPL-3.0: see [`LICENSE`](LICENSE)
