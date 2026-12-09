import 'package:aperturex/engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AxEngine exposes point colour and camera calibration APIs', () {
    expect(AxEngine.applyPointColors, isNotNull);
    expect(AxEngine.applyCameraCalibration, isNotNull);
  });
}
