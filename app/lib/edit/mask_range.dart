import 'package:flutter/foundation.dart';

/// Luminance range mask parameters (`[lo, hi]` in `0..1`, `feather` in `0..0.5`).
@immutable
class LuminanceRangeMask {
  const LuminanceRangeMask({
    this.lo = 0.25,
    this.hi = 0.75,
    this.feather = 0.1,
  });

  factory LuminanceRangeMask.fromJson(Map<String, dynamic> json) =>
      LuminanceRangeMask(
        lo: (json['lo'] as num?)?.toDouble() ?? 0.25,
        hi: (json['hi'] as num?)?.toDouble() ?? 0.75,
        feather: (json['feather'] as num?)?.toDouble() ?? 0.1,
      );

  final double lo;
  final double hi;
  final double feather;

  LuminanceRangeMask copyWith({double? lo, double? hi, double? feather}) =>
      LuminanceRangeMask(
        lo: (lo ?? this.lo).clamp(0.0, 1.0),
        hi: (hi ?? this.hi).clamp(0.0, 1.0),
        feather: (feather ?? this.feather).clamp(0.0, 0.5),
      );

  List<double> toMaskParams() => [lo, hi, feather];

  Map<String, dynamic> toJson() => {
    'kind': 'luminanceRange',
    'lo': lo,
    'hi': hi,
    'feather': feather,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LuminanceRangeMask &&
          other.lo == lo &&
          other.hi == hi &&
          other.feather == feather;

  @override
  int get hashCode => Object.hash(lo, hi, feather);
}

/// Depth range mask parameters (`[min, max]` in `0..1`, `feather`, `useDepthMap`).
@immutable
class DepthRangeMask {
  const DepthRangeMask({
    this.min = 0.2,
    this.max = 0.6,
    this.feather = 0.08,
    this.useDepthMap = true,
  });

  factory DepthRangeMask.fromJson(Map<String, dynamic> json) => DepthRangeMask(
    min: (json['min'] as num?)?.toDouble() ?? 0.2,
    max: (json['max'] as num?)?.toDouble() ?? 0.6,
    feather: (json['feather'] as num?)?.toDouble() ?? 0.08,
    useDepthMap: (json['useDepthMap'] as bool?) ?? true,
  );

  final double min;
  final double max;
  final double feather;
  final bool useDepthMap;

  DepthRangeMask copyWith({
    double? min,
    double? max,
    double? feather,
    bool? useDepthMap,
  }) => DepthRangeMask(
    min: (min ?? this.min).clamp(0.0, 1.0),
    max: (max ?? this.max).clamp(0.0, 1.0),
    feather: (feather ?? this.feather).clamp(0.0, 0.5),
    useDepthMap: useDepthMap ?? this.useDepthMap,
  );

  List<double> toMaskParams() => [min, max, feather];

  Map<String, dynamic> toJson() => {
    'kind': 'depthRange',
    'min': min,
    'max': max,
    'feather': feather,
    'useDepthMap': useDepthMap,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DepthRangeMask &&
          other.min == min &&
          other.max == max &&
          other.feather == feather &&
          other.useDepthMap == useDepthMap;

  @override
  int get hashCode => Object.hash(min, max, feather, useDepthMap);
}
