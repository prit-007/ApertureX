class BrushSettings {
  const BrushSettings({
    this.size = 0.05,
    this.feather = 50.0,
    this.flow = 100.0,
    this.density = 100.0,
    this.autoMask = false,
  });

  final double size;
  final double feather;
  final double flow;
  final double density;
  final bool autoMask;
}

class MaskEffect {
  const MaskEffect({
    required this.id,
    required this.name,
    this.adjust = const {},
    this.group = 'General',
    this.favorite = false,
    this.fields = const [],
    this.withAmount = false,
    this.brush,
  });

  final String id;
  final String name;
  final Map<String, double> adjust;
  final String group;
  final bool favorite;
  final List<String> fields;
  final bool withAmount;
  final BrushSettings? brush;

  /// Built-in LightCraft-aligned mask effect presets.
  static const List<MaskEffect> presets = [
    MaskEffect(
      id: 'warmth',
      name: 'Warmth',
      group: 'Color',
      adjust: {'temperature': 0.25, 'saturation': 0.12},
      fields: ['temperature', 'saturation'],
    ),
    MaskEffect(
      id: 'crisp',
      name: 'Crisp Detail',
      group: 'Detail',
      adjust: {'contrast': 0.25, 'highlights': 0.12, 'shadows': -0.10},
      fields: ['contrast', 'highlights', 'shadows'],
    ),
    MaskEffect(
      id: 'soft_skin',
      name: 'Soft Skin',
      group: 'Portrait',
      adjust: {'contrast': -0.15, 'shadows': 0.15, 'exposure': 0.10},
      fields: ['contrast', 'shadows', 'exposure'],
    ),
    MaskEffect(
      id: 'sky_pop',
      name: 'Sky Pop',
      group: 'Landscape',
      adjust: {'highlights': -0.30, 'contrast': 0.18, 'saturation': 0.15},
      fields: ['highlights', 'contrast', 'saturation'],
    ),
  ];
}
