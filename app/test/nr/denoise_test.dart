import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/denoise_twin.dart';

void main() {
  test('denoiseTwin blends plain and denoised', () {
    final base = [0.2, 0.4, 0.6];
    final denoised = [0.8, 0.6, 0.2];

    expect(blendDenoiseTwin(base, denoised, 0.0), base);
    expect(blendDenoiseTwin(base, denoised, 1.0), denoised);

    final half = blendDenoiseTwin(base, denoised, 0.5);
    expect(half[0], closeTo(0.5, 1e-6));
    expect(half[1], closeTo(0.5, 1e-6));
    expect(half[2], closeTo(0.4, 1e-6));
  });
}
