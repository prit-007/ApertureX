import 'dart:ui' show Offset;
import 'package:flutter/foundation.dart' show listEquals;

/// Retouch repair mode: heal (Poisson gradient blending), clone (direct copy),
/// skinSmooth (frequency separation surface softening), eyeBrighten, teethWhiten,
/// remove (auto-source Poisson heal), and fill (content-aware PatchMatch / LaMa).
enum RetouchMode {
  heal,
  clone,
  skinSmooth,
  eyeBrighten,
  teethWhiten,
  remove,
  fill,
}

/// A single retouch patch or freehand polyline stroke for blemish removal / healing.
///
/// Non-destructive, parametric, normalized `[0..1]` coordinates.
class RetouchPatch {
  const RetouchPatch({
    required this.targetX,
    required this.targetY,
    required this.sourceX,
    required this.sourceY,
    this.radius = 0.05,
    this.feather = 0.5,
    this.opacity = 1.0,
    this.mode = RetouchMode.heal,
    this.points = const <Offset>[],
  });

  factory RetouchPatch.fromJson(Map<String, Object?> json) {
    double d(String k, [double def = 0]) => (json[k] as num?)?.toDouble() ?? def;
    final modeIdx = (json['mode'] as num?)?.toInt() ?? 0;
    final rawPts = json['points'] as List?;
    final pts = rawPts == null
        ? const <Offset>[]
        : <Offset>[
            for (final item in rawPts)
              if (item is List && item.length >= 2)
                Offset(
                  (item[0] as num).toDouble(),
                  (item[1] as num).toDouble(),
                ),
          ];
    return RetouchPatch(
      targetX: d('targetX'),
      targetY: d('targetY'),
      sourceX: d('sourceX'),
      sourceY: d('sourceY'),
      radius: d('radius', 0.05),
      feather: d('feather', 0.5),
      opacity: d('opacity', 1.0),
      mode: RetouchMode.values[modeIdx.clamp(0, RetouchMode.values.length - 1)],
      points: pts,
    );
  }

  /// Target center X `0..1` (the blemish to remove).
  final double targetX;

  /// Target center Y `0..1`.
  final double targetY;

  /// Source center X `0..1` (the clean area to sample texture from).
  final double sourceX;

  /// Source center Y `0..1`.
  final double sourceY;

  /// Normalized radius `0.005..0.5` relative to min(width, height).
  final double radius;

  /// Edge softness falloff `0..1`.
  final double feather;

  /// Patch opacity `0..1`.
  final double opacity;

  /// Repair mode (`heal`, `clone`, `remove`, `fill`, etc.).
  final RetouchMode mode;

  /// Optional normalized polyline stroke vertices (`[0..1]`). When empty,
  /// `(targetX, targetY)` is evaluated as a single circular spot.
  final List<Offset> points;

  RetouchPatch copyWith({
    double? targetX,
    double? targetY,
    double? sourceX,
    double? sourceY,
    double? radius,
    double? feather,
    double? opacity,
    RetouchMode? mode,
    List<Offset>? points,
  }) => RetouchPatch(
    targetX: targetX ?? this.targetX,
    targetY: targetY ?? this.targetY,
    sourceX: sourceX ?? this.sourceX,
    sourceY: sourceY ?? this.sourceY,
    radius: radius ?? this.radius,
    feather: feather ?? this.feather,
    opacity: opacity ?? this.opacity,
    mode: mode ?? this.mode,
    points: points ?? this.points,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'targetX': targetX,
    'targetY': targetY,
    'sourceX': sourceX,
    'sourceY': sourceY,
    'radius': radius,
    'feather': feather,
    'opacity': opacity,
    'mode': mode.index,
    if (points.isNotEmpty)
      'points': [
        for (final pt in points) [pt.dx, pt.dy],
      ],
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RetouchPatch &&
          other.targetX == targetX &&
          other.targetY == targetY &&
          other.sourceX == sourceX &&
          other.sourceY == sourceY &&
          other.radius == radius &&
          other.feather == feather &&
          other.opacity == opacity &&
          other.mode == mode &&
          listEquals(other.points, points);

  @override
  int get hashCode => Object.hash(
    targetX,
    targetY,
    sourceX,
    sourceY,
    radius,
    feather,
    opacity,
    mode,
    Object.hashAll(points),
  );
}
