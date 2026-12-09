import 'dart:convert';

import '../engine/engine.dart';
import '../src/rust/api/export.dart' as rust_export;

enum ExportFormatKind {
  jpeg,
  png,
  tiff,
  psd,
  webp,
  avif,
  jxl,
  original,
  dng,
  renderedDng,
}

enum ResizeMode {
  longEdge,
  shortEdge,
  width,
  height,
  widthHeight,
  dimensions,
  megapixels,
  percent,
}

enum MetadataPolicy {
  all,
  allExceptCamera,
  copyright,
  none,
}

enum SharpenFor {
  none,
  screen,
  matte,
  glossy,
}

enum SharpenAmount {
  low,
  standard,
  high,
}

class ExportResizeSpec {
  const ExportResizeSpec({
    this.mode = ResizeMode.longEdge,
    this.value = 2048.0,
    this.height = 2048,
    this.dontEnlarge = true,
  });

  factory ExportResizeSpec.fromJson(Map<String, dynamic> json) {
    final modeStr = (json['mode'] as String?) ?? 'longEdge';
    final mode = ResizeMode.values.firstWhere(
      (m) => m.name == modeStr,
      orElse: () => throw FormatException('Unknown resize mode: $modeStr'),
    );
    return ExportResizeSpec(
      mode: mode,
      value: (json['value'] as num?)?.toDouble() ?? 2048.0,
      height: (json['height'] as num?)?.toInt() ?? 2048,
      dontEnlarge: (json['dontEnlarge'] as bool?) ?? true,
    );
  }

  final ResizeMode mode;
  final double value;
  final int height;
  final bool dontEnlarge;

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'value': value,
    'height': height,
    'dontEnlarge': dontEnlarge,
  };
}

class ExportOptionsModel {
  const ExportOptionsModel({
    this.format = ExportFormatKind.jpeg,
    this.quality = 90,
    this.resize = const ExportResizeSpec(),
    this.ppi = 300,
    this.limitKb,
    this.sharpen = SharpenFor.none,
    this.sharpenAmount = SharpenAmount.standard,
    this.metadata = MetadataPolicy.all,
    this.removeLocation = false,
    this.watermark = false,
    this.border = 0,
  });

  factory ExportOptionsModel.fromJson(Map<String, dynamic> json) {
    for (final key in json.keys) {
      if (!knownKeys.contains(key)) {
        throw FormatException('Unknown export option: $key');
      }
    }
    final formatStr = (json['format'] as String?) ?? 'jpeg';
    final format = ExportFormatKind.values.firstWhere(
      (f) => f.name == formatStr,
      orElse: () => throw FormatException('Unknown export format: $formatStr'),
    );
    final sharpenStr = (json['sharpen'] as String?) ?? 'none';
    final sharpen = SharpenFor.values.firstWhere(
      (s) => s.name == sharpenStr,
      orElse: () => throw FormatException('Unknown sharpen mode: $sharpenStr'),
    );
    final sharpenAmountStr = (json['sharpenAmount'] as String?) ?? 'standard';
    final sharpenAmount = SharpenAmount.values.firstWhere(
      (a) => a.name == sharpenAmountStr,
      orElse: () =>
          throw FormatException('Unknown sharpen amount: $sharpenAmountStr'),
    );
    final metaStr = (json['metadata'] as String?) ?? 'all';
    final metadata = MetadataPolicy.values.firstWhere(
      (m) => m.name == metaStr,
      orElse: () => throw FormatException('Unknown metadata policy: $metaStr'),
    );
    return ExportOptionsModel(
      format: format,
      quality: (json['quality'] as num?)?.toInt() ?? 90,
      resize: json['resize'] is Map<String, dynamic>
          ? ExportResizeSpec.fromJson(json['resize'] as Map<String, dynamic>)
          : const ExportResizeSpec(),
      ppi: (json['ppi'] as num?)?.toInt() ?? 300,
      limitKb: (json['limitKb'] as num?)?.toInt(),
      sharpen: sharpen,
      sharpenAmount: sharpenAmount,
      metadata: metadata,
      removeLocation: (json['removeLocation'] as bool?) ?? false,
      watermark: (json['watermark'] as bool?) ?? false,
      border: (json['border'] as num?)?.toInt() ?? 0,
    );
  }

  final ExportFormatKind format;
  final int quality;
  final ExportResizeSpec resize;
  final int ppi;
  final int? limitKb;
  final SharpenFor sharpen;
  final SharpenAmount sharpenAmount;
  final MetadataPolicy metadata;
  final bool removeLocation;
  final bool watermark;
  final int border;

  static const Set<String> knownKeys = {
    'format',
    'quality',
    'resize',
    'ppi',
    'limitKb',
    'sharpen',
    'sharpenAmount',
    'naming',
    'startNumber',
    'destinationMode',
    'subfolder',
    'conflict',
    'metadata',
    'removeLocation',
    'colorSpace',
    'bitDepth',
    'hdr',
    'hdrTransfer',
    'jxlLossless',
    'jxlEffort',
    'jxlProgressive',
    'watermark',
    'border',
  };

  Map<String, dynamic> toJson() => {
    'format': format.name,
    'quality': quality,
    'resize': resize.toJson(),
    'ppi': ppi,
    if (limitKb != null) 'limitKb': limitKb,
    'sharpen': sharpen.name,
    'sharpenAmount': sharpenAmount.name,
    'metadata': metadata.name,
    'removeLocation': removeLocation,
    'watermark': watermark,
    'border': border,
  };
}

class ExportPreset {
  const ExportPreset({
    required this.id,
    required this.name,
    required this.options,
  });

  final String id;
  final String name;
  final ExportOptionsModel options;

  static List<ExportPreset> builtinPresets() => const [
    ExportPreset(
      id: 'jpeg_small',
      name: 'JPEG Small (Web)',
      options: ExportOptionsModel(
        quality: 82,
        resize: ExportResizeSpec(value: 1600),
        sharpen: SharpenFor.screen,
      ),
    ),
    ExportPreset(
      id: 'jpeg_large',
      name: 'JPEG Large',
      options: ExportOptionsModel(
        quality: 92,
        resize: ExportResizeSpec(mode: ResizeMode.percent, value: 100),
      ),
    ),
    ExportPreset(
      id: 'original_settings',
      name: 'Original + Settings',
      options: ExportOptionsModel(format: ExportFormatKind.original),
    ),
    ExportPreset(
      id: 'dng',
      name: 'DNG',
      options: ExportOptionsModel(format: ExportFormatKind.dng),
    ),
    ExportPreset(
      id: 'instagram_feed',
      name: 'Instagram Feed',
      options: ExportOptionsModel(
        quality: 88,
        resize: ExportResizeSpec(
          mode: ResizeMode.width,
          value: 1080,
          height: 1350,
        ),
        sharpen: SharpenFor.screen,
      ),
    ),
    ExportPreset(
      id: 'instagram_story',
      name: 'Instagram Story',
      options: ExportOptionsModel(
        quality: 88,
        resize: ExportResizeSpec(
          mode: ResizeMode.dimensions,
          value: 1080,
          height: 1920,
        ),
        sharpen: SharpenFor.screen,
      ),
    ),
    ExportPreset(
      id: 'web_portfolio',
      name: 'Web / Portfolio',
      options: ExportOptionsModel(
        quality: 85,
        resize: ExportResizeSpec(value: 2048),
        sharpen: SharpenFor.screen,
        sharpenAmount: SharpenAmount.low,
      ),
    ),
      ExportPreset(
        id: 'full_res_master',
        name: 'Full Resolution Master',
        options: ExportOptionsModel(
          format: ExportFormatKind.tiff,
          quality: 100,
          resize: ExportResizeSpec(mode: ResizeMode.percent, value: 100),
        ),
      ),
    ];

  /// Validates [options] against the Rust `ExportOptions` schema.
  static Future<void> validateWithEngine(ExportOptionsModel options) =>
      AxEngine.exportOptionsValidate(jsonEncode(options.toJson()));

  /// Computes output dimensions via Rust without encoding.
  static Future<rust_export.ExportDimensions> estimateOutputSize(
    int srcW,
    int srcH,
    ExportOptionsModel options,
  ) =>
      AxEngine.exportSize(srcW, srcH, jsonEncode(options.toJson()));

  /// Fetches built-in presets directly from the Rust engine.
  static Future<List<rust_export.ExportPresetInfo>> fetchBuiltinPresets() =>
      AxEngine.exportBuiltinPresets();
}
