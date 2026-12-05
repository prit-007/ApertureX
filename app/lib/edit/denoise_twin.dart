import 'dart:math' as math;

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
