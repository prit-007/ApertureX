import 'recipe.dart';

/// Applies a Rust-computed reference color-match map onto [base], scaled by [strength].
EditRecipe applyColorMatchMap(
  EditRecipe base,
  Map<String, double> delta, {
  double strength = 1.0,
}) {
  final s = strength.clamp(0.0, 2.0);
  if (s <= 1e-4 || delta.isEmpty) return base;

  double read(String key) => delta[key] ?? 0.0;

  return base.copyWith(
    exposure: (base.exposure + read('exposure') * s).clamp(-5.0, 5.0),
    contrast: (base.contrast + read('contrast') * s).clamp(-1.0, 1.0),
    saturation: (base.saturation + read('saturation') * s).clamp(-1.0, 1.0),
    temperature: (base.temperature + read('temperature') * s).clamp(-1.0, 1.0),
    tint: (base.tint + read('tint') * s).clamp(-1.0, 1.0),
    gradeShadowHue: read('gradeShadowSat') > 0
        ? read('gradeShadowHue').clamp(0.0, 360.0)
        : base.gradeShadowHue,
    gradeShadowSat:
        (base.gradeShadowSat + read('gradeShadowSat') * s).clamp(0.0, 1.0),
    gradeMidHue: read('gradeMidSat') > 0
        ? read('gradeMidHue').clamp(0.0, 360.0)
        : base.gradeMidHue,
    gradeMidSat: (base.gradeMidSat + read('gradeMidSat') * s).clamp(0.0, 1.0),
    gradeHighlightHue: read('gradeHighlightSat') > 0
        ? read('gradeHighlightHue').clamp(0.0, 360.0)
        : base.gradeHighlightHue,
    gradeHighlightSat:
        (base.gradeHighlightSat + read('gradeHighlightSat') * s)
            .clamp(0.0, 1.0),
  );
}
