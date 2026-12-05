import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/query_models.dart';

void main() {
  test('pointCurve returns sampled parametric curve', () {
    final samples = evaluatePointCurve(
      const [(0.0, 0.0), (0.5, 0.6), (1.0, 1.0)],
      curveSamples,
    );
    expect(samples.length, curveSamples);
    expect(samples.first, closeTo(0.0, 1e-6));
    expect(samples.last, closeTo(1.0, 1e-6));
    expect(samples[curveSamples ~/ 2], closeTo(0.6, 1e-2));
    for (final v in samples) {
      expect(v, inInclusiveRange(0.0, 1.0));
    }
  });
}
