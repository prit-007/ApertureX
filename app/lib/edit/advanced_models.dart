enum TreatmentMode { color, bw }

enum ProcessVersion { v1, v2, v3, v4, v5, v6, v7 }

enum SettingsGroup {
  light,
  color,
  curve,
  mixer,
  bwMix,
  grading,
  effects,
  vignette,
  grain,
  detail,
  optics,
  geometry,
  calibration,
  pointColor,
  redEye,
}

class AutoToneResult {
  const AutoToneResult({
    required this.exposure,
    required this.contrast,
    required this.highlights,
    required this.shadows,
    required this.whites,
    required this.blacks,
    required this.vibrance,
    required this.saturation,
  });

  final double exposure;
  final double contrast;
  final double highlights;
  final double shadows;
  final double whites;
  final double blacks;
  final double vibrance;
  final double saturation;
}

class HdrEditParams {
  const HdrEditParams({
    this.maxEv = 2.0,
    this.sdrBrightness = 0.0,
    this.sdrContrast = 0.0,
    this.sdrHighlights = 0.0,
    this.sdrShadows = 0.0,
    this.sdrWhites = 0.0,
    this.sdrClarity = 0.0,
  });

  final double maxEv;
  final double sdrBrightness;
  final double sdrContrast;
  final double sdrHighlights;
  final double sdrShadows;
  final double sdrWhites;
  final double sdrClarity;
}

class RedEyeSpot {
  const RedEyeSpot({
    required this.x,
    required this.y,
    this.radius = 0.03,
    this.darken = 0.8,
  });

  final double x;
  final double y;
  final double radius;
  final double darken;
}

class StylusBrushStroke {
  const StylusBrushStroke({
    required this.points,
    required this.pressure,
    this.autoMask = false,
  });

  final List<(double, double)> points;
  final List<double> pressure;
  final bool autoMask;
}
