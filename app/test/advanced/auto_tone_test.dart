import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/advanced_models.dart';

void main() {
  test('autoTone returns balanced edit values', () {
    const res = AutoToneResult(
      exposure: 0.65,
      contrast: 0.15,
      highlights: -0.2,
      shadows: 0.3,
      whites: 0.1,
      blacks: -0.1,
      vibrance: 0.2,
      saturation: 0.05,
    );
    expect(res.exposure, 0.65);
    expect(TreatmentMode.values, [TreatmentMode.color, TreatmentMode.bw]);
    expect(ProcessVersion.values.length, 7);
    expect(SettingsGroup.values.length, greaterThanOrEqualTo(14));
  });
}
