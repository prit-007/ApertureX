import 'package:aperturex/edit/color_match.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('applyColorMatchMap', () {
    test('returns base recipe unchanged when strength is 0', () {
      const base = EditRecipe.neutral;
      final out = applyColorMatchMap(
        base,
        const {'exposure': 1.5, 'temperature': 0.6, 'gradeHighlightSat': 0.4},
        strength: 0.0,
      );
      expect(out, equals(base));
    });

    test('applies scaled tonal, white balance, and 3-way grading adjustments', () {
      const base = EditRecipe.neutral;
      final out = applyColorMatchMap(
        base,
        const {
          'exposure': 1.2,
          'contrast': 0.4,
          'saturation': 0.2,
          'temperature': 0.5,
          'tint': -0.2,
          'gradeShadowHue': 210.0,
          'gradeShadowSat': 0.30,
          'gradeMidHue': 35.0,
          'gradeMidSat': 0.10,
          'gradeHighlightHue': 45.0,
          'gradeHighlightSat': 0.40,
        },
        strength: 0.5,
      );

      expect(out.exposure, closeTo(0.6, 1e-6));
      expect(out.contrast, closeTo(0.2, 1e-6));
      expect(out.saturation, closeTo(0.1, 1e-6));
      expect(out.temperature, closeTo(0.25, 1e-6));
      expect(out.tint, closeTo(-0.1, 1e-6));
      expect(out.gradeShadowHue, closeTo(210.0, 1e-6));
      expect(out.gradeShadowSat, closeTo(0.15, 1e-6));
      expect(out.gradeHighlightHue, closeTo(45.0, 1e-6));
      expect(out.gradeHighlightSat, closeTo(0.20, 1e-6));
    });
  });
}
