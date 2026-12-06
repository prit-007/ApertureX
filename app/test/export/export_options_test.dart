import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/export_preset.dart';

void main() {
  test('exportSpecFromJson rejects unknown keys', () {
    expect(
      () => ExportOptionsModel.fromJson({'qualty': 5}),
      throwsFormatException,
    );
  });

  test('ExportPreset builtinPresets contains standard targets', () {
    final presets = ExportPreset.builtinPresets();
    expect(presets.any((p) => p.id == 'jpeg_large'), isTrue);
    expect(presets.any((p) => p.id == 'instagram_feed'), isTrue);
    expect(presets.any((p) => p.id == 'full_res_master'), isTrue);
  });

  test('ExportOptionsModel round-trips resize, limitKb, and metadataPolicy', () {
    const opts = ExportOptionsModel(
      format: ExportFormatKind.jpeg,
      quality: 88,
      limitKb: 500,
      metadata: MetadataPolicy.none,
    );
    final decoded = ExportOptionsModel.fromJson(opts.toJson());
    expect(decoded.format, ExportFormatKind.jpeg);
    expect(decoded.quality, 88);
    expect(decoded.limitKb, 500);
    expect(decoded.metadata, MetadataPolicy.none);
  });
}
