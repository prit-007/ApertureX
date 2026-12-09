const int curveSamples = 129;

List<double> evaluatePointCurve(
  List<(double, double)> points,
  int samples,
) {
  final n = samples < 2 ? 2 : samples;
  if (points.isEmpty) {
    return List<double>.generate(n, (i) => i / (n - 1));
  }
  final pts = [...points]..sort((a, b) => a.$1.compareTo(b.$1));
  return List<double>.generate(n, (i) {
    final x = i / (n - 1);
    if (x <= pts.first.$1) return pts.first.$2.clamp(0.0, 1.0);
    if (x >= pts.last.$1) return pts.last.$2.clamp(0.0, 1.0);
    for (var j = 0; j < pts.length - 1; j++) {
      final p0 = pts[j];
      final p1 = pts[j + 1];
      if (x >= p0.$1 && x <= p1.$1) {
        final span = (p1.$1 - p0.$1).abs() < 1e-6 ? 1e-6 : (p1.$1 - p0.$1);
        final t = (x - p0.$1) / span;
        return (p0.$2 + (p1.$2 - p0.$2) * t).clamp(0.0, 1.0);
      }
    }
    return x;
  });
}

class ToneCurveInfo {
  const ToneCurveInfo({
    required this.master,
    required this.red,
    required this.green,
    required this.blue,
    this.preset = 'Linear',
    this.allPresets = const ['Linear', 'Medium Contrast', 'Strong Contrast'],
  });

  final List<double> master;
  final List<double> red;
  final List<double> green;
  final List<double> blue;
  final String preset;
  final List<String> allPresets;
}

class Choice {
  const Choice({
    required this.id,
    required this.label,
    required this.tempKelvin,
    required this.tint,
  });

  final String id;
  final String label;
  final double tempKelvin;
  final double tint;
}

class PresetInfo {
  const PresetInfo({
    required this.id,
    required this.name,
    required this.category,
    this.isUser = false,
  });

  final String id;
  final String name;
  final String category;
  final bool isUser;
}

class ProfileEntry {
  const ProfileEntry({
    required this.id,
    required this.name,
    required this.group,
  });

  final String id;
  final String name;
  final String group;
}

class CropFrame {
  const CropFrame({
    this.left = 0.0,
    this.top = 0.0,
    this.right = 1.0,
    this.bottom = 1.0,
    this.angle = 0.0,
    this.aspect = 0.0,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;
  final double angle;
  final double aspect;
}

class ViewGeometry {
  const ViewGeometry({
    required this.width,
    required this.height,
    this.turns = 0,
    this.flipH = false,
    this.flipV = false,
  });

  final int width;
  final int height;
  final int turns;
  final bool flipH;
  final bool flipV;
}

class SpotInfo {
  const SpotInfo({
    required this.index,
    required this.mode,
    required this.targetX,
    required this.targetY,
    required this.sourceX,
    required this.sourceY,
    required this.radius,
    required this.feather,
    required this.opacity,
  });

  final int index;
  final String mode;
  final double targetX;
  final double targetY;
  final double sourceX;
  final double sourceY;
  final double radius;
  final double feather;
  final double opacity;
}

class MaskInfo {
  const MaskInfo({
    required this.index,
    required this.name,
    required this.kind,
    this.visible = true,
    this.inverted = false,
    this.amount = 1.0,
  });

  final int index;
  final String name;
  final int kind;
  final bool visible;
  final bool inverted;
  final double amount;
}
