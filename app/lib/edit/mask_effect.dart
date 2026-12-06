/// The local adjustments a mask effect carries (Phase 12).
///
/// The field set mirrors the Rust `LocalAdjustments` struct so an effect can
/// round-trip through the engine's `.lceffect` JSON unchanged.
class MaskEffectAdjust {
  const MaskEffectAdjust({
    this.exposure = 0,
    this.contrast = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.whites = 0,
    this.blacks = 0,
    this.temperature = 0,
    this.tint = 0,
    this.saturation = 0,
    this.vibrance = 0,
    this.clarity = 0,
    this.texture = 0,
    this.dehaze = 0,
    this.sharpness = 0,
    this.noise = 0,
    this.moire = 0,
    this.defringe = 0,
    this.hue = 0,
    this.amount = 1,
  });

  factory MaskEffectAdjust.fromJson(Map<String, Object?> json) {
    double d(String key, double fallback) =>
        (json[key] as num?)?.toDouble() ?? fallback;
    return MaskEffectAdjust(
      exposure: d('exposure', 0),
      contrast: d('contrast', 0),
      highlights: d('highlights', 0),
      shadows: d('shadows', 0),
      whites: d('whites', 0),
      blacks: d('blacks', 0),
      temperature: d('temperature', 0),
      tint: d('tint', 0),
      saturation: d('saturation', 0),
      vibrance: d('vibrance', 0),
      clarity: d('clarity', 0),
      texture: d('texture', 0),
      dehaze: d('dehaze', 0),
      sharpness: d('sharpness', 0),
      noise: d('noise', 0),
      moire: d('moire', 0),
      defringe: d('defringe', 0),
      hue: d('hue', 0),
      amount: d('amount', 1),
    );
  }

  final double exposure;
  final double contrast;
  final double highlights;
  final double shadows;
  final double whites;
  final double blacks;
  final double temperature;
  final double tint;
  final double saturation;
  final double vibrance;
  final double clarity;
  final double texture;
  final double dehaze;
  final double sharpness;
  final double noise;
  final double moire;
  final double defringe;
  final double hue;
  final double amount;

  /// The adjustments as the flat map the engine expects.
  Map<String, double> toMap() => <String, double>{
    'exposure': exposure,
    'contrast': contrast,
    'highlights': highlights,
    'shadows': shadows,
    'whites': whites,
    'blacks': blacks,
    'temperature': temperature,
    'tint': tint,
    'saturation': saturation,
    'vibrance': vibrance,
    'clarity': clarity,
    'texture': texture,
    'dehaze': dehaze,
    'sharpness': sharpness,
    'noise': noise,
    'moire': moire,
    'defringe': defringe,
    'hue': hue,
    'amount': amount,
  };

  Map<String, Object?> toJson() => toMap();

  @override
  bool operator ==(Object other) =>
      other is MaskEffectAdjust && _valuesEqual(other.toMap(), toMap());

  @override
  int get hashCode => Object.hashAll(toMap().values.toList());

  static bool _valuesEqual(Map<String, double> a, Map<String, double> b) {
    for (final key in a.keys) {
      if ((a[key]! - (b[key] ?? 0)).abs() > 1e-9) return false;
    }
    return true;
  }
}

/// The brush settings an effect can carry (Phase 12).
class BrushSettings {
  const BrushSettings({
    this.size = 0.05,
    this.feather = 50.0,
    this.flow = 100.0,
    this.density = 100.0,
    this.autoMask = false,
  });

  factory BrushSettings.fromJson(Map<String, Object?> json) => BrushSettings(
    size: (json['size'] as num?)?.toDouble() ?? 0.05,
    feather: (json['feather'] as num?)?.toDouble() ?? 50.0,
    flow: (json['flow'] as num?)?.toDouble() ?? 100.0,
    density: (json['density'] as num?)?.toDouble() ?? 100.0,
    autoMask: (json['autoMask'] as bool?) ?? false,
  );

  final double size;
  final double feather;
  final double flow;
  final double density;
  final bool autoMask;

  Map<String, Object?> toJson() => <String, Object?>{
    'size': size,
    'feather': feather,
    'flow': flow,
    'density': density,
    'autoMask': autoMask,
  };
}

/// A named mask effect preset (Phase 12).
///
/// The JSON shape matches the Rust `MaskEffect` so `.lceffect` files exported
/// by the engine import unchanged.
class MaskEffect {
  const MaskEffect({
    required this.name,
    this.adjust = const MaskEffectAdjust(),
    this.group = 'General',
    this.favorite = false,
    this.fields = const <String>[],
    this.withAmount = false,
    this.brush,
  });

  factory MaskEffect.fromJson(Map<String, Object?> json) => MaskEffect(
    name: (json['name'] as String?) ?? '',
    adjust: MaskEffectAdjust.fromJson(
      Map<String, Object?>.from(
        (json['adjust'] as Map?) ?? const <String, Object?>{},
      ),
    ),
    group: (json['group'] as String?) ?? 'General',
    favorite: (json['favorite'] as bool?) ?? false,
    fields:
        (json['fields'] as List?)
            ?.map((e) => e.toString())
            .toList() ??
        const <String>[],
    withAmount: (json['withAmount'] as bool?) ?? false,
    brush: json['brush'] == null
        ? null
        : BrushSettings.fromJson(
            Map<String, Object?>.from(json['brush'] as Map),
          ),
  );

  /// The effect name (the identity the engine stores it under).
  final String name;
  final MaskEffectAdjust adjust;
  final String group;
  final bool favorite;

  /// The adjustment fields the effect writes; empty means "all of them".
  final List<String> fields;

  /// Whether the effect also carries the mask amount.
  final bool withAmount;

  /// The brush settings the effect was captured with.
  final BrushSettings? brush;

  /// A stable id for list keys (the engine identifies effects by name).
  String get id => name;

  Map<String, Object?> toJson() => <String, Object?>{
    'name': name,
    'adjust': adjust.toJson(),
    'group': group,
    'favorite': favorite,
    'fields': fields,
    'withAmount': withAmount,
    if (brush != null) 'brush': brush!.toJson(),
  };

  MaskEffect copyWith({
    String? name,
    MaskEffectAdjust? adjust,
    String? group,
    bool? favorite,
    List<String>? fields,
    bool? withAmount,
    BrushSettings? brush,
  }) => MaskEffect(
    name: name ?? this.name,
    adjust: adjust ?? this.adjust,
    group: group ?? this.group,
    favorite: favorite ?? this.favorite,
    fields: fields ?? this.fields,
    withAmount: withAmount ?? this.withAmount,
    brush: brush ?? this.brush,
  );

  /// Applies this effect onto [target] (a layer's adjustment values),
  /// honouring the [fields] filter.
  Map<String, double> applyTo(Map<String, double> target) {
    final all = fields.isEmpty;
    final source = adjust.toMap();
    final out = <String, double>{...target};
    source.forEach((key, value) {
      if (all || fields.contains(key)) {
        out[key] = value;
      }
    });
    return out;
  }

  /// The built-in LightCraft-aligned mask effect presets.
  static const List<MaskEffect> presets = <MaskEffect>[
    MaskEffect(
      name: 'Warmth',
      group: 'Color',
      adjust: MaskEffectAdjust(temperature: 0.25, saturation: 0.12),
      fields: <String>['temperature', 'saturation'],
    ),
    MaskEffect(
      name: 'Crisp Detail',
      group: 'Detail',
      adjust: MaskEffectAdjust(
        contrast: 0.25,
        highlights: 0.12,
        shadows: -0.10,
      ),
      fields: <String>['contrast', 'highlights', 'shadows'],
    ),
    MaskEffect(
      name: 'Soft Skin',
      group: 'Portrait',
      adjust: MaskEffectAdjust(
        contrast: -0.15,
        shadows: 0.15,
        exposure: 0.10,
      ),
      fields: <String>['contrast', 'shadows', 'exposure'],
    ),
    MaskEffect(
      name: 'Sky Pop',
      group: 'Landscape',
      adjust: MaskEffectAdjust(
        highlights: -0.30,
        contrast: 0.18,
        saturation: 0.15,
      ),
      fields: <String>['highlights', 'contrast', 'saturation'],
    ),
  ];
}
