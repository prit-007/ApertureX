import '../edit/recipe.dart';

/// A Dart-native snapshot of the render settings — the twelve point-wise
/// scalars plus the four tone-curve point lists — mapped by the engine facade
/// onto Rust's `ColorParams` / `CurveParams`. Build with [GradeSpec.fromRecipe].
class GradeSpec {
  const GradeSpec({
    this.exposure = 0,
    this.contrast = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.whites = 0,
    this.blacks = 0,
    this.saturation = 0,
    this.temperature = 0,
    this.tint = 0,
    this.vibrance = 0,
    this.gradeShadowHue = 0,
    this.gradeShadowSat = 0,
    this.gradeShadowLum = 0,
    this.gradeMidHue = 0,
    this.gradeMidSat = 0,
    this.gradeMidLum = 0,
    this.gradeHighlightHue = 0,
    this.gradeHighlightSat = 0,
    this.gradeHighlightLum = 0,
    this.gradeBlending = 0.5,
    this.gradeBalance = 0,
    this.gradeGlobalHue = 0,
    this.gradeGlobalSat = 0,
    this.gradeGlobalLum = 0,
    this.masterCurve = const <double>[],
    this.redCurve = const <double>[],
    this.greenCurve = const <double>[],
    this.blueCurve = const <double>[],
    this.hsl = neutralHsl,
  });

  factory GradeSpec.fromRecipe(EditRecipe recipe) {
    assert(
      recipe.hsl.length == 24,
      'GradeSpec.fromRecipe: recipe.hsl must contain exactly 24 values (8 bands × 3), got ${recipe.hsl.length}',
    );
    return GradeSpec(
      exposure: recipe.exposure,
      contrast: recipe.contrast,
      highlights: recipe.highlights,
      shadows: recipe.shadows,
      whites: recipe.whites,
      blacks: recipe.blacks,
      saturation: recipe.saturation,
      temperature: recipe.temperature,
      tint: recipe.tint,
      vibrance: recipe.vibrance,
      gradeShadowHue: recipe.gradeShadowHue,
      gradeShadowSat: recipe.gradeShadowSat,
      gradeShadowLum: recipe.gradeShadowLum,
      gradeMidHue: recipe.gradeMidHue,
      gradeMidSat: recipe.gradeMidSat,
      gradeMidLum: recipe.gradeMidLum,
      gradeHighlightHue: recipe.gradeHighlightHue,
      gradeHighlightSat: recipe.gradeHighlightSat,
      gradeHighlightLum: recipe.gradeHighlightLum,
      gradeBlending: recipe.gradeBlending,
      gradeBalance: recipe.gradeBalance,
      gradeGlobalHue: recipe.gradeGlobalHue,
      gradeGlobalSat: recipe.gradeGlobalSat,
      gradeGlobalLum: recipe.gradeGlobalLum,
      masterCurve: recipe.masterCurve.points,
      redCurve: recipe.redCurve.points,
      greenCurve: recipe.greenCurve.points,
      blueCurve: recipe.blueCurve.points,
      hsl: recipe.hsl,
    );
  }

  final double exposure;
  final double contrast;
  final double highlights;
  final double shadows;
  final double whites;
  final double blacks;
  final double saturation;
  final double temperature;
  final double tint;
  final double vibrance;
  final double gradeShadowHue;
  final double gradeShadowSat;
  final double gradeShadowLum;
  final double gradeMidHue;
  final double gradeMidSat;
  final double gradeMidLum;
  final double gradeHighlightHue;
  final double gradeHighlightSat;
  final double gradeHighlightLum;
  final double gradeBlending;
  final double gradeBalance;
  final double gradeGlobalHue;
  final double gradeGlobalSat;
  final double gradeGlobalLum;

  /// Flat tone-curve control points (`[x0,y0,...]`); empty = identity.
  final List<double> masterCurve;
  final List<double> redCurve;
  final List<double> greenCurve;
  final List<double> blueCurve;

  /// HSL mixer: 8 bands × (hue, saturation, luminance).
  final List<double> hsl;

  GradeSpec copyWith({
    double? exposure,
    double? contrast,
    double? highlights,
    double? shadows,
    double? whites,
    double? blacks,
    double? saturation,
    double? temperature,
    double? tint,
    double? vibrance,
    double? gradeShadowHue,
    double? gradeShadowSat,
    double? gradeShadowLum,
    double? gradeMidHue,
    double? gradeMidSat,
    double? gradeMidLum,
    double? gradeHighlightHue,
    double? gradeHighlightSat,
    double? gradeHighlightLum,
    double? gradeBlending,
    double? gradeBalance,
    List<double>? masterCurve,
    List<double>? redCurve,
    List<double>? greenCurve,
    List<double>? blueCurve,
    List<double>? hsl,
  }) {
    if (hsl != null) {
      assert(
        hsl.length == 24,
        'GradeSpec.copyWith: hsl must contain exactly 24 values (8 bands × 3), got ${hsl.length}',
      );
    }
    return GradeSpec(
      exposure: exposure ?? this.exposure,
    contrast: contrast ?? this.contrast,
    highlights: highlights ?? this.highlights,
    shadows: shadows ?? this.shadows,
    whites: whites ?? this.whites,
    blacks: blacks ?? this.blacks,
    saturation: saturation ?? this.saturation,
    temperature: temperature ?? this.temperature,
    tint: tint ?? this.tint,
    vibrance: vibrance ?? this.vibrance,
    gradeShadowHue: gradeShadowHue ?? this.gradeShadowHue,
    gradeShadowSat: gradeShadowSat ?? this.gradeShadowSat,
    gradeShadowLum: gradeShadowLum ?? this.gradeShadowLum,
    gradeMidHue: gradeMidHue ?? this.gradeMidHue,
    gradeMidSat: gradeMidSat ?? this.gradeMidSat,
    gradeMidLum: gradeMidLum ?? this.gradeMidLum,
    gradeHighlightHue: gradeHighlightHue ?? this.gradeHighlightHue,
    gradeHighlightSat: gradeHighlightSat ?? this.gradeHighlightSat,
    gradeHighlightLum: gradeHighlightLum ?? this.gradeHighlightLum,
    gradeBlending: gradeBlending ?? this.gradeBlending,
    gradeBalance: gradeBalance ?? this.gradeBalance,
    masterCurve: masterCurve ?? this.masterCurve,
    redCurve: redCurve ?? this.redCurve,
    greenCurve: greenCurve ?? this.greenCurve,
    blueCurve: blueCurve ?? this.blueCurve,
    hsl: hsl ?? this.hsl,
    );
  }
}
