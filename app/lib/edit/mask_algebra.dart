import 'dart:math' as math;

/// Semantic segmentation matte kinds matching Rust `MatteKind::code()`.
enum MatteKind {
  sky(0),
  person(1),
  skin(2),
  hair(3),
  teeth(4),
  glasses(5);

  const MatteKind(this.code);
  final int code;

  static MatteKind? fromCode(int code) {
    for (final kind in MatteKind.values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// Mask overlay visualization modes mirroring LightCraft's `MaskOverlay`.
enum MaskOverlayView {
  color,
  colorOnBw,
  imageOnBw,
  imageOnBlack,
  imageOnWhite,
  whiteOnBlack,
}

/// Mask algebra Add: `max(a, c)` element-wise.
List<double> joinAdd(List<double> a, List<double> c) {
  final n = math.min(a.length, c.length);
  return List<double>.generate(n, (i) => math.max(a[i], c[i]).clamp(0.0, 1.0));
}

/// Mask algebra Subtract: `a * (1 - c)` element-wise.
List<double> joinSubtract(List<double> a, List<double> c) {
  final n = math.min(a.length, c.length);
  return List<double>.generate(
    n,
    (i) => (a[i] * (1.0 - c[i])).clamp(0.0, 1.0),
  );
}

/// Mask algebra Intersect: `a * c` element-wise.
List<double> joinIntersect(List<double> a, List<double> c) {
  final n = math.min(a.length, c.length);
  return List<double>.generate(n, (i) => (a[i] * c[i]).clamp(0.0, 1.0));
}
