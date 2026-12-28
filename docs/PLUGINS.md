# ApertureX Neural Forge & Modular Plugin Guide

ApertureX features a **Bring-Your-Own-Math & Bring-Your-Own-Model (BYOM)** declarative plugin architecture. Anyone can add custom tone formulas, 1-tap automations, or full ONNX AI pipelines (including capabilities not built into the core app, such as AI Image Expansion) **without recompiling Rust or Flutter**.

---

## 1. Plugin Types (`PluginKind`)

| Kind | Model Required? | Execution | Best For |
| :--- | :--- | :--- | :--- |
| **`formula`** | **No** | Parallel Rust AST evaluator (`formula.rs`) in live preview & export | Custom contrast S-curves, Orton glow, radial vignette, filmic tone math |
| **`onnx`** | **Yes (`.onnx`)** | On-device ONNX Runtime (`ml.rs` / `plugin_pipeline.rs`) | Depth, segmentation, neural denoise, super-resolution, AI outpainting |
| **`automation`** | **No** | 1-tap preset/control dispatch | Quick workflow macros & parameter bundles |

---

## 2. Simple Mode: Custom Math Formula Plugins

Casual creators do **not** need to write JSON or configure tensor shapes. Open **Settings → Plugin & Control Studio** (`PluginBuilderScreen`) or **Editor → Plugins → Build Plugin** and fill in:
1. **Plugin Name** and **Target Editor Tab** (`light`, `color`, `effects`, `detail`, `retouch`, `optics`, `masking`).
2. **Math Expression** (optional if binding sliders directly to built-in `Parameter`s like `contrast`, `clarity`, or `vignette`).
3. **Bounded Sliders** (`label`, `min`, `max`, `defaultValue`, optional `targetParameter`).
4. **Hide Built-in Controls** (optional list of `Parameter` names to replace when your plugin is active).

### Supported Formula Variables & Functions
- **Pixel variables:** `r`, `g`, `b` (`0..1`), `luma` (Rec.709 luminance `0..1`), normalized coordinates `x`, `y` (`0..1`), plus any custom slider `id` defined in `controls`.
- **Operators:** `+`, `-`, `*`, `/`, `^`
- **Functions:** `pow(a, b)`, `sqrt(x)`, `abs(x)`, `min(a, b)`, `max(a, b)`, `clamp(x, lo, hi)`, `sin(x)`, `cos(x)`, `mix(a, b, t)`, `smoothstep(edge0, edge1, x)`

### Example: Orton Dreamy Glow JSON (`formula`)
```json
{
  "plugin_id": "community-orton-glow",
  "name": "Orton Dreamy Glow",
  "kind": "formula",
  "rustOutputType": "none",
  "formulaExpression": "clamp(mix(luma, pow(luma, 0.72), glow * 0.65), 0.0, 1.0)",
  "uiPlacement": {
    "lightroomSection": "effects",
    "actionLabel": "Apply Orton Glow"
  },
  "controls": [
    { "id": "glow", "label": "Dreamy Glow", "min": 0.0, "max": 1.0, "default": 0.45 }
  ]
}
```

---

## 3. Pro Mode: Declarative `RustPipelineSpec` (ONNX AI)

Enable **Pro Rust Pipeline Mode** in `PluginBuilderScreen` (or supply `rustPipeline` in JSON) to drive any ONNX model — even features the core app did not ship out of the box, such as **AI Image Expansion (Outpainting)**:

- **`preOp`**: `none`, `pad_canvas` (expands canvas by `padControlId` or `padPx` and synthesizes an `outpaint_mask`), `resize`, or `tile`.
- **`inputs`**: Array of tensor bindings:
  - `source`: `image_rgb`, `image_rgba`, `outpaint_mask`, or `control_scalar`
  - `layout`: `nchw` or `nhwc`
  - `norm`: `zero_one` (`0..1`), `minus_one_one` (`-1..1`), or `imagenet`
- **`outputKind`**: `rgba_image`, `alpha_mask`, `depth_plane`, or `delta_rgb`
- **`composite`**: `replace`, `blend` (using `blendControlId`), or `expand_canvas`

### Example: AI Image Expansion JSON (`onnx` + `RustPipelineSpec`)
```json
{
  "plugin_id": "ai-canvas-expand",
  "name": "AI Image Expansion (Outpaint)",
  "task": "inpainting",
  "kind": "onnx",
  "rustOutputType": "inpaintedRgba",
  "download_url": "https://example.com/outpaint-512.onnx",
  "uiPlacement": {
    "lightroomSection": "effects",
    "actionLabel": "Expand Canvas"
  },
  "rustPipeline": {
    "preOp": "pad_canvas",
    "padControlId": "expand_px",
    "inputs": [
      { "source": "image_rgb", "layout": "nchw", "norm": "minus_one_one" },
      { "source": "outpaint_mask", "layout": "nchw", "norm": "zero_one" }
    ],
    "outputKind": "rgba_image",
    "composite": "expand_canvas"
  },
  "controls": [
    { "id": "expand_px", "label": "Expand Border (px)", "min": 16, "max": 256, "default": 64 }
  ]
}
```

---

## 4. Strict Validation ("No Dirty Plugins") & UI Isolation

Every manifest passes `validatePluginManifest` before installation:
- Every controller must have a unique `id`, finite `min < max`, and `default` inside `[min, max]`.
- `formula` plugins require balanced parentheses or a `targetParameter` binding.
- `onnx` plugins require a `.onnx` path/URL, a valid `rustOutputType`, valid `uiPlacement`, and at least one controller.
- Installed plugins render inside **scoped per-plugin cards** (`MATH` / `AI` / `MACRO` badge, per-plugin Reset, Collapse, and 1-tap Action) in both **Lightroom** (`ParameterPanel`, `PluginsPanelView`) and **Snapseed** (`SnapseedToolsSheet`), so identical slider names never clash.
- Users can toggle/pin any built-in or plugin slider in **Settings → Workspace & Controls** (`WorkspaceCustomizerScreen`).

---

## 5. App Store & F-Droid Compliance

- `.onnx` weights are static floating-point tensor graphs, **not executable machine code** (`.so`/`.dll`/bytecode).
- Inference runs 100% offline inside the pre-compiled Rust engine with SHA-256 verification and zero telemetry.
- Curated FOSS models include **IS-Net General Matting** (Apache-2.0), **MobileSAM** (Apache-2.0), **Depth Anything V2 Base** (Apache-2.0), **NAFNet** (MIT), and **SCUNet** (MIT).
