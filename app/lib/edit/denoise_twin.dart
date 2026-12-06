import 'dart:math' as math;
import 'dart:typed_data';

import '../engine/engine.dart';

/// Blends `base` and `denoised` buffers by `amount` (`0..1`).
List<double> blendDenoiseTwin(
  List<double> base,
  List<double> denoised,
  double amount,
) {
  final a = amount.clamp(0.0, 1.0);
  if (a <= 0.0) return List<double>.of(base);
  if (a >= 1.0) return List<double>.of(denoised);
  final n = math.min(base.length, denoised.length);
  return List<double>.generate(
    n,
    (i) => base[i] + (denoised[i] - base[i]) * a,
  );
}

/// Applies joint colour noise reduction via the Rust engine.
Future<Uint8List> applyJointColourNr(
  Uint8List rgba, {
  required int width,
  required int height,
  double strength = 0.5,
  double sigma = 1.5,
  double tolerance = 0.08,
}) =>
    AxEngine.spatialApplyJointNr(
      rgba,
      width: width,
      height: height,
      strength: strength,
      sigma: sigma,
      tolerance: tolerance,
    );
