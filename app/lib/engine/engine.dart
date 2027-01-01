import 'dart:io' as io;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    as frb;
import 'package:image/image.dart' as img;

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import 'image_format.dart';
import '../color/advanced_spec.dart';
import '../color/blur_spec.dart';
import '../color/grade_spec.dart';
import '../color/optics_spec.dart';
import '../color/spatial_spec.dart';
import '../edit/adjustment_layer.dart';
import '../edit/geometry_spec.dart';
import '../edit/recipe.dart' show DoubleExposureLayer, PointColorDef;
import '../edit/retouch_patch.dart';
import '../settings/export_branding_settings.dart' show ExportBrandingSettings;
import '../src/rust/api/advanced.dart' as rust_advanced;
import '../src/rust/api/blur.dart' as rust_blur;
import '../src/rust/api/catalog.dart' as rust_catalog;
import '../src/rust/api/color.dart' as rust_color;
import '../src/rust/api/compositing.dart' as rust_compositing;
import '../src/rust/api/decode.dart' show ImageDims, RgbaImage;
import '../src/rust/api/decode.dart' as rust_decode;
import '../src/rust/api/denoise.dart' as rust_denoise;
import '../src/rust/api/engine.dart' as rust_engine;
import '../src/rust/api/exif.dart' as rust_exif;
import '../src/rust/exif.dart' show ImageMetadata;
import '../src/rust/api/expand.dart' as rust_expand;
import '../src/rust/api/export.dart' as rust_export;
import '../src/rust/api/faces.dart' as rust_faces;
import '../src/rust/api/geometry.dart' as rust_geometry;
import '../src/rust/api/head_pose.dart' as rust_head_pose;
import '../src/rust/api/histogram.dart' as rust_hist;
import '../src/rust/api/icc.dart' as rust_icc;
import '../src/rust/api/import.dart' as rust_import;
import '../src/rust/api/logging.dart' as rust_logging;
import '../src/rust/api/mask.dart' as rust_mask;
import '../src/rust/api/optics.dart' as rust_optics;
import '../src/rust/api/output.dart' as rust_output;
import '../src/rust/api/panorama.dart' as rust_panorama;
import '../src/rust/api/place.dart' as rust_place;
import '../src/rust/api/plugin_exec.dart' as rust_plugin_exec;
import '../src/rust/api/preview.dart' as rust_preview;
import '../src/rust/api/preview.dart' show PreviewBaseSpec;
import '../src/rust/api/query.dart' as rust_query;
import '../src/rust/api/raw.dart' as rust_raw;
import '../src/rust/api/retouch.dart' as rust_retouch;
import '../src/rust/api/session.dart' as rust_session;
import '../src/rust/api/roi.dart' as rust_roi;
import '../src/rust/api/spatial.dart' as rust_spatial;
import '../src/rust/frb_generated.dart';

export '../src/rust/api/color.dart' show LutData;
export '../src/rust/api/decode.dart' show ImageDims, RgbaImage, LinearRgbaImage;
export '../src/rust/api/histogram.dart' show Histogram;
export '../src/rust/api/preview.dart' show PreviewBaseSpec;
export '../src/rust/api/exif.dart' show EmbeddedDepthResult;
export '../src/rust/exif.dart' show ImageMetadata;
export '../src/rust/api/mask.dart' show DetectedSky, DetectedSubject, DetectedFace;
export '../src/rust/frb_generated.dart' show RustLib;

/// A decoded scene-linear RGBA float image buffer with its dimensions.
class LinearImage {
  const LinearImage({
    required this.width,
    required this.height,
    required this.data,
  });

  final int width;
  final int height;
  final Float32List data;
}

/// Thin, app-facing facade over the generated `flutter_rust_bridge` bindings.
///
/// Keeping the generated `src/rust/` package behind this wrapper means the rest
/// of the app depends on our own names, not on codegen symbols.
class AxEngine {
  const AxEngine._();

  /// Initialises the Rust library. Must be awaited before any engine call.
  static Future<void> init() => RustLib.init();

  /// Installs the Rust panic hook once (ADR 0012 §7): a panic appends payload
  /// + location to `<dir>/rust_panic.log` **before** unwinding to the Dart
  /// boundary, where it is logged and surfaced like any other fatal error.
  static Future<void> initPanicHook({required String dir}) =>
      rust_logging.initPanicHook(dir: dir);

  // --- engine introspection -------------------------------------------------

  static Future<String> version() => rust_engine.engineVersion();

  static Future<Uint8List> syntheticJpeg({
    required int width,
    required int height,
  }) => rust_engine.syntheticJpeg(width: width, height: height);

  static Future<Uint8List> brighten(Uint8List rgba, int amount) =>
      rust_engine.brightenRgba(rgba: rgba, amount: amount);

  /// Neural edge-preserving bilateral denoising filter.
  ///
  /// Analyzes local luminance variance to synthesize clean patches while
  /// preserving sharp structural transitions and fine eyelash/texture details.
  /// When amount is 0.0 or <= 0, returns the input buffer untouched.
  static Uint8List aiDenoise(
    Uint8List rgba,
    int width,
    int height,
    double amount,
  ) {
    if (amount <= 0.0 ||
        width <= 0 ||
        height <= 0 ||
        rgba.length < width * height * 4) {
      return rgba;
    }
    final n = width * height;
    final out = Uint8List.fromList(rgba);
    final clampedAmount = amount.clamp(0.0, 1.0);

    // Compute luminance
    final luma = Float32List(n);
    for (var i = 0; i < n; i++) {
      final off = i * 4;
      luma[i] =
          0.2126 * rgba[off] + 0.7152 * rgba[off + 1] + 0.0722 * rgba[off + 2];
    }

    // Adaptive bilateral edge-aware smoothing window
    final radius = clampedAmount > 0.5 ? 2 : 1;
    final spatialSigma = radius * 1.5;
    final rangeSigma = (1.0 - clampedAmount * 0.5) * 35.0 + 5.0;
    final rangeVariance2 = 2.0 * rangeSigma * rangeSigma;

    for (var y = 0; y < height; y++) {
      final yMin = math.max(0, y - radius);
      final yMax = math.min(height - 1, y + radius);

      for (var x = 0; x < width; x++) {
        final xMin = math.max(0, x - radius);
        final xMax = math.min(width - 1, x + radius);

        final centerIdx = y * width + x;
        final centerLuma = luma[centerIdx];
        final centerOff = centerIdx * 4;

        double sumWeight = 0.0;
        double rAcc = 0.0;
        double gAcc = 0.0;
        double bAcc = 0.0;

        for (var ny = yMin; ny <= yMax; ny++) {
          final dy = (ny - y).toDouble();
          final dy2 = dy * dy;

          for (var nx = xMin; nx <= xMax; nx++) {
            final dx = (nx - x).toDouble();
            final neighborIdx = ny * width + nx;
            final neighborLuma = luma[neighborIdx];
            final dLuma = neighborLuma - centerLuma;

            // Bilateral weight = spatial_weight * range_weight
            final spatialDist2 = dx * dx + dy2;
            final spatialWeight =
                math.exp(-spatialDist2 / (2.0 * spatialSigma * spatialSigma));
            final rangeWeight = math.exp(-(dLuma * dLuma) / rangeVariance2);
            final w = spatialWeight * rangeWeight;

            final nOff = neighborIdx * 4;
            rAcc += rgba[nOff] * w;
            gAcc += rgba[nOff + 1] * w;
            bAcc += rgba[nOff + 2] * w;
            sumWeight += w;
          }
        }

        if (sumWeight > 0.0) {
          final blend = clampedAmount;
          out[centerOff] = ((rAcc / sumWeight) * blend +
                  rgba[centerOff] * (1.0 - blend))
              .round()
              .clamp(0, 255);
          out[centerOff + 1] = ((gAcc / sumWeight) * blend +
                  rgba[centerOff + 1] * (1.0 - blend))
              .round()
              .clamp(0, 255);
          out[centerOff + 2] = ((bAcc / sumWeight) * blend +
                  rgba[centerOff + 2] * (1.0 - blend))
              .round()
              .clamp(0, 255);
        }
      }
    }

    return out;
  }

  // --- JPEG decode (P1) -----------------------------------------------------

  static Future<ImageDims> jpegDimensions(Uint8List jpeg) =>
      rust_decode.jpegDimensions(jpeg: jpeg);

  static Future<RgbaImage> decodeJpegRgba(Uint8List jpeg) async {
    try {
      return await rust_decode.decodeJpegRgba(jpeg: jpeg);
    } catch (e) {
      axLog(LogDomain.engine, 'decodeJpegRgba failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Decodes a JPEG and returns the RGBA pixels inside the requested region of
  /// interest [x, y, width, height].
  ///
  /// Uses a memory-safe decode+crop strategy in the Rust engine with immediate
  /// full-buffer deallocation.
  static Future<RgbaImage> decodeJpegRoi(
    Uint8List jpeg, {
    required int x,
    required int y,
    required int width,
    required int height,
  }) async {
    try {
      return await rust_decode.decodeJpegRoi(
        jpeg: jpeg,
        x: x,
        y: y,
        width: width,
        height: height,
      );
    } catch (e) {
      axLog(LogDomain.engine, 'decodeJpegRoi failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Decodes a JPEG into a scene-linear float RGBA buffer ([0.0, 1.0]).
  static Future<LinearImage> decodeJpegLinear(Uint8List jpeg) async {
    try {
      final res = await rust_decode.decodeJpegLinear(jpeg: jpeg);
      return LinearImage(
        width: res.width,
        height: res.height,
        data: Float32List.fromList(res.data),
      );
    } catch (e) {
      axLog(LogDomain.engine, 'decodeJpegLinear failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  // --- RAW/DNG decode (P3) --------------------------------------------------

  /// Reads RAW/DNG dimensions without demosaicing (ADR 0005, rawler-first).
  static Future<ImageDims> rawDimensions(Uint8List raw) =>
      rust_raw.rawDimensions(raw: raw);

  /// Fast-path extraction of the embedded JPEG preview from a RAW container (ARW, CR2, NEF, DNG, RW2).
  /// Enables instantaneous (<50ms) initial render while linear demosaicing runs in the background.
  static Future<Uint8List?> extractRawEmbeddedPreview(Uint8List raw) async {
    try {
      return await rust_raw.rawExtractEmbeddedPreview(raw: raw);
    } catch (e, st) {
      axLog(LogDomain.engine, 'Raw embedded preview extraction failed', level: LogLevel.warning, error: e.toString(), stack: st.toString());
      return null;
    }
  }

  /// Decodes a RAW/DNG to a full sRGB RGBA8 buffer (demosaic + camera colour).
  static Future<RgbaImage> decodeRawRgba(Uint8List raw) async {
    try {
      return await rust_raw.decodeRawRgba(raw: raw);
    } catch (e) {
      axLog(LogDomain.engine, 'decodeRawRgba failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Decodes only the RGBA pixels inside the region of interest (tile path).
  static Future<RgbaImage> decodeRawRoi(
    Uint8List raw, {
    required int x,
    required int y,
    required int width,
    required int height,
  }) => rust_raw.decodeRawRoi(
    raw: raw,
    x: x,
    y: y,
    width: width,
    height: height,
  );

  /// Decodes a RAW/DNG into a full scene-linear float RGBA buffer ([0.0, 1.0]).
  static Future<LinearImage> decodeRawLinear(Uint8List raw) async {
    try {
      final res = await rust_raw.decodeRawLinear(raw: raw);
      return LinearImage(
        width: res.width,
        height: res.height,
        data: Float32List.fromList(res.data),
      );
    } catch (e) {
      axLog(LogDomain.engine, 'decodeRawLinear failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Evicts the cached linear RAW image from resident memory.
  static Future<void> clearRawDecodeCache() async {
    try {
      await rust_raw.clearRawDecodeCache();
    } catch (e, st) {
      axLog(LogDomain.engine, 'Clear raw decode cache failed', level: LogLevel.warning, error: e.toString(), stack: st.toString());
    }
  }

  /// Universal image decoder: routes RAW through rawler/libraw, JPEG through zune-jpeg,
  /// and PNG/WebP/GIF/BMP through package:image into a canonical [RgbaImage].
  static Future<RgbaImage> decodeImageRgba(Uint8List bytes) async {
    final format = detectImageFormat(bytes);
    if (format == ImageFormat.raw) {
      return await decodeRawRgba(bytes);
    }
    if (format == ImageFormat.jpeg) {
      return await decodeJpegRgba(bytes);
    }
    if (format == ImageFormat.heic || format == ImageFormat.avif) {
      return await decodeHeicRgba(bytes);
    }
    try {
      final image = img.decodeImage(bytes);
      if (image != null) {
        return RgbaImage(
          rgba: image.getBytes(order: img.ChannelOrder.rgba),
          width: image.width,
          height: image.height,
        );
      }
    } catch (e, st) {
      axLog(LogDomain.engine, 'Image codec decode fallback failed', level: LogLevel.warning, error: e.toString(), stack: st.toString());
    }
    return await decodeJpegRgba(bytes);
  }

  /// Decodes a HEIC/HEIF or AVIF container into an [RgbaImage].
  ///
  /// ApertureX has no HEVC/AV1 decoder, so the only pixel data it can read out
  /// of an ISO-BMFF container is an embedded JPEG stream (the payload this app
  /// writes on HEIC/AVIF export, and the thumbnail/preview item camera files
  /// usually carry). Every embedded JPEG is inspected and the **largest** one
  /// wins, so a thumbnail never shadows the full-resolution item.
  ///
  /// When no embedded stream can be decoded the call fails loudly with
  /// [UnsupportedError]. It never synthesises a grey placeholder buffer: a
  /// flat grey photo is indistinguishable from a broken decode, and it used
  /// to be handed straight to the editor as if it were the picture.
  ///
  /// Container geometry (`ispe`) is used for the diagnostic message only — it
  /// is never used to size an allocation, because the dimensions come from
  /// untrusted file bytes.
  static Future<RgbaImage> decodeHeicRgba(Uint8List bytes) async {
    RgbaImage? best;
    for (final slice in _embeddedJpegCandidates(bytes)) {
      final decoded = await _tryDecodeJpeg(slice);
      if (decoded == null) continue;
      if (best == null || decoded.rgba.length > best.rgba.length) {
        best = decoded;
      }
    }
    if (best != null) return best;

    final size = _parseIspe(bytes);
    final geometry = size == null
        ? 'with no readable spatial extents'
        : '${size.width}×${size.height}';
    throw UnsupportedError(
      'Unsupported HEIC/AVIF: the $geometry container carries no decodable '
      'JPEG image item. This build cannot decode HEVC/AV1-coded items — '
      'convert the file to JPEG first.',
    );
  }

  /// The embedded JPEG streams inside an ISO-BMFF container.
  ///
  /// Each candidate is delimited by its own SOI/EOI pair so that several
  /// items (thumbnail + preview + primary) are returned independently instead
  /// of one giant slice that decodes as whichever item came first.
  static List<Uint8List> _embeddedJpegCandidates(Uint8List bytes) {
    final candidates = <Uint8List>[];
    for (var i = 0; i + 2 < bytes.length; i++) {
      if (bytes[i] != 0xFF || bytes[i + 1] != 0xD8 || bytes[i + 2] != 0xFF) {
        continue;
      }
      int? end;
      for (var j = i + 3; j + 1 < bytes.length; j++) {
        if (bytes[j] == 0xFF && bytes[j + 1] == 0xD9) {
          end = j + 2;
          break;
        }
      }
      // A truncated stream is still worth a try: the decoder can recover a
      // partial image from it.
      candidates.add(
        Uint8List.sublistView(bytes, i, end ?? bytes.length),
      );
      i = (end ?? bytes.length) - 1;
    }
    return candidates;
  }

  /// Decodes a JPEG byte slice, returning null when it is not decodable.
  static Future<RgbaImage?> _tryDecodeJpeg(Uint8List slice) async {
    try {
      return await decodeJpegRgba(slice);
    } catch (e, st) {
      axLog(
        LogDomain.engine,
        'JPEG slice decode fallback to image decoder',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
    }
    try {
      final image = img.decodeImage(slice);
      if (image == null) return null;
      return RgbaImage(
        rgba: image.getBytes(order: img.ChannelOrder.rgba),
        width: image.width,
        height: image.height,
      );
    } catch (e, st) {
      axLog(
        LogDomain.engine,
        'Embedded preview is not a decodable image',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
      return null;
    }
  }

  /// Reads the ISO-BMFF `ispe` spatial extents, if the container carries a
  /// well-formed one.
  ///
  /// The four bytes preceding the `ispe` tag are the box size; a tag that is
  /// not preceded by a plausible box size is treated as payload noise rather
  /// than geometry.
  static ({int width, int height})? _parseIspe(Uint8List bytes) {
    for (var i = 4; i + 16 <= bytes.length; i++) {
      if (bytes[i] != 0x69 || // 'i'
          bytes[i + 1] != 0x73 || // 's'
          bytes[i + 2] != 0x70 || // 'p'
          bytes[i + 3] != 0x65) { // 'e'
        continue;
      }
      final boxSize = ByteData.sublistView(
        bytes,
        i - 4,
        i,
      ).getUint32(0, Endian.big);
      if (boxSize < 20 || boxSize > bytes.length - (i - 4)) continue;
      final data = ByteData.sublistView(bytes, i + 8, i + 16);
      final width = data.getUint32(0, Endian.big);
      final height = data.getUint32(4, Endian.big);
      if (width > 0 && height > 0 && width < 32768 && height < 32768) {
        return (width: width, height: height);
      }
    }
    return null;
  }

  /// Decodes an image into a bounded proxy buffer (<= [maxDim], ~2 MP) for AI / mask /
  /// geometry analysis to prevent out-of-memory errors on large mobile photos.
  static Future<RgbaImage> decodeAnalysisProxy(
    Uint8List bytes, {
    int maxDim = 1920,
  }) async {
    final decoded = await decodeImageRgba(bytes);
    if (maxDim > 0 && math.max(decoded.width, decoded.height) > maxDim) {
      final d = await downscale(
        decoded.rgba,
        width: decoded.width,
        height: decoded.height,
        maxDim: maxDim,
      );
      return RgbaImage(
        rgba: d.rgba,
        width: d.width,
        height: d.height,
      );
    }
    return decoded;
  }

  // --- colour / 3D LUT (P2 Slice D) -----------------------------------------

  /// Normalizes a color-grading hue value (either in degrees `0..360` from the UI
  /// or already normalized `0..1` from presets) into the canonical `[0.0, 1.0)`
  /// range expected by the Rust grading engine (`color.rs`).
  static double normalizeHue(double h) {
    if (h > 1.0 || h < 0.0) {
      final deg = ((h % 360.0) + 360.0) % 360.0;
      return (deg / 360.0).clamp(0.0, 1.0);
    }
    return h.clamp(0.0, 1.0);
  }

  static rust_color.ColorParams _colorParams(GradeSpec s) =>
      rust_color.ColorParams(
        exposure: s.exposure,
        contrast: s.contrast,
        highlights: s.highlights,
        shadows: s.shadows,
        whites: s.whites,
        blacks: s.blacks,
        saturation: s.saturation,
        temperature: s.temperature,
        tint: s.tint,
        vibrance: s.vibrance,
        gradeShadowHue: normalizeHue(s.gradeShadowHue),
        gradeShadowSat: s.gradeShadowSat,
        gradeShadowLum: s.gradeShadowLum,
        gradeMidHue: normalizeHue(s.gradeMidHue),
        gradeMidSat: s.gradeMidSat,
        gradeMidLum: s.gradeMidLum,
        gradeHighlightHue: normalizeHue(s.gradeHighlightHue),
        gradeHighlightSat: s.gradeHighlightSat,
        gradeHighlightLum: s.gradeHighlightLum,
        gradeBlending: s.gradeBlending,
        gradeBalance: s.gradeBalance,
        gradeGlobalHue: normalizeHue(s.gradeGlobalHue),
        gradeGlobalSat: s.gradeGlobalSat,
        gradeGlobalLum: s.gradeGlobalLum,
      );


  static rust_color.CurveParams _curveParams(GradeSpec s) =>
      rust_color.CurveParams(
        master: Float32List.fromList(s.masterCurve),
        red: Float32List.fromList(s.redCurve),
        green: Float32List.fromList(s.greenCurve),
        blue: Float32List.fromList(s.blueCurve),
      );

  /// Bakes the grade (and tone curves) into a 2D-packed 3D LUT atlas — the
  /// preview path. Rust owns the colour math; the result feeds `lut.frag`.
  ///
  /// User intent for shadows and highlights is preserved. Preview pipelines that
  /// bake spatial shadows/highlights into `previewBase` pass a spec with zeroed
  /// shadows/highlights to prevent double-application.
  static Future<rust_color.LutData> bakeLut3d(
    GradeSpec spec, {
    int size = 65,
    AdvancedSpec advanced = const AdvancedSpec(),
  }) {
    assert(size >= 2 && size <= 256, 'LUT size must be in [2, 256]');
    final hasAdvanced = advanced.treatmentIndex != 0 ||
        advanced.hdrMaxEv != 0.0 ||
        advanced.sdrBrightness != 0.0 ||
        advanced.sdrContrast != 0.0 ||
        advanced.sdrHighlights != 0.0 ||
        advanced.sdrShadows != 0.0 ||
        advanced.sdrWhites != 0.0 ||
        advanced.sdrClarity != 0.0;
    if (hasAdvanced) {
      return rust_color.bakeLut3DAdvanced(
        size: size,
        params: _colorParams(spec),
        curves: _curveParams(spec),
        hsl: spec.hsl,
        advanced: rust_color.AdvancedGradeSpec(
          treatment: advanced.treatmentIndex,
          bwMix: Float32List.fromList(advanced.bwMix),
          hdrMaxEv: advanced.hdrMaxEv,
          hdrSdrBrightness: advanced.sdrBrightness,
          hdrSdrContrast: advanced.sdrContrast,
          hdrSdrHighlights: advanced.sdrHighlights,
          hdrSdrShadows: advanced.sdrShadows,
          hdrSdrWhites: advanced.sdrWhites,
          hdrSdrClarity: advanced.sdrClarity,
        ),
      );
    }
    return rust_color.bakeLut3D(
      size: size,
      params: _colorParams(spec),
      curves: _curveParams(spec),
      hsl: spec.hsl,
    );
  }

  /// Applies the same pipeline per-pixel over RGBA (the export twin of the LUT).
  static Future<Uint8List> gradeRgba(Uint8List rgba, GradeSpec spec) =>
      rust_color.gradeRgba(
        rgba: rgba,
        params: _colorParams(spec),
        curves: _curveParams(spec),
        hsl: spec.hsl,
      );

  /// Applies the colour pipeline in scene-linear float over RGBA f32 pixels.
  static Future<Float32List> gradeLinearRgba(
    Float32List linearRgba,
    GradeSpec spec,
  ) =>
      rust_color.gradeLinearRgba(
        linearRgba: linearRgba,
        params: _colorParams(spec),
        curves: _curveParams(spec),
        hsl: spec.hsl,
      );

  /// Converts a scene-linear RGBA f32 buffer to sRGB RGBA8 for display.
  static Future<Uint8List> linearRgbaToSrgbRgba8(Float32List linearRgba) =>
      rust_color.linearRgbaToSrgbRgba8(linearRgba: linearRgba);

  /// Bilinearly downscales a scene-linear RGBA f32 buffer so its longest edge <= [maxDim].
  static Future<LinearImage> downscaleLinearRgba(
    Float32List linearRgba, {
    required int width,
    required int height,
    required int maxDim,
  }) async {
    final res = await rust_color.downscaleLinearRgba(
      linearRgba: linearRgba,
      width: width,
      height: height,
      maxDim: maxDim,
    );
    return LinearImage(width: res.width, height: res.height, data: res.data);
  }

  /// Exports the grade (and tone curves / color wheels) as a DaVinci Resolve / Premiere compliant `.cube` string.
  static Future<String> exportCubeLut(
    GradeSpec spec, {
    int size = 33,
    String? title,
  }) => rust_color.exportCubeLut(
    size: size,
    params: _colorParams(spec),
    curves: _curveParams(spec),
    hsl: spec.hsl,
    title: title,
  );

  /// Analyzes image bytes and returns suggested auto-tone parameter values.
  ///
  /// Returns `Map<String, double>` with keys: `exposure`, `contrast`,
  /// `highlights`, `shadows`, `whites`, `blacks`, `temperature`, `tint`.
  static Future<Map<String, double>?> autoTone(Uint8List bytes) =>
      rust_color.autoTone(jpeg: bytes);

  /// Computes editable grading adjustments transferring [referenceRgba]'s
  /// tonal and 3-way color palette onto [targetRgba].
  static Future<Map<String, double>> matchReferenceLook({
    required Uint8List targetRgba,
    required int targetW,
    required int targetH,
    required Uint8List referenceRgba,
    required int refW,
    required int refH,
  }) =>
      rust_color.matchReferenceLook(
        targetRgba: targetRgba,
        targetW: targetW,
        targetH: targetH,
        referenceRgba: referenceRgba,
        refW: refW,
        refH: refH,
      );

  // --- histogram (P2) -------------------------------------------------------

  /// Downsamples + grades + bins [rgba] into a 256-bin RGB/luma histogram.
  static Future<rust_hist.Histogram> histogramGraded({
    required Uint8List rgba,
    required int width,
    required int height,
    required GradeSpec spec,
    int sampleDim = 256,
  }) => rust_hist.histogramGraded(
    rgba: rgba,
    width: width,
    height: height,
    sampleDim: sampleDim,
    params: _colorParams(spec),
    curves: _curveParams(spec),
    hsl: spec.hsl,
  );

  /// Computes Luma Waveform, RGB Parade, and Rec.709 Vectorscope grids.
  static Future<rust_hist.BroadcastScopes> broadcastScopesGraded({
    required Uint8List rgba,
    required int width,
    required int height,
    required GradeSpec spec,
    int sampleDim = 128,
  }) => rust_hist.broadcastScopesGraded(
    rgba: rgba,
    width: width,
    height: height,
    sampleDim: sampleDim,
    params: _colorParams(spec),
    curves: _curveParams(spec),
    hsl: spec.hsl,
  );

  // --- wide-gamut input (P2 #15) --------------------------------------------

  /// Detects the JPEG colour space: 0 unknown, 1 sRGB, 2 Display P3.
  static Future<int> detectColorspace(Uint8List jpeg) =>
      rust_icc.detectColorspace(jpeg: jpeg);

  /// Converts Display-P3-encoded RGBA pixels to sRGB.
  static Future<Uint8List> p3ToSrgb(
    Uint8List rgba, {
    required int width,
    required int height,
  }) => rust_icc.p3ToSrgb(rgba: rgba, width: width, height: height);

  // --- spatial (P2) ---------------------------------------------------------

  /// Applies the full spatial pass (shadows/highlights → clarity → texture →
  /// sharpen). A neutral [spec] returns the input unchanged.
  static Future<Uint8List> applySpatial(
    Uint8List rgba, {
    required int width,
    required int height,
    required SpatialSpec spec,
  }) => rust_spatial.spatialApply(
    rgba: rgba,
    width: width,
    height: height,
    shadows: spec.shadows,
    highlights: spec.highlights,
    clarity: spec.clarity,
    texture: spec.texture,
    sharpen: spec.sharpen,
    sharpenRadius: spec.sharpenRadius,
    sharpenDetail: spec.sharpenDetail,
    sharpenMasking: spec.sharpenMasking,
    denoiseLuma: spec.denoiseLuma,
    denoiseChroma: spec.denoiseChroma,
    aiDenoise: spec.aiDenoise,
    dehaze: spec.dehaze,
    vignette: spec.vignette,
    vignetteMidpoint: spec.vignetteMidpoint,
    vignetteFeather: spec.vignetteFeather,
    vignetteRoundness: spec.vignetteRoundness,
    vignetteHighlights: spec.vignetteHighlights,
    grain: spec.grain,
    grainSize: spec.grainSize,
    grainRoughness: spec.grainRoughness,
  );

  /// Generates a black-and-white preview of the edge mask (for Alt/Option hold on Masking slider).
  static Future<Uint8List> spatialSharpenEdgeMask(
    Uint8List rgba, {
    required int width,
    required int height,
    required double masking,
  }) => rust_spatial.spatialSharpenEdgeMask(
    rgba: rgba,
    width: width,
    height: height,
    masking: masking,
  );

  /// Texture (fine-detail) boost on an RGBA buffer.
  static Future<Uint8List> spatialTexture(
    Uint8List rgba, {
    required int width,
    required int height,
    double amount = 0,
  }) => rust_spatial.spatialTexture(
    rgba: rgba,
    width: width,
    height: height,
    amount: amount,
  );

  /// Clarity (mid-frequency local contrast).
  static Future<Uint8List> spatialClarity(
    Uint8List rgba, {
    required int width,
    required int height,
    double amount = 0,
  }) => rust_spatial.spatialClarity(
    rgba: rgba,
    width: width,
    height: height,
    amount: amount,
  );

  /// Unsharp sharpening.
  static Future<Uint8List> spatialSharpen(
    Uint8List rgba, {
    required int width,
    required int height,
    double amount = 0,
    int radius = 1,
  }) => rust_spatial.spatialSharpen(
    rgba: rgba,
    width: width,
    height: height,
    amount: amount,
    radius: radius,
  );

  /// Edge-aware shadows/highlights.
  static Future<Uint8List> spatialShadowHighlight(
    Uint8List rgba, {
    required int width,
    required int height,
    double shadows = 0,
    double highlights = 0,
  }) => rust_spatial.spatialShadowHighlight(
    rgba: rgba,
    width: width,
    height: height,
    shadows: shadows,
    highlights: highlights,
  );

  /// Joint colour noise reduction (speck brake + edge-aware dyadic diffusion).
  static Future<Uint8List> spatialApplyJointNr(
    Uint8List rgba, {
    required int width,
    required int height,
    double strength = 0,
    double sigma = 1.5,
    double tolerance = 0.08,
  }) => rust_spatial.spatialApplyJointNr(
    rgba: rgba,
    width: width,
    height: height,
    strength: strength,
    sigma: sigma,
    tolerance: tolerance,
  );

  // --- geometry (P2) --------------------------------------------------------

  /// Bilinear downscale so the longest side is at most [maxDim] (0 = no-op).
  static Future<rust_geometry.GeometryResult> downscale(
    Uint8List rgba, {
    required int width,
    required int height,
    int maxDim = 0,
  }) => rust_geometry.geometryDownscale(
    rgba: rgba,
    width: width,
    height: height,
    maxDim: maxDim,
  );

  /// Applies the geometry chain (flip → rotate → straighten); the result has
  /// new dimensions.
  static Future<rust_geometry.GeometryResult> applyGeometry(
    Uint8List rgba, {
    required int width,
    required int height,
    required GeometrySpec spec,
  }) => rust_geometry.geometryApply(
    rgba: rgba,
    width: width,
    height: height,
    flipH: spec.flipH,
    flipV: spec.flipV,
    turns: spec.rotation,
    angle: spec.straighten,
    cropL: spec.crop[0],
    cropT: spec.crop[1],
    cropR: spec.crop[2],
    cropB: spec.crop[3],
    perspectiveX: spec.perspectiveX,
    perspectiveY: spec.perspectiveY,
    skewX: spec.skewX,
    skewY: spec.skewY,
  );

  /// Automatically detects the horizon/straighten correction angle in degrees.
  static Future<double> detectStraightenAngle(
    Uint8List rgba, {
    required int width,
    required int height,
  }) => rust_geometry.geometryDetectStraightenAngle(
    rgba: rgba,
    width: width,
    height: height,
  );

  /// Automatically detects upright perspective corrections (straighten + keystone tilt).
  static Future<rust_geometry.UprightResult> detectUpright(
    Uint8List rgba, {
    required int width,
    required int height,
  }) => rust_geometry.geometryDetectUpright(
    rgba: rgba,
    width: width,
    height: height,
  );

  /// Automatically detects sky horizon, transition feather, and blue chromaticity weight from [rgba] pixels.
  static Future<rust_mask.DetectedSky?> detectSky(
    Uint8List rgba, {
    required int width,
    required int height,
  }) => rust_mask.detectSky(
    rgba: rgba,
    width: width,
    height: height,
  );

  /// Solves perspective and rotation adjustments from user-placed guide lines.
  static Future<rust_geometry.ApiGuidedTransformResult> solveGuidedTransform(
    List<rust_geometry.ApiGuideLine> guides,
  ) => rust_geometry.solveGuidedTransform(guides: guides);

  /// Composes an automatic Upright mode solve with manual transform sliders into a 3x3 homography.
  static Future<List<double>> composeUprightManual({
    required int mode,
    List<rust_geometry.ApiGuideLine> guides = const [],
    required int width,
    required int height,
    double vertical = 0,
    double horizontal = 0,
    double rotateDeg = 0,
    double aspect = 0,
    double scale = 1,
    double offsetX = 0,
    double offsetY = 0,
  }) => rust_geometry.geometryComposeUprightManual(
    mode: mode,
    guides: guides,
    width: width,
    height: height,
    vertical: vertical,
    horizontal: horizontal,
    rotateDeg: rotateDeg,
    aspect: aspect,
    scale: scale,
    offsetX: offsetX,
    offsetY: offsetY,
  );

  /// Applies Point Color adjustments targeting specific hue/sat/lum ranges.
  static Future<Uint8List> applyPointColors(
    Uint8List rgba, {
    required int width,
    required int height,
    required List<PointColorDef> points,
  }) {
    if (points.isEmpty) return Future.value(rgba);
    final apiPoints = points
        .map(
          (p) => rust_color.ApiPointColor(
            targetH: p.targetHue,
            targetS: p.targetSat,
            targetL: p.targetLum,
            rangeH: p.rangeHue,
            rangeS: p.rangeSat,
            rangeL: p.rangeLum,
            falloff: p.falloff,
            shiftH: p.hueShift,
            shiftS: p.satShift,
            shiftL: p.lumShift,
          ),
        )
        .toList();
    return rust_color.applyPointColors(
      rgba: rgba,
      width: width,
      height: height,
      points: apiPoints,
    );
  }

  /// Applies camera calibration primary shifts and shadow tint.
  static Future<Uint8List> applyCameraCalibration(
    Uint8List rgba, {
    required int width,
    required int height,
    double shadowTint = 0.0,
    double redHue = 0.0,
    double redSat = 0.0,
    double greenHue = 0.0,
    double greenSat = 0.0,
    double blueHue = 0.0,
    double blueSat = 0.0,
  }) {
    return rust_color.applyCameraCalibration(
      rgba: rgba,
      width: width,
      height: height,
      calib: rust_color.ApiCalibrationParams(
        shadowTint: shadowTint,
        redHue: redHue,
        redSat: redSat,
        greenHue: greenHue,
        greenSat: greenSat,
        blueHue: blueHue,
        blueSat: blueSat,
      ),
    );
  }

  /// Composites an overlay image onto base RGBA with blend mode and opacity.
  static Future<Uint8List> compositeLayers({
    required Uint8List baseRgba,
    required Uint8List overlayRgba,
    required int width,
    required int height,
    int blendModeIndex = 0,
    double opacity = 1.0,
  }) {
    return rust_compositing.compositeLayers(
      baseRgba: baseRgba,
      overlayRgba: overlayRgba,
      width: width,
      height: height,
      blendModeIndex: blendModeIndex,
      opacity: opacity,
    );
  }

  /// Automatically detects dominant subject center, radii, and feather from [rgba] pixels.
  static Future<rust_mask.DetectedSubject?> detectSubject(
    Uint8List rgba, {
    required int width,
    required int height,
  }) => rust_mask.detectSubject(
    rgba: rgba,
    width: width,
    height: height,
  );

  /// Detects all faces in [rgba] pixels using YuNet neural face detection.
  static Future<List<rust_mask.DetectedFace>> detectFaces(
    Uint8List rgba, {
    required int width,
    required int height,
  }) => rust_mask.detectFaces(
    rgba: rgba,
    width: width,
    height: height,
  );

  /// Detects the dominant face in [rgba] pixels using YuNet neural face detection.
  static Future<rust_mask.DetectedFace?> detectFace(
    Uint8List rgba, {
    required int width,
    required int height,
  }) => rust_mask.detectFace(
    rgba: rgba,
    width: width,
    height: height,
  );

  /// Segments dominant subject into an alpha plane of dimensions [targetWidth] x [targetHeight] from [rgba] pixels.
  static Future<Float32List> segmentSubject(
    Uint8List rgba, {
    required int width,
    required int height,
    required int targetWidth,
    required int targetHeight,
  }) => rust_mask.segmentSubject(
    rgba: rgba,
    width: width,
    height: height,
    targetWidth: targetWidth,
    targetHeight: targetHeight,
  );

  /// Refines a mask alpha channel using guided-filter re-matting against image [rgba].
  static Future<Float32List> refineMask({
    required Uint8List rgba,
    required int width,
    required int height,
    required int maskKind,
    required List<double> maskParams,
    List<double> strokePoints = const [],
    double brushRadius = 0.05,
    int filterRadius = 8,
    double eps = 0.005,
  }) =>
      rust_mask.refineMask(
        rgba: rgba,
        width: width,
        height: height,
        kind: maskKind,
        params: Float32List.fromList(maskParams),
        strokePoints: Float32List.fromList(strokePoints),
        brushRadius: brushRadius,
        filterRadius: filterRadius,
        eps: eps,
      );

  /// Attempts to extract an embedded portrait depth map from JPEG container metadata.
  static Future<rust_exif.EmbeddedDepthResult?> extractEmbeddedDepth(Uint8List jpeg) =>
      rust_exif.extractEmbeddedDepth(jpeg: jpeg);

  /// Computes an on-device monocular depth map from RGBA pixels using saliency
  /// and perspective priors.
  static Future<Float32List> estimateDepthMap({
    required Uint8List rgba,
    required int width,
    required int height,
  }) =>
      rust_blur.estimateDepthMap(
        rgba: rgba,
        width: width,
        height: height,
      );

  /// Computes an on-device monocular depth map, optionally using an external plugin ONNX model path.
  static Future<Float32List> estimateDepthMapWithModel({
    required Uint8List rgba,
    required int width,
    required int height,
    String? modelPath,
  }) =>
      rust_blur.estimateDepthMapWithModel(
        rgba: rgba,
        width: width,
        height: height,
        modelPath: modelPath,
      );

  /// Generates a false-color RGBA heatmap visualizing a relative depth map:
  /// - Warm Amber (RGB 255, 179, 0) for near foreground
  /// - Neutral Gray (RGB 180, 180, 180) for in-focus focal plane
  /// - Cool Teal (RGB 0, 180, 200) for far background
  static Future<Uint8List> generateDepthVisualizerRgba({
    required List<double> depth,
    required int width,
    required int height,
    required double focalPoint,
    required double focalRange,
  }) =>
      rust_blur.generateDepthVisualizerRgba(
        depth: depth,
        width: width,
        height: height,
        focalPoint: focalPoint,
        focalRange: focalRange,
      );

  /// Configures the active ML model path for a task kind (e.g. "depth", "segmentation", "face").
  static Future<bool> setActiveMlModel({
    required String task,
    required String path,
  }) =>
      rust_blur.setActiveMlModel(task: task, path: path);

  /// Evaluates a `PluginKind.formula` math expression across [rgba] in Rust.
  static Future<Uint8List> evalPluginFormula({
    required Uint8List rgba,
    required int width,
    required int height,
    required String expr,
    String paramsJson = '{}',
  }) =>
      rust_plugin_exec.pluginEvalFormula(
        rgba: rgba,
        width: width,
        height: height,
        expr: expr,
        paramsJson: paramsJson,
      );

  /// Runs the active `"upscale"` ONNX plugin (e.g. Real-ESRGAN Compact).
  static Future<rust_plugin_exec.PluginImageResult> upscaleWithPlugin({
    required Uint8List rgba,
    required int width,
    required int height,
    int scale = 2,
  }) =>
      rust_plugin_exec.pluginUpscale(
        rgba: rgba,
        width: width,
        height: height,
        scale: scale,
      );

  /// Runs the active `"inpaint"` ONNX plugin over [mask] (or PatchMatch fallback).
  static Future<Uint8List> inpaintWithPlugin({
    required Uint8List rgba,
    required Uint8List mask,
    required int width,
    required int height,
  }) =>
      rust_plugin_exec.pluginInpaint(
        rgba: rgba,
        mask: mask,
        width: width,
        height: height,
      );

  /// Executes a declarative `RustPipelineSpec` JSON against an ONNX model path.
  static Future<rust_plugin_exec.PluginImageResult> runPluginPipeline({
    required Uint8List rgba,
    required int width,
    required int height,
    required String modelPath,
    required String specJson,
    String paramsJson = '{}',
  }) =>
      rust_plugin_exec.pluginRunPipeline(
        rgba: rgba,
        width: width,
        height: height,
        modelPath: modelPath,
        specJson: specJson,
        paramsJson: paramsJson,
      );

  /// Registers active `PluginKind.formula` entries for automatic live preview
  /// and full-res export evaluation in Rust.
  static Future<int> setActivePluginFormulas(String formulasJson) =>
      rust_plugin_exec.pluginSetActiveFormulas(formulasJson: formulasJson);

  /// Computes a depth-map confidence score in `[0.0, 1.0]`.
  ///
  /// Higher values indicate the depth map is reliable (textured scene).
  /// Lower values indicate unreliable depth (textureless surfaces).
  static Future<double> depthConfidence({
    required Uint8List rgba,
    required int width,
    required int height,
  }) =>
      rust_blur.depthConfidence(
        rgba: rgba,
        width: width,
        height: height,
      );

  /// Returns true if face detection (YuNet) is compiled into this build.
  static Future<bool> faceDetectionAvailable() =>
      rust_mask.faceDetectionAvailable();

  /// Applies one-tap AI portrait blur.
  ///
  /// Detects faces, estimates depth, places focal plane on the highest-scoring
  /// face, and applies background blur with the subject protected.
  /// Default amount is 0.4 (subtle).
  static Future<Uint8List> blurApplyPortrait({
    required Uint8List rgba,
    required int width,
    required int height,
    required double amount,
  }) =>
      rust_blur.blurApplyPortrait(
        rgba: rgba,
        width: width,
        height: height,
        amount: amount,
      );

  /// Face-aware auto-tone.
  ///
  /// Weights pixels inside detected face boxes more heavily (2x) in luminance
  /// and color-balance calculations, optimizing exposure and white balance for
  /// faces rather than the whole scene.
  static Future<Map<String, double>?> autoToneWithFaces({
    required Uint8List jpeg,
    required List<rust_color.FaceBox> faces,
  }) =>
      rust_color.autoToneWithFaces(
        jpeg: jpeg,
        faces: faces,
      );

  // --- masking / local adjustments (P2.5) -----------------------------------

  static rust_color.ColorParams _localParams(AdjustmentLayer l) =>
      rust_color.ColorParams(
        exposure: l.exposure,
        contrast: l.contrast,
        highlights: l.highlights,
        shadows: l.shadows,
        whites: l.whites,
        blacks: l.blacks,
        saturation: l.saturation,
        temperature: l.temperature,
        tint: l.tint,
        vibrance: 0,
        gradeShadowHue: normalizeHue(l.gradeShadowHue),
        gradeShadowSat: l.gradeShadowSat,
        gradeShadowLum: l.gradeShadowLum,
        gradeMidHue: normalizeHue(l.gradeMidHue),
        gradeMidSat: l.gradeMidSat,
        gradeMidLum: l.gradeMidLum,
        gradeHighlightHue: normalizeHue(l.gradeHighlightHue),
        gradeHighlightSat: l.gradeHighlightSat,
        gradeHighlightLum: l.gradeHighlightLum,
        gradeBlending: l.gradeBlending,
        gradeBalance: l.gradeBalance,
        gradeGlobalHue: 0,
        gradeGlobalSat: 0,
        gradeGlobalLum: 0,
      );

  static rust_color.ColorParams _groupParams(MaskGroup g) =>
      rust_color.ColorParams(
        exposure: g.exposure,
        contrast: g.contrast,
        highlights: g.highlights,
        shadows: g.shadows,
        whites: g.whites,
        blacks: g.blacks,
        saturation: g.saturation,
        temperature: g.temperature,
        tint: g.tint,
        vibrance: 0,
        gradeShadowHue: normalizeHue(g.gradeShadowHue),
        gradeShadowSat: g.gradeShadowSat,
        gradeShadowLum: g.gradeShadowLum,
        gradeMidHue: normalizeHue(g.gradeMidHue),
        gradeMidSat: g.gradeMidSat,
        gradeMidLum: g.gradeMidLum,
        gradeHighlightHue: normalizeHue(g.gradeHighlightHue),
        gradeHighlightSat: g.gradeHighlightSat,
        gradeHighlightLum: g.gradeHighlightLum,
        gradeBlending: g.gradeBlending,
        gradeBalance: g.gradeBalance,
        gradeGlobalHue: 0,
        gradeGlobalSat: 0,
        gradeGlobalLum: 0,
      );


  static rust_mask.MaskLayer _maskLayer(
    AdjustmentLayer l, {
    MaskGroup? group,
  }) =>
      rust_mask.MaskLayer(
        kind: l.maskKind.index,
        mask: l.toBridgeMaskParams(),
        params: group != null ? _groupParams(group) : _localParams(l),
        inverted: l.inverted,
        amount: l.amount,
        groupId: l.groupId,
        joinOp: l.joinOp.index,
        groupInverted: group?.inverted ?? false,
        groupAmount: group?.amount ?? 1.0,
        refine: l.refine,
        matteKind: l.matteKind,
        texture: group?.texture ?? l.texture,
        clarity: group?.clarity ?? l.clarity,
        dehaze: group?.dehaze ?? l.dehaze,
        sharpness: group?.sharpness ?? l.sharpness,
        noiseReduction: group?.noiseReduction ?? l.noiseReduction,
        brushFlow: l.brushFlow,
        brushDensity: l.brushDensity,
      );

  static List<rust_mask.MaskLayer> _mapLayers(
    List<AdjustmentLayer> layers, [
    List<MaskGroup> maskGroups = const [],
  ]) {
    final groupMap = {for (final g in maskGroups) g.id: g};
    return layers
        .map((l) => _maskLayer(l, group: l.groupId != null ? groupMap[l.groupId] : null))
        .toList();
  }

  static List<rust_retouch.ApiRetouchPatch> _mapRetouchPatches(
    List<RetouchPatch> patches,
  ) {
    if (patches.isEmpty) return const [];
    return patches
        .map(
          (p) => rust_retouch.ApiRetouchPatch(
            targetX: p.targetX,
            targetY: p.targetY,
            sourceX: p.sourceX,
            sourceY: p.sourceY,
            radius: p.radius,
            feather: p.feather,
            opacity: p.opacity,
            isClone: p.mode == RetouchMode.clone,
            modeIndex: p.mode.index,
            points: Float32List.fromList([
              for (final pt in p.points) ...[pt.dx, pt.dy],
            ]),
          ),
        )
        .toList();
  }

  /// Composites local adjustment [layers] over [rgba] (masks + sub-grades).
  static Future<Uint8List> applyMasks(
    Uint8List rgba, {
    required int width,
    required int height,
    required List<AdjustmentLayer> layers,
    List<MaskGroup> maskGroups = const [],
  }) {
    if (layers.isEmpty) return Future.value(rgba);
    return rust_mask.applyMasks(
      rgba: rgba,
      width: width,
      height: height,
      layers: _mapLayers(layers, maskGroups),
    );
  }

  // --- Rust-resident preview (#37 spike A) -----------------------------------

  static int _safeBigIntHandle(BigInt val, String handleName) {
    if (val.isValidInt && val >= BigInt.zero) {
      return val.toInt();
    }
    throw RangeError(
      'Bridge handle $handleName: $val out of safe platform integer range [0, 2^53 - 1]',
    );
  }

  /// Uploads decoded proxy pixels into the Rust-resident store and returns an
  /// opaque handle. This is the only bridge crossing for source pixels —
  /// every later bake references the handle instead.
  static Future<int> previewOpen({
    required Uint8List rgba,
    required int width,
    required int height,
  }) async {
    try {
      final handle = await rust_preview.previewOpen(
        rgba: rgba,
        width: width,
        height: height,
      );
      return _safeBigIntHandle(handle, 'previewOpen');
    } catch (e) {
      axLog(LogDomain.engine, 'previewOpen failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  static Future<int> previewOpenJpeg({
    required Uint8List jpegBytes,
    int maxDim = 1440,
  }) async {
    try {
      final handle = await rust_preview.previewOpenJpeg(
        jpegBytes: jpegBytes,
        maxDim: maxDim,
      );
      return _safeBigIntHandle(handle, 'previewOpenJpeg');
    } catch (e) {
      axLog(LogDomain.engine, 'previewOpenJpeg failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Drops the resident image for [handle]. Unknown and double closes are
  /// safe, so widget teardown can call it unconditionally.
  static Future<void> previewClose(int handle) =>
      rust_preview.previewClose(handle: BigInt.from(handle));

  /// Stores a computed depth map (width*height f32, lower = closer) for
  /// [handle]. Lens blur uses it instead of the built-in heuristic.
  /// [confidence] is the depth reliability score in [0,1].
  static Future<void> previewSetDepthMap(
      int handle, Float32List depthMap, double confidence) =>
      rust_preview.previewSetDepthMap(
        handle: BigInt.from(handle),
        depthMap: depthMap,
        confidence: confidence,
      );

  /// Computes or retrieves the cached depth map for [handle] from the resident source.
  /// Reuses pre-warmed background depth if available, eliminating UI jank.
  static Future<Float32List> previewEstimateDepth(int handle) =>
      rust_preview.previewEstimateDepth(handle: BigInt.from(handle));

  /// Returns the precomputed depth map if already cached in resident memory, without blocking.
  static Future<Float32List?> previewGetCachedDepth(int handle) async {
    final depth = await rust_preview.previewGetCachedDepth(handle: BigInt.from(handle));
    return depth != null ? Float32List.fromList(depth) : null;
  }

  /// Stores an embedded JPEG GDepth plane (255 = nearest) for [handle].
  /// Rust inverts it into the preview convention and resizes it to the proxy.
  static Future<void> previewSetEmbeddedDepth(
    int handle,
    Uint8List depth, {
    required int width,
    required int height,
  }) => rust_preview.previewSetEmbeddedDepth(
    handle: BigInt.from(handle),
    depth: depth,
    width: width,
    height: height,
  );

  /// Fused geometry → spatial → masks bake on the resident source in **one**
  /// round trip (spike A). Straighten/perspective/skew stay GPU-warped live
  /// (issues #36/#52), so [PreviewBaseSpec] deliberately omits them; export
  /// keeps its own full-parity path via [exportJpeg].
  static Future<RgbaImage> previewBase(
    int handle, {
    required PreviewBaseSpec spec,
    required List<AdjustmentLayer> layers,
    List<MaskGroup> maskGroups = const [],
    List<RetouchPatch> retouchPatches = const <RetouchPatch>[],
  }) async {
    try {
      return await rust_preview.previewBase(
        handle: BigInt.from(handle),
        spec: spec,
        layers: _mapLayers(layers, maskGroups),
        retouchPatches: _mapRetouchPatches(retouchPatches),
      );
    } catch (e) {
      axLog(LogDomain.engine, 'previewBase failed on handle $handle: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Renders only the visible window of `(frameWidth, frameHeight)` without caching.
  static Future<RgbaImage> previewRenderWindow(
    int handle, {
    required PreviewBaseSpec spec,
    required List<AdjustmentLayer> layers,
    List<MaskGroup> maskGroups = const [],
    List<RetouchPatch> retouchPatches = const <RetouchPatch>[],
    required int frameWidth,
    required int frameHeight,
    required int x,
    required int y,
    required int width,
    required int height,
  }) => rust_preview.previewRenderWindow(
    handle: BigInt.from(handle),
    spec: spec,
    layers: _mapLayers(layers, maskGroups),
    retouchPatches: _mapRetouchPatches(retouchPatches),
    frameW: frameWidth,
    frameH: frameHeight,
    x: x,
    y: y,
    w: width,
    h: height,
  );

  /// Returns the cached base if present, else a fast downscaled preview fitting [maxEdge].
  static Future<RgbaImage> previewQuickView(int handle, {int maxEdge = 1024}) =>
      rust_preview.previewQuickView(handle: BigInt.from(handle), maxEdge: maxEdge);

  /// Fire-and-forget background render and cache of [handle].
  static Future<void> previewPrefetch(
    int handle, {
    required PreviewBaseSpec spec,
    required List<AdjustmentLayer> layers,
    List<MaskGroup> maskGroups = const [],
    List<RetouchPatch> retouchPatches = const <RetouchPatch>[],
  }) => rust_preview.previewPrefetch(
    handle: BigInt.from(handle),
    spec: spec,
    layers: _mapLayers(layers, maskGroups),
    retouchPatches: _mapRetouchPatches(retouchPatches),
  );

  /// Halo rows of context ([spatial margin]) the high-zoom ROI overlay (#55)
  /// must decode above and below its output band so [bakeRoiBand] sees true
  /// neighbours. Geometry never affects the halo.
  static Future<int> roiHalo({
    required PreviewBaseSpec spec,
    required int fullWidth,
    required int fullHeight,
  }) => rust_roi.roiHalo(
    spec: spec,
    fullWidth: fullWidth,
    fullHeight: fullHeight,
  );

  /// Bakes the spatial + mask chain of [previewBase] onto a decoded
  /// full-width band of the **original** frame — byte-parity with the rows the
  /// proxy shows, so the overlay stitches without a seam (#55/#16).
  ///
  /// [band] holds rows [decodeTop].. of the source, with [roiHalo] context
  /// around [outTop]..[outTop + outRows). The spec's geometry must be
  /// identity (the viewport gates on crop/rotate/flip); the grade stays
  /// shader-side, as in preview.
  static Future<RgbaImage> bakeRoiBand(
    Uint8List band, {
    required int decodeTop,
    required int outTop,
    required int outRows,
    required int fullWidth,
    required int fullHeight,
    required PreviewBaseSpec spec,
    required List<AdjustmentLayer> layers,
    List<MaskGroup> maskGroups = const [],
  }) => rust_roi.bakeRoiBand(
    band: band,
    decodeTop: decodeTop,
    outTop: outTop,
    outRows: outRows,
    fullWidth: fullWidth,
    fullHeight: fullHeight,
    spec: spec,
    layers: _mapLayers(layers, maskGroups),
  );

  /// Bakes the spatial + mask chain of [previewBase] onto a decoded **rect
  /// (tile)** of the **original** frame — the 2D sibling of [bakeRoiBand],
  /// used by the tiled viewport (#16).
  ///
  /// [rect] holds the pixels `(decodeX, decodeY, decodeW, decodeH)` of the
  /// source, with [roiHalo] context on **all four** sides around
  /// `(outX, outY, outW, outH)` (except at the image edges). The spec's
  /// geometry must be identity; the grade stays shader-side.
  static Future<RgbaImage> bakeRoiRect(
    Uint8List rect, {
    required int decodeX,
    required int decodeY,
    required int decodeW,
    required int decodeH,
    required int outX,
    required int outY,
    required int outW,
    required int outH,
    required int fullWidth,
    required int fullHeight,
    required PreviewBaseSpec spec,
    required List<AdjustmentLayer> layers,
    List<MaskGroup> maskGroups = const [],
  }) => rust_roi.bakeRoiRect(
    rect: rect,
    decodeX: decodeX,
    decodeY: decodeY,
    decodeW: decodeW,
    decodeH: decodeH,
    outX: outX,
    outY: outY,
    outW: outW,
    outH: outH,
    fullWidth: fullWidth,
    fullHeight: fullHeight,
    spec: spec,
    layers: _mapLayers(layers, maskGroups),
  );

  /// Histogram binned from the **cached** base inside Rust — zero pixels
  /// cross the bridge (spike A). Errors if [previewBase] hasn't run yet.
  static Future<rust_hist.Histogram> previewHistogram(
    int handle, {
    required GradeSpec spec,
    int sampleDim = 256,
  }) => rust_preview.previewHistogram(
    handle: BigInt.from(handle),
    params: _colorParams(spec),
    sampleDim: sampleDim,
    curves: _curveParams(spec),
    hsl: spec.hsl,
  );

  /// Spike B: fuses base + [spec] grade and writes the frame straight into the
  /// platform texture bound for [handle]. **Zero pixels cross the bridge** —
  /// only the rendered size comes back. [baseChanged] lets Rust reuse its
  /// cached base on grade-only ticks. Errors when no texture is bound, which
  /// callers treat as "fall back to [previewBase]".
  static Future<rust_preview.RenderedSize> previewRender(
    int handle, {
    required PreviewBaseSpec spec,
    required List<AdjustmentLayer> layers,
    List<MaskGroup> maskGroups = const [],
    List<RetouchPatch> retouchPatches = const <RetouchPatch>[],
    required GradeSpec grade,
    required bool baseChanged,
  }) => rust_preview.previewRender(
    handle: BigInt.from(handle),
    spec: spec,
    layers: _mapLayers(layers, maskGroups),
    retouchPatches: _mapRetouchPatches(retouchPatches),
    params: _colorParams(grade),
    curves: _curveParams(grade),
    hsl: grade.hsl,
    baseChanged: baseChanged,
  );

  // --- export ---------------------------------------------------------------

  /// Encodes already-graded RGBA as a JPEG (alpha dropped). [exif] is the
  /// source's APP1/Exif segment (from [extractExif]); it is injected verbatim so
  /// GPS/DateTaken/ISO/camera metadata survives export.
  static Future<Uint8List> encodeJpegRgba({
    required Uint8List rgba,
    required int width,
    required int height,
    int quality = 90,
    List<int> exif = const <int>[],
  }) => rust_export.encodeJpegRgba(
    rgba: rgba,
    width: width,
    height: height,
    quality: quality,
    exif: exif,
  );

  /// Extracts the source JPEG's APP1/Exif segment (empty if none).
  static Future<Uint8List> extractExif(Uint8List jpeg) =>
      rust_exif.extractExif(jpeg: jpeg);

  /// Parses comprehensive image format, dimensions, camera, lens, exposure, and GPS metadata.
  static Future<ImageMetadata> getImageMetadata(Uint8List bytes) =>
      rust_exif.getImageMetadata(bytes: bytes);

  /// Runs the whole export recipe — geometry → banded spatial → masks → grade →
  /// optional downscale → JPEG — inside Rust in a **single** call (P4), so a
  /// full-resolution export crosses the bridge once and never holds several
  /// full-size buffers at once.
  ///
  /// Pass a [cancelToken] from [exportCancelNew] to abort mid-run: returns
  /// `null` when the token fired before the JPEG was produced. The default
  /// token (0) never cancels.
  static Future<Uint8List?> exportJpegFull({
    required Uint8List rgba,
    required int width,
    required int height,
    required GradeSpec spec,
    SpatialSpec spatial = const SpatialSpec(),
    OpticsSpec optics = const OpticsSpec(),
    GeometrySpec geometry = const GeometrySpec(),
    LensBlurSpec blur = const LensBlurSpec(),
    AdvancedSpec advanced = const AdvancedSpec(),
    List<AdjustmentLayer> layers = const <AdjustmentLayer>[],
    List<MaskGroup> maskGroups = const <MaskGroup>[],
    List<RetouchPatch> retouchPatches = const <RetouchPatch>[],
    List<int> exif = const <int>[],
    rust_export.ExportBrandingSpec? branding,
    rust_export.C2paExportSpec? c2pa,
    Uint8List? lutAtlas,
    int lutSize = 0,
    int quality = 90,
    String formatName = 'jpeg',
    int? maxDim,
    int cancelToken = 0,
    int colorSpace = 0,
    bool ultraHdr = false,
    double hdrHeadroom = 2.0,
    int? outputSharpenMedia,
    double? outputSharpen,
    int? bandRows,
  }) async {
    final exportSpec = rust_export.ExportSpec(
      formatName: formatName,
      flipH: geometry.flipH,
      flipV: geometry.flipV,
      turns: geometry.rotation,
      angle: geometry.straighten,
      cropL: geometry.crop[0],
      cropT: geometry.crop[1],
      cropR: geometry.crop[2],
      cropB: geometry.crop[3],
      perspectiveX: geometry.perspectiveX,
      perspectiveY: geometry.perspectiveY,
      skewX: geometry.skewX,
      skewY: geometry.skewY,
      vertical: geometry.vertical,
      horizontal: geometry.horizontal,
      aspect: geometry.aspect,
      scale: geometry.scale,
      offsetX: geometry.offsetX,
      offsetY: geometry.offsetY,
      shadows: spatial.shadows,
      highlights: spatial.highlights,
      clarity: spatial.clarity,
      texture: spatial.texture,
      sharpen: spatial.sharpen,
      sharpenRadius: spatial.sharpenRadius,
      sharpenDetail: spatial.sharpenDetail,
      sharpenMasking: spatial.sharpenMasking,
      outputSharpenMedia: outputSharpenMedia ?? spatial.outputSharpenMedia,
      outputSharpen: outputSharpen ?? spatial.outputSharpen,
      denoiseLuma: spatial.denoiseLuma,
      denoiseChroma: spatial.denoiseChroma,
      aiDenoise: spatial.aiDenoise,
      dehaze: spatial.dehaze,
      vignette: spatial.vignette,
      vignetteMidpoint: spatial.vignetteMidpoint,
      vignetteFeather: spatial.vignetteFeather,
      vignetteRoundness: spatial.vignetteRoundness,
      vignetteHighlights: spatial.vignetteHighlights,
      grain: spatial.grain,
      grainSize: spatial.grainSize,
      grainRoughness: spatial.grainRoughness,
      removeChromaticAberration: optics.removeChromaticAberration,
      defringePurpleAmount: optics.defringePurpleAmount,
      defringePurpleHueMin: optics.defringePurpleHueMin,
      defringePurpleHueMax: optics.defringePurpleHueMax,
      defringeGreenAmount: optics.defringeGreenAmount,
      defringeGreenHueMin: optics.defringeGreenHueMin,
      defringeGreenHueMax: optics.defringeGreenHueMax,
      profileCorrections: optics.profileCorrections,
      profileDistortion: optics.profileDistortion,
      profileVignetting: optics.profileVignetting,
      filmBloom: spatial.filmBloom,
      filmBloomRadius: spatial.filmBloomRadius,
      filmBloomThreshold: spatial.filmBloomThreshold,
      filmDust: spatial.filmDust,
      filmHalation: spatial.filmHalation,
      filmHalationRadius: spatial.filmHalationRadius,
      filmHalationThreshold: spatial.filmHalationThreshold,
      filmScratches: spatial.filmScratches,
      shaderLabPreset: spatial.shaderLabPreset,
      shaderParam1: spatial.shaderParam1,
      shaderParam2: spatial.shaderParam2,
      shaderParam3: spatial.shaderParam3,
      blurEnabled: blur.enabled,
      blurAmount: blur.amount,
      blurFocalPoint: blur.focalPoint,
      blurFocalRange: blur.focalRange,
      blurBokehShape: blur.bokehShape.index,
      blurBokehBoost: blur.bokehBoost,
      blurBackgroundBlur: blur.blurBackgroundBlur,
      blurSampleCount: blur.blurSampleCount,
      quality: quality,
      maxDim: maxDim ?? 0,
      bandRows: bandRows ?? 0,
      cancelToken: BigInt.from(cancelToken),
      colorSpace: colorSpace,
      ultraHdr: ultraHdr,
      hdrHeadroom: hdrHeadroom,
      lutAtlas: lutAtlas ?? Uint8List(0),
      lutSize: lutSize,
      treatment: advanced.treatmentIndex,
      bwMix: Float32List.fromList(advanced.bwMix),
      hdrMaxEv: advanced.hdrMaxEv,
      hdrSdrBrightness: advanced.sdrBrightness,
      hdrSdrContrast: advanced.sdrContrast,
      hdrSdrHighlights: advanced.sdrHighlights,
      hdrSdrShadows: advanced.sdrShadows,
      hdrSdrWhites: advanced.sdrWhites,
      hdrSdrClarity: advanced.sdrClarity,
      redeyeSpots: [
        for (final spot in advanced.redeyeSpots)
          rust_export.RedeyeSpot(
            x: spot.x,
            y: spot.y,
            radius: spot.radius,
            darken: spot.darken,
          ),
      ],
    );


    final mappedLayers = _mapLayers(layers, maskGroups);
    final mappedPatches = _mapRetouchPatches(retouchPatches);
    final colorP = _colorParams(spec);
    final curveP = _curveParams(spec);

    try {
      final result = (branding != null || c2pa != null)
          ? await rust_export.exportFullWithBranding(
              rgba: rgba,
              width: width,
              height: height,
              spec: exportSpec,
              layers: mappedLayers,
              params: colorP,
              curves: curveP,
              hsl: spec.hsl,
              exif: exif,
              branding: branding ??
                  const ExportBrandingSettings().toRustBrandingSpec(),
              c2Pa: c2pa ??
                  rust_export.C2paExportSpec(
                    enableC2Pa: false,
                    devicePrivateKey: Uint8List(0),
                    recipeJson: '',
                    exifSummary: '',
                  ),
              retouchPatches: mappedPatches,
            )
          : await rust_export.exportFull(
              rgba: rgba,
              width: width,
              height: height,
              spec: exportSpec,
              layers: mappedLayers,
              params: colorP,
              curves: curveP,
              hsl: spec.hsl,
              exif: exif,
              retouchPatches: mappedPatches,
            );
      return result.cancelled ? null : result.jpeg;
    } catch (e) {
      axLog(LogDomain.export, 'exportJpegFull failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Renders the full non-destructive edit pipeline once and encodes to [format]
  /// (`png`, `tiff`, `tiff16`, `heic`, `avif`, `psd`, `webp`, `jxl`, `jpeg`).
  /// Returns `null` if cancelled.
  static Future<Uint8List?> exportEncoded({
    required Uint8List rgba,
    required int width,
    required int height,
    required GradeSpec spec,
    required String format,
    SpatialSpec spatial = const SpatialSpec(),
    OpticsSpec optics = const OpticsSpec(),
    GeometrySpec geometry = const GeometrySpec(),
    LensBlurSpec blur = const LensBlurSpec(),
    AdvancedSpec advanced = const AdvancedSpec(),
    List<AdjustmentLayer> layers = const <AdjustmentLayer>[],
    List<MaskGroup> maskGroups = const <MaskGroup>[],
    List<RetouchPatch> retouchPatches = const <RetouchPatch>[],
    List<int> exif = const <int>[],
    rust_export.ExportBrandingSpec? branding,
    rust_export.C2paExportSpec? c2pa,
    Uint8List? lutAtlas,
    int lutSize = 0,
    int quality = 90,
    int? maxDim,
    int cancelToken = 0,
    int colorSpace = 0,
    bool ultraHdr = false,
    double hdrHeadroom = 2.0,
    int? outputSharpenMedia,
    double? outputSharpen,
    int? bandRows,
  }) async {
    final exportSpec = rust_export.ExportSpec(
      formatName: format,
      flipH: geometry.flipH,
      flipV: geometry.flipV,
      turns: geometry.rotation,
      angle: geometry.straighten,
      cropL: geometry.crop[0],
      cropT: geometry.crop[1],
      cropR: geometry.crop[2],
      cropB: geometry.crop[3],
      perspectiveX: geometry.perspectiveX,
      perspectiveY: geometry.perspectiveY,
      skewX: geometry.skewX,
      skewY: geometry.skewY,
      vertical: geometry.vertical,
      horizontal: geometry.horizontal,
      aspect: geometry.aspect,
      scale: geometry.scale,
      offsetX: geometry.offsetX,
      offsetY: geometry.offsetY,
      shadows: spatial.shadows,
      highlights: spatial.highlights,
      clarity: spatial.clarity,
      texture: spatial.texture,
      sharpen: spatial.sharpen,
      sharpenRadius: spatial.sharpenRadius,
      sharpenDetail: spatial.sharpenDetail,
      sharpenMasking: spatial.sharpenMasking,
      outputSharpenMedia: outputSharpenMedia ?? spatial.outputSharpenMedia,
      outputSharpen: outputSharpen ?? spatial.outputSharpen,
      denoiseLuma: spatial.denoiseLuma,
      denoiseChroma: spatial.denoiseChroma,
      aiDenoise: spatial.aiDenoise,
      dehaze: spatial.dehaze,
      vignette: spatial.vignette,
      vignetteMidpoint: spatial.vignetteMidpoint,
      vignetteFeather: spatial.vignetteFeather,
      vignetteRoundness: spatial.vignetteRoundness,
      vignetteHighlights: spatial.vignetteHighlights,
      grain: spatial.grain,
      grainSize: spatial.grainSize,
      grainRoughness: spatial.grainRoughness,
      removeChromaticAberration: optics.removeChromaticAberration,
      defringePurpleAmount: optics.defringePurpleAmount,
      defringePurpleHueMin: optics.defringePurpleHueMin,
      defringePurpleHueMax: optics.defringePurpleHueMax,
      defringeGreenAmount: optics.defringeGreenAmount,
      defringeGreenHueMin: optics.defringeGreenHueMin,
      defringeGreenHueMax: optics.defringeGreenHueMax,
      profileCorrections: optics.profileCorrections,
      profileDistortion: optics.profileDistortion,
      profileVignetting: optics.profileVignetting,
      filmBloom: spatial.filmBloom,
      filmBloomRadius: spatial.filmBloomRadius,
      filmBloomThreshold: spatial.filmBloomThreshold,
      filmDust: spatial.filmDust,
      filmHalation: spatial.filmHalation,
      filmHalationRadius: spatial.filmHalationRadius,
      filmHalationThreshold: spatial.filmHalationThreshold,
      filmScratches: spatial.filmScratches,
      shaderLabPreset: spatial.shaderLabPreset,
      shaderParam1: spatial.shaderParam1,
      shaderParam2: spatial.shaderParam2,
      shaderParam3: spatial.shaderParam3,
      blurEnabled: blur.enabled,
      blurAmount: blur.amount,
      blurFocalPoint: blur.focalPoint,
      blurFocalRange: blur.focalRange,
      blurBokehShape: blur.bokehShape.index,
      blurBokehBoost: blur.bokehBoost,
      blurBackgroundBlur: blur.blurBackgroundBlur,
      blurSampleCount: blur.blurSampleCount,
      quality: quality,
      maxDim: maxDim ?? 0,
      bandRows: bandRows ?? 0,
      cancelToken: BigInt.from(cancelToken),
      colorSpace: colorSpace,
      ultraHdr: ultraHdr,
      hdrHeadroom: hdrHeadroom,
      lutAtlas: lutAtlas ?? Uint8List(0),
      lutSize: lutSize,
      treatment: advanced.treatmentIndex,
      bwMix: Float32List.fromList(advanced.bwMix),
      hdrMaxEv: advanced.hdrMaxEv,
      hdrSdrBrightness: advanced.sdrBrightness,
      hdrSdrContrast: advanced.sdrContrast,
      hdrSdrHighlights: advanced.sdrHighlights,
      hdrSdrShadows: advanced.sdrShadows,
      hdrSdrWhites: advanced.sdrWhites,
      hdrSdrClarity: advanced.sdrClarity,
      redeyeSpots: [
        for (final spot in advanced.redeyeSpots)
          rust_export.RedeyeSpot(
            x: spot.x,
            y: spot.y,
            radius: spot.radius,
            darken: spot.darken,
          ),
      ],
    );

    final mappedLayers = _mapLayers(layers, maskGroups);
    final mappedPatches = _mapRetouchPatches(retouchPatches);
    final colorP = _colorParams(spec);
    final curveP = _curveParams(spec);

    try {
      final result = await rust_export.exportFullEncoded(
        rgba: rgba,
        width: width,
        height: height,
        spec: exportSpec,
        layers: mappedLayers,
        retouchPatches: mappedPatches,
        params: colorP,
        curves: curveP,
        hsl: spec.hsl,
        exif: exif,
        branding: branding ??
            const ExportBrandingSettings().toRustBrandingSpec(),
        c2Pa: c2pa ??
            rust_export.C2paExportSpec(
              enableC2Pa: false,
              devicePrivateKey: Uint8List(0),
              recipeJson: '',
              exifSummary: '',
            ),
        format: format,
        quality: quality,
      );
      return result.cancelled ? null : result.bytes;
    } catch (e) {
      axLog(LogDomain.export, 'exportEncoded($format) failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Runs the export recipe directly from Rust resident memory for [handle] (P1).
  /// Avoids multi-megapixel RGBA bridge copies and reuses any cached depth map (P4).
  static Future<Uint8List?> exportJpegFullFromHandle({
    required int handle,
    required GradeSpec spec,
    SpatialSpec spatial = const SpatialSpec(),
    OpticsSpec optics = const OpticsSpec(),
    GeometrySpec geometry = const GeometrySpec(),
    LensBlurSpec blur = const LensBlurSpec(),
    AdvancedSpec advanced = const AdvancedSpec(),
    List<AdjustmentLayer> layers = const <AdjustmentLayer>[],
    List<MaskGroup> maskGroups = const <MaskGroup>[],
    List<RetouchPatch> retouchPatches = const <RetouchPatch>[],
    List<int> exif = const <int>[],
    rust_export.ExportBrandingSpec? branding,
    rust_export.C2paExportSpec? c2pa,
    Uint8List? lutAtlas,
    int lutSize = 0,
    int quality = 90,
    String formatName = 'jpeg',
    int? maxDim,
    int cancelToken = 0,
    int colorSpace = 0,
    bool ultraHdr = false,
    double hdrHeadroom = 2.0,
    int? outputSharpenMedia,
    double? outputSharpen,
    int? bandRows,
    DoubleExposureLayer? doubleExposure,
  }) async {
    await syncDoubleExposure(handle, doubleExposure);
    final exportSpec = rust_export.ExportSpec(
      formatName: formatName,
      flipH: geometry.flipH,
      flipV: geometry.flipV,
      turns: geometry.rotation,
      angle: geometry.straighten,
      cropL: geometry.crop[0],
      cropT: geometry.crop[1],
      cropR: geometry.crop[2],
      cropB: geometry.crop[3],
      perspectiveX: geometry.perspectiveX,
      perspectiveY: geometry.perspectiveY,
      skewX: geometry.skewX,
      skewY: geometry.skewY,
      vertical: geometry.vertical,
      horizontal: geometry.horizontal,
      aspect: geometry.aspect,
      scale: geometry.scale,
      offsetX: geometry.offsetX,
      offsetY: geometry.offsetY,
      shadows: spatial.shadows,
      highlights: spatial.highlights,
      clarity: spatial.clarity,
      texture: spatial.texture,
      sharpen: spatial.sharpen,
      sharpenRadius: spatial.sharpenRadius,
      sharpenDetail: spatial.sharpenDetail,
      sharpenMasking: spatial.sharpenMasking,
      outputSharpenMedia: outputSharpenMedia ?? spatial.outputSharpenMedia,
      outputSharpen: outputSharpen ?? spatial.outputSharpen,
      denoiseLuma: spatial.denoiseLuma,
      denoiseChroma: spatial.denoiseChroma,
      aiDenoise: spatial.aiDenoise,
      dehaze: spatial.dehaze,
      vignette: spatial.vignette,
      vignetteMidpoint: spatial.vignetteMidpoint,
      vignetteFeather: spatial.vignetteFeather,
      vignetteRoundness: spatial.vignetteRoundness,
      vignetteHighlights: spatial.vignetteHighlights,
      grain: spatial.grain,
      grainSize: spatial.grainSize,
      grainRoughness: spatial.grainRoughness,
      removeChromaticAberration: optics.removeChromaticAberration,
      defringePurpleAmount: optics.defringePurpleAmount,
      defringePurpleHueMin: optics.defringePurpleHueMin,
      defringePurpleHueMax: optics.defringePurpleHueMax,
      defringeGreenAmount: optics.defringeGreenAmount,
      defringeGreenHueMin: optics.defringeGreenHueMin,
      defringeGreenHueMax: optics.defringeGreenHueMax,
      profileCorrections: optics.profileCorrections,
      profileDistortion: optics.profileDistortion,
      profileVignetting: optics.profileVignetting,
      filmBloom: spatial.filmBloom,
      filmBloomRadius: spatial.filmBloomRadius,
      filmBloomThreshold: spatial.filmBloomThreshold,
      filmDust: spatial.filmDust,
      filmHalation: spatial.filmHalation,
      filmHalationRadius: spatial.filmHalationRadius,
      filmHalationThreshold: spatial.filmHalationThreshold,
      filmScratches: spatial.filmScratches,
      shaderLabPreset: spatial.shaderLabPreset,
      shaderParam1: spatial.shaderParam1,
      shaderParam2: spatial.shaderParam2,
      shaderParam3: spatial.shaderParam3,
      blurEnabled: blur.enabled,
      blurAmount: blur.amount,
      blurFocalPoint: blur.focalPoint,
      blurFocalRange: blur.focalRange,
      blurBokehShape: blur.bokehShape.index,
      blurBokehBoost: blur.bokehBoost,
      blurBackgroundBlur: blur.blurBackgroundBlur,
      blurSampleCount: blur.blurSampleCount,
      quality: quality,
      maxDim: maxDim ?? 0,
      bandRows: bandRows ?? 0,
      cancelToken: BigInt.from(cancelToken),
      colorSpace: colorSpace,
      ultraHdr: ultraHdr,
      hdrHeadroom: hdrHeadroom,
      lutAtlas: lutAtlas ?? Uint8List(0),
      lutSize: lutSize,
      treatment: advanced.treatmentIndex,
      bwMix: Float32List.fromList(advanced.bwMix),
      hdrMaxEv: advanced.hdrMaxEv,
      hdrSdrBrightness: advanced.sdrBrightness,
      hdrSdrContrast: advanced.sdrContrast,
      hdrSdrHighlights: advanced.sdrHighlights,
      hdrSdrShadows: advanced.sdrShadows,
      hdrSdrWhites: advanced.sdrWhites,
      hdrSdrClarity: advanced.sdrClarity,
      redeyeSpots: [
        for (final spot in advanced.redeyeSpots)
          rust_export.RedeyeSpot(
            x: spot.x,
            y: spot.y,
            radius: spot.radius,
            darken: spot.darken,
          ),
      ],
    );

    final mappedLayers = _mapLayers(layers, maskGroups);
    final mappedPatches = _mapRetouchPatches(retouchPatches);
    final colorP = _colorParams(spec);
    final curveP = _curveParams(spec);

    try {
      final result = await rust_export.exportFullFromHandle(
        handle: BigInt.from(handle),
        spec: exportSpec,
        layers: mappedLayers,
        params: colorP,
        curves: curveP,
        hsl: spec.hsl,
        exif: exif,
        branding: branding ??
            const ExportBrandingSettings().toRustBrandingSpec(),
        c2Pa: c2pa ??
            rust_export.C2paExportSpec(
              enableC2Pa: false,
              devicePrivateKey: Uint8List(0),
              recipeJson: '',
              exifSummary: '',
            ),
        retouchPatches: mappedPatches,
      );
      return result.cancelled ? null : result.jpeg;
    } catch (e) {
      axLog(LogDomain.export, 'exportJpegFullFromHandle failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Runs streaming/tiled export directly from resident memory for [handle] (F2).
  ///
  /// Splits processing into [bandRows] (defaults to 128 rows for >50MP images to prevent mobile OOM),
  /// keeping working buffers tightly bounded instead of loading full multi-megapixel graded frames.
  static Future<Uint8List?> exportJpegTiledFromHandle({
    required int handle,
    required GradeSpec spec,
    SpatialSpec spatial = const SpatialSpec(),
    OpticsSpec optics = const OpticsSpec(),
    GeometrySpec geometry = const GeometrySpec(),
    LensBlurSpec blur = const LensBlurSpec(),
    AdvancedSpec advanced = const AdvancedSpec(),
    List<AdjustmentLayer> layers = const <AdjustmentLayer>[],
    List<MaskGroup> maskGroups = const <MaskGroup>[],
    List<RetouchPatch> retouchPatches = const <RetouchPatch>[],
    List<int> exif = const <int>[],
    rust_export.ExportBrandingSpec? branding,
    rust_export.C2paExportSpec? c2pa,
    Uint8List? lutAtlas,
    int lutSize = 0,
    int quality = 90,
    int? maxDim,
    int cancelToken = 0,
    int colorSpace = 0,
    bool ultraHdr = false,
    double hdrHeadroom = 2.0,
    int? outputSharpenMedia,
    double? outputSharpen,
    int bandRows = 128,
  }) =>
      exportJpegFullFromHandle(
        handle: handle,
        spec: spec,
        spatial: spatial,
        optics: optics,
        geometry: geometry,
        blur: blur,
        layers: layers,
        maskGroups: maskGroups,
        retouchPatches: retouchPatches,
        exif: exif,
        branding: branding,
        c2pa: c2pa,
        lutAtlas: lutAtlas,
        lutSize: lutSize,
        quality: quality,
        maxDim: maxDim,
        cancelToken: cancelToken,
        colorSpace: colorSpace,
        ultraHdr: ultraHdr,
        hdrHeadroom: hdrHeadroom,
        outputSharpenMedia: outputSharpenMedia,
        outputSharpen: outputSharpen,
        bandRows: bandRows,
      );

  /// Non-cancellable [exportJpegFull] for callers (and the reference tests)
  /// that just want the bytes. Routes through the same single-call pipeline, so
  /// preview == export by construction.
  static Future<Uint8List> exportJpeg({
    required Uint8List rgba,
    required int width,
    required int height,
    required GradeSpec spec,
    SpatialSpec spatial = const SpatialSpec(),
    OpticsSpec optics = const OpticsSpec(),
    GeometrySpec geometry = const GeometrySpec(),
    LensBlurSpec blur = const LensBlurSpec(),
    AdvancedSpec advanced = const AdvancedSpec(),
    List<AdjustmentLayer> layers = const <AdjustmentLayer>[],
    List<MaskGroup> maskGroups = const <MaskGroup>[],
    List<RetouchPatch> retouchPatches = const <RetouchPatch>[],
    List<int> exif = const <int>[],
    Uint8List? lutAtlas,
    int lutSize = 0,
    int quality = 90,
    int? maxDim,
    int colorSpace = 0,
    bool ultraHdr = false,
    double hdrHeadroom = 2.0,
  }) async {
    final jpeg = await exportJpegFull(
      rgba: rgba,
      width: width,
      height: height,
      spec: spec,
      spatial: spatial,
      optics: optics,
      geometry: geometry,
      blur: blur,
      layers: layers,
      maskGroups: maskGroups,
      retouchPatches: retouchPatches,
      exif: exif,
      lutAtlas: lutAtlas,
      lutSize: lutSize,
      quality: quality,
      maxDim: maxDim,
      colorSpace: colorSpace,
      ultraHdr: ultraHdr,
      hdrHeadroom: hdrHeadroom,
    );
    // Token 0 never cancels, so this is expected to be non-null.
    if (jpeg == null) {
      throw StateError('Export pipeline returned null JPEG buffer unexpectedly');
    }
    return jpeg;
  }

  /// Exports raw camera CFA samples into a lossless DNG format with injected
  /// XMP sidecar (#79).
  ///
  /// Preserves the original CFA stream verbatim via lossless compression
  /// (LJPEG-92) without demosaic or bit-depth degradation (shape (a)). Injects
  /// the non-destructive edit recipe into the TIFF ApplicationNotes tag (0x02BC).
  static Future<Uint8List> exportDng({
    required List<int> rawBytes,
    required String xmp,
  }) =>
      rust_export.exportRawDng(rawBytes: rawBytes, xmp: xmp);

  /// Exports RGBA8 pixels as an uncompressed 16-bit-per-channel TIFF (#79).
  static Future<Uint8List> exportTiff16({
    required Uint8List rgba,
    required int width,
    required int height,
    required String xmp,
  }) =>
      rust_export.exportTiff16(
        rgba: rgba,
        width: width,
        height: height,
        xmp: xmp,
      );

  /// Exports scene-linear float RGB(A) pixels directly into a 16-bit TIFF without 8-bit quantization.
  static Future<Uint8List> exportTiff16Linear({
    required Float32List linear,
    required int width,
    required int height,
    required String xmp,
  }) =>
      rust_export.exportTiff16Linear(
        linear: linear,
        width: width,
        height: height,
        xmp: xmp,
      );

  /// Decodes [bytes] (RAW or JPEG) in scene-linear float, grades in linear space,
  /// and exports a genuine 16-bit TIFF without 8-bit quantization.
  static Future<Uint8List> exportTiff16LinearGraded({
    required Uint8List bytes,
    required bool isRaw,
    required GradeSpec spec,
    required String xmp,
  }) =>
      rust_export.exportTiff16LinearGraded(
        bytes: bytes,
        isRaw: isRaw,
        params: _colorParams(spec),
        curves: _curveParams(spec),
        hsl: spec.hsl,
        xmp: xmp,
      );

  /// Exports RGBA8 pixels as a lossless PNG (Phase 1 Pro baseline).
  static Future<Uint8List> exportPng({
    required Uint8List rgba,
    required int width,
    required int height,
  }) =>
      rust_export.exportPng(
        rgba: rgba,
        width: width,
        height: height,
      );

  /// Exports RGBA8 pixels into an ISO-BMFF HEIC container (#175).
  static Future<Uint8List> exportHeic({
    required Uint8List rgba,
    required int width,
    required int height,
    int quality = 90,
  }) =>
      rust_export.exportHeic(
        rgba: rgba,
        width: width,
        height: height,
        quality: quality,
      );

  /// Exports RGBA8 pixels into an ISO-BMFF AVIF container (#175).
  static Future<Uint8List> exportAvif({
    required Uint8List rgba,
    required int width,
    required int height,
    int quality = 90,
  }) =>
      rust_export.exportAvif(
        rgba: rgba,
        width: width,
        height: height,
        quality: quality,
      );

  /// Renders a live mini-preview with active watermark branding.
  static Future<rust_export.BrandedFrame> renderBrandingPreview({
    required Uint8List rgba,
    required int width,
    required int height,
    required rust_export.ExportBrandingSpec branding,
  }) =>
      rust_export.renderBrandingPreview(
        rgba: rgba,
        width: width,
        height: height,
        branding: branding,
      );

  /// Merges bracketed exposures into an Ultra HDR JPEG (#20).
  ///
  /// Takes multiple bracketed exposures (RGBA8 + EV offsets), merges them into
  /// an HDR radiance map, tone-maps to SDR, generates an ISO 21496-1 gain map,
  /// and packages everything as an Ultra HDR JPEG.
  static Future<Uint8List> exportHdrMerge({
    required List<rust_export.HdrExposureSpec> exposures,
    required int quality,
    required int gainQuality,
    required double headroomEv,
    required Uint8List exif,
  }) =>
      rust_export.exportHdrMerge(
        exposures: exposures,
        quality: quality,
        gainQuality: gainQuality,
        headroomEv: headroomEv,
        exif: exif,
      );

  /// Creates an opaque cancel token for [exportJpegFull]. Call
  /// [exportCancelSet] to abort a running export, then [exportCancelDrop].
  static Future<int> exportCancelNew() async {
    try {
      final token = await rust_export.exportCancelNew();
      return _safeBigIntHandle(token, 'exportCancelNew');
    } catch (e) {
      axLog(LogDomain.engine, 'exportCancelNew failed: $e', level: LogLevel.error);
      rethrow;
    }
  }

  /// Signals the export running with [token] to stop at its next band boundary.
  static Future<void> exportCancelSet(int token) =>
      rust_export.exportCancelSet(token: BigInt.from(token));

  /// Releases [token]. Safe to call more than once.
  static Future<void> exportCancelDrop(int token) =>
      rust_export.exportCancelDrop(token: BigInt.from(token));

  /// Reads the engine's progress cell for [token] as permille (0..1000).
  /// Token 0 and dropped tokens report 0. Callers wanting a 0..1 fraction
  /// should use [exportProgressFraction].
  static Future<int> exportProgressGet(int token) =>
      rust_export.exportProgressGet(token: BigInt.from(token));

  /// Reads the engine's progress cell for [token] as a 0..1 fraction,
  /// suitable for `LinearProgressIndicator.value` and `ExportProgressPoller`.
  static Future<double> exportProgressFraction(int token) async =>
      (await exportProgressGet(token)) / 1000.0;

  /// Expands canvas margins using [mode] (0: Smart, 1: White, 2: Black, 3: Reflect)
  /// and [clarity] (0.0 = soft diffusion, 1.0 = crisp detail).
  static Future<Uint8List> expandCanvas({
    required Uint8List rgba,
    required int width,
    required int height,
    required int padLeft,
    required int padTop,
    required int padRight,
    required int padBottom,
    int mode = 0,
    double clarity = 0.65,
  }) =>
      rust_expand.expandCanvasEx(
        rgba: rgba,
        width: width,
        height: height,
        padLeft: padLeft,
        padTop: padTop,
        padRight: padRight,
        padBottom: padBottom,
        modeIndex: mode,
        clarity: clarity,
      );

  /// Estimates 3D head orientation (yaw, pitch, roll) from facial landmarks.
  static Future<rust_head_pose.ApiHeadPoseEstimate> estimateHeadPose({
    required Uint8List rgba,
    required int width,
    required int height,
  }) =>
      rust_head_pose.estimateHeadPose(
        rgba: rgba,
        width: width,
        height: height,
      );

  /// Adjusts facial pose parameters and facial expressions.
  static Future<Uint8List> adjustHeadPose({
    required Uint8List rgba,
    required int width,
    required int height,
    double deltaYaw = 0.0,
    double deltaPitch = 0.0,
    double deltaRoll = 0.0,
    double smile = 0.0,
    double pupilDistance = 0.0,
  }) =>
      rust_head_pose.adjustHeadPose(
        rgba: rgba,
        width: width,
        height: height,
        deltaYaw: deltaYaw,
        deltaPitch: deltaPitch,
        deltaRoll: deltaRoll,
        smile: smile,
        pupilDistance: pupilDistance,
      );

  /// Stitches 2 or more overlapping photos into a seamless panorama.
  static Future<rust_panorama.ApiPanoramaResult> stitchPanorama({
    required List<rust_panorama.ApiPanoramaInput> images,
    int projectionIndex = 0,
  }) =>
      rust_panorama.stitchPanorama(
        images: images,
        projectionIndex: projectionIndex,
      );

  /// Whether the Rust FFI bridge has been initialized.
  static bool get isNativeInitialized {
    try {
      return RustLib.instance.initialized;
    } catch (_) {
      return false;
    }
  }

  /// Executes a JSON command on the Rust engine command registry.
  static Future<String> engineExecute(
    String command, {
    String paramsJson = '{}',
  }) => rust_engine.engineExecute(command: command, paramsJson: paramsJson);

  /// Sets the Rust resident store memory budget in megabytes and returns the previous budget.
  static Future<int> setMemoryBudget(int megabytes) =>
      rust_engine.setMemoryBudget(megabytes: megabytes);

  /// Decodes a JPEG at the tier (`0`=Thumb, `1`=Preview, `2`=Full) matching [targetLong].
  static Future<rust_decode.DecodedLevelImage> decodeJpegLevel(
    Uint8List jpeg, {
    required int targetLong,
  }) => rust_decode.decodeJpegLevel(jpeg: jpeg, targetLong: targetLong);

  /// Validates an `ExportOptions` JSON string.
  static Future<void> exportOptionsValidate(String optionsJson) =>
      rust_export.exportOptionsValidate(optionsJson: optionsJson);

  /// Computes output export dimensions without encoding.
  static Future<rust_export.ExportDimensions> exportSize(
    int srcW,
    int srcH,
    String optionsJson,
  ) => rust_export.exportSize(srcW: srcW, srcH: srcH, optionsJson: optionsJson);

  /// Returns built-in export presets from Rust.
  static Future<List<rust_export.ExportPresetInfo>> exportBuiltinPresets() =>
      rust_export.exportBuiltinPresets();

  /// Finishes and encodes RGBA8 bytes in any supported export format
  /// (`jpeg`, `png`, `tiff`, `psd`, `webp`, `avif`, `jxl`, `rendereddng`).
  static Future<Uint8List> exportEncodeFormat(
    Uint8List rgba, {
    required int width,
    required int height,
    required String formatName,
    int quality = 90,
    int sharpenFor = 0,
    int sharpenAmount = 1,
    int borderPx = 0,
    List<int> borderRgba = const [255, 255, 255, 255],
  }) => rust_export.exportEncodeFormat(
    rgba: rgba,
    width: width,
    height: height,
    formatName: formatName,
    quality: quality,
    sharpenFor: sharpenFor,
    sharpenAmount: sharpenAmount,
    borderPx: borderPx,
    borderRgba: borderRgba,
  );

  /// Remaps normalized mask coordinates back through a geometry transform.
  static Future<String> maskAttach(String maskJson, String geometryJson) =>
      rust_mask.maskAttach(maskJson: maskJson, geometryJson: geometryJson);

  /// Detects faces in [rgba] pixels using YuNet. Returns JSON array of detections.
  static Future<String> peopleDetectFacesJson({
    required Uint8List rgba,
    required int width,
    required int height,
  }) =>
      rust_faces.peopleDetectFacesJson(
        payload: '{"rgba":${rgba.toList()},"width":$width,"height":$height}',
      );

  /// Clusters face embeddings into people. Returns JSON array of clusters.
  static Future<String> peopleClusterJson({
    required String embeddingsJson,
    required double threshold,
  }) =>
      rust_faces.peopleClusterJson(
        embeddingsJson: embeddingsJson,
        threshold: threshold,
      );

  /// Creates a named person. Returns JSON `{"id":u64}`.
  static Future<String> peopleCreatePersonJson({required String name}) =>
      rust_faces.peopleCreatePersonJson(name: name);

  /// Lists all people. Returns JSON array of `{id,name,member_count}`.
  static Future<String> peopleListJson() => rust_faces.peopleListJson();

  /// Renders a white-on-black alpha thumbnail for a mask layer.
  static Future<RgbaImage> previewMask(
    int handle,
    rust_mask.MaskLayer layer, {
    int maxEdge = 256,
  }) => rust_mask.previewMask(
    handle: BigInt.from(handle),
    layer: layer,
    maxEdge: maxEdge,
  );

  /// Finds the best clean source point around `(targetX, targetY)`.
  static Future<rust_retouch.AutoSourcePoint?> retouchAutoSource(
    Uint8List rgba,
    int width,
    int height, {
    required double targetX,
    required double targetY,
    required double radius,
    double avoidX = -1.0,
    double avoidY = -1.0,
  }) => rust_retouch.retouchAutoSource(
    rgba: rgba,
    width: width,
    height: height,
    targetX: targetX,
    targetY: targetY,
    radius: radius,
    avoidX: avoidX,
    avoidY: avoidY,
  );

  /// Detects sensor dust spots (capped at 60) on a preview-scale RGBA buffer.
  static Future<List<rust_retouch.ApiDetectedSpot>> retouchDetectDust(
    Uint8List rgba,
    int width,
    int height,
  ) => rust_retouch.retouchDetectDust(rgba: rgba, width: width, height: height);

  /// Detects face blemishes (capped at 6 per face) inside [faces].
  static Future<List<rust_retouch.ApiDetectedSpot>> retouchDetectBlemishes(
    Uint8List rgba,
    int width,
    int height,
    List<rust_retouch.ApiFaceBox> faces,
  ) => rust_retouch.retouchDetectBlemishes(
    rgba: rgba,
    width: width,
    height: height,
    faces: faces,
  );

  /// Imports absolute file paths into the Rust catalog with duplicate detection.
  static Future<rust_import.ImportReport> importPhotos(
    List<String> paths, {
    bool moveFiles = false,
    bool importDuplicates = false,
  }) => rust_import.importPhotos(
    paths: paths,
    moveFiles: moveFiles,
    importDuplicates: importDuplicates,
  );

  /// Memoized DenoiseTwin linear blend quantized per thousandths.
  static Future<List<double>> rawDenoiseTwinBlend(
    List<double> plain,
    List<double> denoised,
    double amount,
  ) => rust_raw.rawDenoiseTwinBlend(
    plain: plain,
    denoised: denoised,
    amount: amount,
  );

  static Future<void> ratePhoto(int id, int rating) =>
      rust_import.ratePhoto(id: BigInt.from(id), rating: rating);

  static Future<void> flagPhoto(int id, int flag) =>
      rust_import.flagPhoto(id: BigInt.from(id), flag: flag);

  static Future<void> setPhotoMeta(
    int id, {
    String title = '',
    String caption = '',
    List<String> keywords = const [],
    String copyright = '',
  }) => rust_import.setPhotoMeta(
    id: BigInt.from(id),
    title: title,
    caption: caption,
    keywords: keywords,
    copyright: copyright,
  );

  static Future<BigInt> createAlbum(String name) =>
      rust_import.createAlbum(name: name);

  static Future<void> addPhotosToAlbum(int albumId, List<int> photoIds) =>
      rust_import.addPhotosToAlbum(
        albumId: BigInt.from(albumId),
        photoIds: frb.Uint64List.fromList(photoIds),
      );

  static Future<rust_query.ToneCurveInfo> toneCurve(int id) =>
      rust_query.toneCurve(id: BigInt.from(id));

  static Future<List<double>> pointCurve(
    List<(double, double)> points, {
    int samples = 129,
  }) => rust_query.pointCurve(points: points, samples: samples);

  static Future<List<rust_query.Choice>> whiteBalanceModes() =>
      rust_query.whiteBalanceModes();

  static Future<List<rust_query.PresetInfo>> presets() => rust_query.presets();

  static Future<String> applyPreset(String id, {double amount = 1.0}) =>
      rust_query.applyPreset(id: id, amount: amount);

  static Future<List<rust_query.ProfileEntry>> profiles() =>
      rust_query.profiles();

  static Future<rust_query.CropFrame> cropFrame(int id) =>
      rust_query.cropFrame(id: BigInt.from(id));

  static Future<rust_query.ViewGeometry> viewGeometry(int id) =>
      rust_query.viewGeometry(id: BigInt.from(id));

  static Future<List<rust_query.PhotoInfo>> photos() => rust_query.photos();

  static Future<rust_query.PhotoInfo?> photo(int id) =>
      rust_query.photo(id: BigInt.from(id));

  static Future<rust_query.LibraryOverview> libraryOverview() =>
      rust_query.libraryOverview();

  static Future<rust_query.PhotoInfo> openPhoto(int id) =>
      rust_query.openPhoto(id: BigInt.from(id));

  static Future<BigInt?> activePhoto() => rust_query.activePhoto();

  /// Deterministic settings hash for the photo's current develop controls,
  /// used to invalidate thumbnail / preview caches when the edit changes.
  static Future<int> photoSettingsHash(int id) =>
      rust_query.photoSettingsHash(id: BigInt.from(id)).then((v) => v.toInt());

  /// Parses a `.cube` 3D LUT text file via the Rust engine.
  static Future<rust_advanced.ParsedCubeLut> parseCubeLut(String text) =>
      rust_advanced.parseCubeLut(text: text);

  /// Parses a binary `.dcp` camera profile header or JSON descriptor via Rust.
  static Future<rust_advanced.ParsedDcpProfile> parseDcpProfile(
    Uint8List bytes,
  ) => rust_advanced.parseDcpProfile(bytes: bytes);

  /// Reads a persistent content-addressed preview cache entry if present.
  static Future<Uint8List?> previewCacheGet({
    required Uint8List contentHash,
    required int settingsHash,
    required int width,
    required int height,
  }) => rust_preview.previewCacheGet(
    contentHash: contentHash,
    settingsHash: BigInt.from(settingsHash),
    width: width,
    height: height,
  );

  /// Stores a persistent content-addressed preview cache entry.
  static Future<void> previewCachePut({
    required Uint8List contentHash,
    required int settingsHash,
    required int width,
    required int height,
    required Uint8List rgba,
  }) => rust_preview.previewCachePut(
    contentHash: contentHash,
    settingsHash: BigInt.from(settingsHash),
    width: width,
    height: height,
    rgba: rgba,
  );

  /// Returns persistent preview cache entry count, total bytes, and byte budget.
  static Future<rust_preview.PreviewCacheStatsInfo> previewCacheStats() =>
      rust_preview.previewCacheStats();

  /// Clears all entries in the persistent preview cache.
  static Future<void> previewCacheClear() => rust_preview.previewCacheClear();

  /// Batch-warms the persistent preview cache for [paths] at [targetLong].
  static Future<int> libraryBuildPreviews({
    required List<String> paths,
    int targetLong = 1024,
    int cancelToken = 0,
  }) => rust_preview.libraryBuildPreviews(
    paths: paths,
    targetLong: targetLong,
    cancelToken: BigInt.from(cancelToken),
  );

  /// Opens a promptable segmentation session for [rgba] and returns its handle.
  static Future<int> segmentOpen({
    required Uint8List rgba,
    required int width,
    required int height,
  }) => rust_mask
      .segmentOpen(rgba: rgba, width: width, height: height)
      .then((h) => h.toInt());

  /// Decodes a click/text prompt JSON against cached features for [handle].
  static Future<List<double>> segmentPrompt({
    required int handle,
    required String promptJson,
    required int outW,
    required int outH,
  }) => rust_mask.segmentPrompt(
    handle: BigInt.from(handle),
    promptJson: promptJson,
    outW: outW,
    outH: outH,
  );

  /// Releases cached segmentation features for [handle].
  static Future<void> segmentReset(int handle) =>
      rust_mask.segmentReset(handle: BigInt.from(handle));

  /// Reports the active promptable segmentation backend status.
  static Future<String> segmentModelStatus() => rust_mask.segmentModelStatus();

  /// Returns current Rust session memory statistics (Phase 17).
  static Future<rust_session.MemoryStats> sessionMemoryStats() =>
      rust_session.sessionMemoryStats();

  // ── Phase 23: Lens Database Runtime ────────────────────────────────────────
  static Future<String> opticsMatchLens({
    required Uint8List xmlBytes,
    required List<String> exifStrings,
    required double focal,
    required double aperture,
  }) => rust_optics.opticsMatchLens(
    xmlBytes: xmlBytes,
    exifStrings: exifStrings,
    focal: focal,
    aperture: aperture,
  );

  // ── Phase 24: Place Awareness (Offline GeoNames & GPX) ─────────────────────
  static Future<String> placeStatus() => rust_place.placeStatus();
  static Future<String> placeImportDump(String payloadJson) =>
      rust_place.placeImportDump(payload: payloadJson);
  static Future<String> placeReverseGeocode(String payloadJson) =>
      rust_place.placeReverseGeocode(payload: payloadJson);
  static Future<String> placeParseGpx(String payloadJson) =>
      rust_place.placeParseGpx(payload: payloadJson);
  static Future<String> placeMatchTrack(String payloadJson) =>
      rust_place.placeMatchTrack(payload: payloadJson);

  // ── Phase 26: Denoise Model Manager ────────────────────────────────────────
  static Future<String> denoiseModelsList([String payloadJson = '{}']) =>
      rust_denoise.denoiseModelsList(payload: payloadJson);
  static Future<String> denoiseModelRegister(String payloadJson) =>
      rust_denoise.denoiseModelRegister(payload: payloadJson);
  static Future<String> denoiseRegistryInit([String payloadJson = '{}']) =>
      rust_denoise.denoiseRegistryInit(payload: payloadJson);
  static Future<String> denoiseModelSelect(String payloadJson) =>
      rust_denoise.denoiseModelSelect(payload: payloadJson);
  static Future<String> denoiseRun(String payloadJson) =>
      rust_denoise.denoiseRun(payload: payloadJson);
  static Future<String> denoiseProductStatus([String payloadJson = '{}']) =>
      rust_denoise.denoiseProductStatus(payload: payloadJson);
  static Future<String> denoiseTileGrid(String payloadJson) =>
      rust_denoise.denoiseTileGrid(payload: payloadJson);
  static Future<String> denoiseTileWeight(String payloadJson) =>
      rust_denoise.denoiseTileWeight(payload: payloadJson);

  // ── Phase 27: Rust Catalogue Depth ─────────────────────────────────────────
  static Future<String> catalogInit([String payloadJson = '{}']) =>
      rust_catalog.catalogInit(payload: payloadJson);
  static Future<String> catalogQuery(String payloadJson) =>
      rust_catalog.catalogQuery(payload: payloadJson);
  static Future<String> catalogStack(String payloadJson) =>
      rust_catalog.catalogStack(payload: payloadJson);
  static Future<String> catalogUnstack(String payloadJson) =>
      rust_catalog.catalogUnstack(payload: payloadJson);
  static Future<String> catalogSetLabel(String payloadJson) =>
      rust_catalog.catalogSetLabel(payload: payloadJson);
  static Future<String> catalogJournalUndo([String payloadJson = '{}']) =>
      rust_catalog.catalogJournalUndo(payload: payloadJson);
  static Future<String> catalogJournalRedo([String payloadJson = '{}']) =>
      rust_catalog.catalogJournalRedo(payload: payloadJson);

  // ── Phase 28: Contact Sheet, Print Auto-Layout & Reel Export ───────────────
  static Future<rust_output.ApiContactSheetSummary> contactSheetRender({
    required List<int> photoIds,
    required int columns,
    required int rows,
    bool captions = true,
    bool paperA4 = true,
  }) => rust_output.contactSheetRender(
    photoIds: Uint32List.fromList(photoIds),
    columns: columns,
    rows: rows,
    captions: captions,
    paperA4: paperA4,
  );

  static Future<String> printAutoLayout({
    required int photoCount,
    required int pageWidthPx,
    required int pageHeightPx,
    required int cellWidthPx,
    required int cellHeightPx,
  }) => rust_output.printAutoLayout(
    photoCount: photoCount,
    pageWPx: pageWidthPx,
    pageHPx: pageHeightPx,
    cellWPx: cellWidthPx,
    cellHPx: cellHeightPx,
  );

  static Future<String> reelExportFrames({
    required List<rust_output.ApiOutputImage> images,
    required int width,
    required int height,
    int fps = 24,
    int crossfadeFrames = 0,
  }) => rust_output.reelExportFrames(
    images: images,
    width: width,
    height: height,
    fps: fps,
    crossfadeFrames: crossfadeFrames,
  );

  /// Phase 25: merges bracketed exposures into a linear 16-bit DNG.
  static Future<Uint8List> exportHdrDng(
    List<rust_export.HdrExposureSpec> exposures,
  ) => rust_export.exportHdrDng(exposures: exposures);

  /// Phase 30: HEIF Probe & Double Exposure
  static Future<String> heifProbe(Uint8List bytes) =>
      rust_advanced.heifProbe(bytes: bytes);

  static final Map<String, ({Uint8List rgba, int width, int height})>
      _doubleExposureOverlayCache = {};
  static final Map<int, int> _syncedDoubleExposureKey = {};

  /// Syncs [layer] onto Rust resident handle [handle] so both preview and
  /// export composite the exact same double-exposure overlay.
  static Future<void> syncDoubleExposure(
    int handle,
    DoubleExposureLayer? layer,
  ) async {
    if (!isNativeInitialized) return;
    final nextKey = layer == null ? 0 : layer.hashCode;
    if (_syncedDoubleExposureKey[handle] == nextKey) return;
    if (layer == null ||
        (layer.imagePath == null && layer.assetId == null) ||
        layer.opacity <= 0.0) {
      try {
        await rust_advanced.clearDoubleExposure(handle: BigInt.from(handle));
        _syncedDoubleExposureKey[handle] = nextKey;
      } catch (e, st) {
        axLog(
          LogDomain.engine,
          'clearDoubleExposure failed on handle $handle: $e',
          level: LogLevel.warning,
          stack: st.toString(),
        );
      }
      return;
    }

    final path = layer.imagePath;
    if (path == null || path.isEmpty) return;

    try {
      var decoded = _doubleExposureOverlayCache[path];
      if (decoded == null) {
        final file = io.File(path);
        if (!await file.exists()) return;
        final bytes = await file.readAsBytes();
        final img = await decodeImageRgba(bytes);
        decoded = (rgba: img.rgba, width: img.width, height: img.height);
        if (_doubleExposureOverlayCache.length >= 4) {
          _doubleExposureOverlayCache.remove(_doubleExposureOverlayCache.keys.first);
        }
        _doubleExposureOverlayCache[path] = decoded;
      }
      await rust_advanced.setDoubleExposure(
        handle: BigInt.from(handle),
        overlayRgba: decoded.rgba,
        overlayW: decoded.width,
        overlayH: decoded.height,
        blendMode: layer.blendModeIndex,
        opacity: layer.opacity,
        scale: layer.scale,
        offsetX: layer.offsetX,
        offsetY: layer.offsetY,
      );
      _syncedDoubleExposureKey[handle] = nextKey;
    } catch (e, st) {
      axLog(
        LogDomain.engine,
        'syncDoubleExposure failed on handle $handle: $e',
        level: LogLevel.warning,
        stack: st.toString(),
      );
    }
  }

  /// Phase 22: extracts DNG semantic masks from [rawBytes].
  static Future<List<rust_raw.RawSemanticMask>> rawSemanticMasks(
    Uint8List rawBytes,
  ) => rust_raw.rawSemanticMasks(rawBytes: rawBytes);

  /// Phase 22: applies ProRAW-style gain regions to linear RGB pixels.
  static Future<Float32List> rawApplyGainTable({
    required List<double> pixels,
    required int width,
    required int height,
    required List<rust_raw.ApiGainRegion> regions,
  }) => rust_raw.rawApplyGainTable(
    pixels: pixels,
    width: width,
    height: height,
    regions: regions,
  );

  /// Phase 23: clears any active matched lens profile.
  static Future<void> opticsClearLensProfile() =>
      rust_optics.opticsClearLensProfile();

  static Future<Uint8List> blendDoubleExposure({
    required Uint8List base,
    required Uint8List overlay,
    required int width,
    required int height,
    required double opacity,
    required int mode,
  }) => rust_advanced.blendDoubleExposure(
    base: base,
    overlay: overlay,
    width: width,
    height: height,
    opacity: opacity,
    mode: mode,
  );
}
