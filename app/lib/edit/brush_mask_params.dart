/// Parameter layouts for the Rust brush masks.
///
/// The Rust engine reads two different layouts:
///
///  * regular brush (`MASK_BRUSH`):   `[radius, feather, count, x, y, pressure, …]`
///  * auto brush (`MASK_AUTO_BRUSH`): `[radius, feather, tolerance, r, g, b, count, x, y, pressure, …]`
///
/// The auto brush only keeps the strokes whose colour matches the colour
/// sampled under the first point, so it needs the tolerance and the sampled
/// RGB in its header. Every Dart writer must use these helpers instead of
/// hard-coded indices — mixing the two layouts silently produces a mask that
/// covers the whole image (or nothing at all).
class BrushMaskLayout {
  const BrushMaskLayout._(this.settingsLength, this.countIndex, this.pointsIndex);

  /// Header + point layout of the plain brush mask.
  static const BrushMaskLayout regular = BrushMaskLayout._(2, 2, 3);

  /// Header + point layout of the auto (colour-aware) brush mask.
  static const BrushMaskLayout auto = BrushMaskLayout._(6, 6, 7);

  /// Number of header values before the point count.
  final int settingsLength;

  /// Index of the point count inside the parameter list.
  final int countIndex;

  /// Index of the first stroke point inside the parameter list.
  final int pointsIndex;

  /// The layout used by a brush mask.
  static BrushMaskLayout forAuto(bool auto) =>
      auto ? BrushMaskLayout.auto : BrushMaskLayout.regular;
}

/// The default colour tolerance of the auto brush (normalised RGB distance).
const double defaultAutoBrushTolerance = 0.18;

/// Builds an empty brush parameter list for [layout].
List<double> emptyBrushParams({
  required BrushMaskLayout layout,
  required double radius,
  required double feather,
  double tolerance = defaultAutoBrushTolerance,
  List<double> sampleRgb = const <double>[-1, -1, -1],
}) {
  if (layout == BrushMaskLayout.auto) {
    return <double>[
      radius,
      feather,
      tolerance,
      sampleRgb.isNotEmpty ? sampleRgb[0] : -1,
      sampleRgb.length > 1 ? sampleRgb[1] : -1,
      sampleRgb.length > 2 ? sampleRgb[2] : -1,
      0,
    ];
  }
  return <double>[radius, feather, 0];
}

/// The number of stroke points stored in [params].
int brushPointCountOf(List<double> params, {required BrushMaskLayout layout}) {
  if (params.length <= layout.countIndex) return 0;
  final count = params[layout.countIndex].toInt();
  return count < 0 ? 0 : count;
}

/// The stroke points stored in [params] as `x, y, pressure` triples.
List<double> brushStrokePoints(
  List<double> params, {
  required BrushMaskLayout layout,
}) {
  final count = brushPointCountOf(params, layout: layout);
  if (count == 0 || params.length < layout.pointsIndex + count * 3) {
    return const <double>[];
  }
  return params.sublist(layout.pointsIndex, layout.pointsIndex + count * 3);
}

/// Appends a stroke ([points] as `x, y, pressure` triples) to [existing].
///
/// The header (radius, feather and — for the auto brush — tolerance and the
/// sampled colour) is preserved; a second stroke is separated from the first
/// by a break sentinel so the engine does not interpolate across it.
List<double> appendBrushStroke({
  required List<double> existing,
  required List<double> points,
  required BrushMaskLayout layout,
  double fallbackRadius = 0.06,
  double fallbackFeather = 0.25,
}) {
  final settings = existing.length >= layout.settingsLength
      ? existing.sublist(0, layout.settingsLength)
      : _fallbackSettings(layout, fallbackRadius, fallbackFeather);
  final oldCount = brushPointCountOf(existing, layout: layout);
  final oldPoints = brushStrokePoints(existing, layout: layout);
  final added = points.length ~/ 3;
  final newCount = oldCount > 0 ? oldCount + 1 + added : added;
  return <double>[
    ...settings,
    newCount.toDouble(),
    if (oldCount > 0) ...[...oldPoints, -1.0, -1.0, -1.0],
    ...points,
  ];
}

/// Removes the stroke points within [eraseRadius] of (`nx`, `ny`).
List<double> eraseBrushStroke(
  List<double> params, {
  required double nx,
  required double ny,
  required double eraseRadius,
  required BrushMaskLayout layout,
}) {
  final count = brushPointCountOf(params, layout: layout);
  if (count == 0) return params;
  final points = brushStrokePoints(params, layout: layout);
  if (points.isEmpty) return params;

  final remaining = <double>[];
  final rSq = eraseRadius * eraseRadius;
  var lastErased = false;
  for (var i = 0; i < points.length; i += 3) {
    final px = points[i];
    final py = points[i + 1];
    final pr = points[i + 2];
    if (px < 0) {
      if (remaining.isNotEmpty && remaining[remaining.length - 3] >= 0) {
        remaining.addAll([-1.0, -1.0, -1.0]);
      }
      lastErased = false;
      continue;
    }
    final dx = px - nx;
    final dy = py - ny;
    final distSq = dx * dx + dy * dy;
    if (distSq > rSq) {
      if (lastErased && remaining.isNotEmpty && remaining[remaining.length - 3] >= 0) {
        remaining.addAll([-1.0, -1.0, -1.0]);
      }
      remaining.addAll([px, py, pr]);
      lastErased = false;
    } else {
      lastErased = true;
    }
  }
  while (remaining.length >= 3 && remaining[remaining.length - 3] < 0) {
    remaining.removeRange(remaining.length - 3, remaining.length);
  }
  final settings = params.length >= layout.settingsLength
      ? params.sublist(0, layout.settingsLength)
      : _fallbackSettings(layout, 0.06, 0.25);
  return <double>[
    ...settings,
    (remaining.length ~/ 3).toDouble(),
    ...remaining,
  ];
}

/// Converts a brush parameter list from one layout to the other, keeping the
/// stroke points.
///
/// Used when the user toggles the auto mask: the regular brush and the auto
/// brush share the point list but not the header.
List<double> convertBrushLayout(
  List<double> params, {
  required BrushMaskLayout target,
  double tolerance = defaultAutoBrushTolerance,
  List<double> sampleRgb = const <double>[-1, -1, -1],
}) {
  final source = target == BrushMaskLayout.auto
      ? BrushMaskLayout.regular
      : BrushMaskLayout.auto;
  final radius = params.isNotEmpty ? params[0] : 0.06;
  final feather = params.length > 1 ? params[1] : 0.25;
  final points = brushStrokePoints(params, layout: source);
  final settings = emptyBrushParams(
    layout: target,
    radius: radius,
    feather: feather,
    tolerance: tolerance,
    sampleRgb: sampleRgb,
  );
  return <double>[
    ...settings.take(target.settingsLength),
    (points.length ~/ 3).toDouble(),
    ...points,
  ];
}

List<double> _fallbackSettings(
  BrushMaskLayout layout,
  double radius,
  double feather,
) {
  if (layout == BrushMaskLayout.auto) {
    return <double>[radius, feather, defaultAutoBrushTolerance, -1, -1, -1];
  }
  return <double>[radius, feather];
}
