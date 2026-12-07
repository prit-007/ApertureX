import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aperturex/color/grade_spec.dart';
import 'package:aperturex/engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/rust_engine.dart';

double _sampleLut(Uint8List atlas, int size, int ch, double r, double g, double b) {
  final ri = (r.clamp(0.0, 1.0) * (size - 1));
  final gi = (g.clamp(0.0, 1.0) * (size - 1));
  final bi = (b.clamp(0.0, 1.0) * (size - 1));
  final r0 = ri.floor().clamp(0, size - 2);
  final g0 = gi.floor().clamp(0, size - 2);
  final b0 = bi.floor().clamp(0, size - 2);
  final rf = ri - r0;
  final gf = gi - g0;
  final bf = bi - b0;

  double at(int rr, int gg, int bb) {
    final idx = (gg * (size * size) + (bb * size + rr)) * 4 + ch;
    return atlas[idx] / 255.0;
  }

  final c00 = at(r0, g0, b0) * (1 - rf) + at(r0 + 1, g0, b0) * rf;
  final c10 = at(r0, g0 + 1, b0) * (1 - rf) + at(r0 + 1, g0 + 1, b0) * rf;
  final c01 = at(r0, g0, b0 + 1) * (1 - rf) + at(r0 + 1, g0, b0 + 1) * rf;
  final c11 = at(r0, g0 + 1, b0 + 1) * (1 - rf) + at(r0 + 1, g0 + 1, b0 + 1) * rf;
  final c0 = c00 * (1 - gf) + c10 * gf;
  final c1 = c01 * (1 - gf) + c11 * gf;
  return c0 * (1 - bf) + c1 * bf;
}

void main() {
  setUpAll(initRustEngine);

  test(
    'baked 3D LUT trilinear sample matches CPU gradeRgba within tolerance',
    () async {
      const size = 33;
      const spec = GradeSpec(exposure: 0.35, contrast: 0.25, saturation: 0.20);
      final lutData = await AxEngine.bakeLut3d(spec, size: size);
      final atlas = lutData.rgba;

      final testPixels = Uint8List.fromList([
        64, 96, 128, 255,
        180, 120, 90, 255,
        220, 220, 220, 255,
      ]);
      final cpu = await AxEngine.gradeRgba(testPixels, spec);

      var maxDiff = 0.0;
      for (var p = 0; p < 3; p++) {
        final r = testPixels[p * 4] / 255.0;
        final g = testPixels[p * 4 + 1] / 255.0;
        final b = testPixels[p * 4 + 2] / 255.0;
        for (var ch = 0; ch < 3; ch++) {
          final lutVal = _sampleLut(atlas, size, ch, r, g, b) * 255.0;
          final cpuVal = cpu[p * 4 + ch].toDouble();
          maxDiff = math.max(maxDiff, (lutVal - cpuVal).abs());
        }
      }
      expect(maxDiff, lessThanOrEqualTo(4.0));
    },
    skip: rustEngineSkipReason,
  );
}
