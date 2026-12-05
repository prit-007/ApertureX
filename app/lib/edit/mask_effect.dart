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
}
