import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/features/presets/preset_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PresetCatalog exposes a non-empty catalogue for the preset browser', () {
    expect(PresetCatalog.allPresets, isNotEmpty);
  });

  test('AxEngine exposes query and preset APIs', () {
    expect(AxEngine.cropFrame, isNotNull);
    expect(AxEngine.viewGeometry, isNotNull);
    expect(AxEngine.libraryOverview, isNotNull);
    expect(AxEngine.applyPreset, isNotNull);
  });
}
