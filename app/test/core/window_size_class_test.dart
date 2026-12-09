import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:aperturex/core/theme/window_size_class.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('deviceFormFactorOf classifies phone, tablet, desktop, and foldable', () {
    expect(
      classifyFormFactor(const Size(390, 844), const []),
      DeviceFormFactor.phonePortrait,
    );
    expect(
      classifyFormFactor(const Size(844, 390), const []),
      DeviceFormFactor.phoneLandscape,
    );
    expect(
      classifyFormFactor(const Size(1024, 768), const []),
      DeviceFormFactor.tablet,
    );
    expect(
      classifyFormFactor(const Size(1440, 900), const []),
      DeviceFormFactor.desktop,
    );
    const hinge = DisplayFeature(
      bounds: Rect.fromLTWH(390, 0, 20, 844),
      type: DisplayFeatureType.hinge,
      state: DisplayFeatureState.postureFlat,
    );
    expect(
      classifyFormFactor(const Size(800, 844), const [hinge]),
      DeviceFormFactor.foldableSplit,
    );
    expect(verticalHingeBounds(const [hinge]), hinge.bounds);
  });
}
