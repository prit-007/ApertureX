import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/edit/selective_recipe.dart';
import 'package:aperturex/edit/adjustment_layer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CopiedSettings', () {
    test('detectModifiedSections finds modified groups', () {
      final modified = EditRecipe.neutral.copyWith(
        exposure: 1.5,
        contrast: 0.2,
        temperature: 0.4,
        blurEnabled: true,
        blurAmount: 0.8,
      );

      final sections = CopiedSettings.detectModifiedSections(modified);
      expect(sections.contains(RecipeSection.light), isTrue);
      expect(sections.contains(RecipeSection.color), isTrue);
      expect(sections.contains(RecipeSection.blur), isTrue);
      expect(sections.contains(RecipeSection.geometry), isFalse);
      expect(sections.contains(RecipeSection.masking), isFalse);
    });

    test('applyTo selectively transfers only specified sections', () {
      final source = EditRecipe.neutral.copyWith(
        exposure: 2.0,
        contrast: 0.5,
        temperature: 0.8,
        saturation: 0.3,
        rotation: 1,
      );

      final target = EditRecipe.neutral.copyWith(
        exposure: -1.0,
        contrast: -0.5,
        temperature: -0.2,
        saturation: -0.1,
        rotation: 2,
      );

      // Copy ONLY light (exposure & contrast), not color or geometry
      final copied = CopiedSettings(
        recipe: source,
        sections: {RecipeSection.light},
      );

      final merged = copied.applyTo(target);

      // Light should come from source:
      expect(merged.exposure, 2.0);
      expect(merged.contrast, 0.5);

      // Color and geometry must stay from target:
      expect(merged.temperature, -0.2);
      expect(merged.saturation, -0.1);
      expect(merged.rotation, 2);
    });

    test('applyTo transfers masking when selected', () {
      const layer = AdjustmentLayer(maskKind: MaskKind.sky, exposure: 0.5);
      final source = EditRecipe.neutral.copyWith(layers: [layer]);
      const target = EditRecipe.neutral;

      final copied = CopiedSettings(
        recipe: source,
        sections: {RecipeSection.masking},
      );

      final merged = copied.applyTo(target);
      expect(merged.layers.length, 1);
      expect(merged.layers.first.maskKind, MaskKind.sky);
    });

    test('the group list covers the Lightroom settings groups', () {
      // Phase 13: copy/paste must expose the 14 Lightroom groups (plus the
      // app-specific ones) instead of a handful of coarse buckets.
      for (final group in <RecipeSection>[
        RecipeSection.light,
        RecipeSection.color,
        RecipeSection.tone,
        RecipeSection.mixer,
        RecipeSection.bwMix,
        RecipeSection.grading,
        RecipeSection.effects,
        RecipeSection.vignette,
        RecipeSection.grain,
        RecipeSection.detail,
        RecipeSection.optics,
        RecipeSection.geometry,
        RecipeSection.calibration,
        RecipeSection.pointColor,
        RecipeSection.redEye,
      ]) {
        expect(RecipeSection.values.contains(group), isTrue);
      }
    });

    test('the HSL mixer, the B&W mixer and the grading wheels copy separately', () {
      final source = EditRecipe.neutral.copyWith(
        hsl: List<double>.filled(24, 0.25),
        bwMix: List<double>.filled(8, 0.5),
        gradeShadowHue: 0.4,
        treatment: 'bw',
      );

      final modified = CopiedSettings.detectModifiedSections(source);
      expect(modified.contains(RecipeSection.mixer), isTrue);
      expect(modified.contains(RecipeSection.bwMix), isTrue);
      expect(modified.contains(RecipeSection.grading), isTrue);

      final mixerOnly = CopiedSettings(
        recipe: source,
        sections: {RecipeSection.mixer},
      ).applyTo(EditRecipe.neutral);
      expect(mixerOnly.hsl.first, 0.25);
      expect(mixerOnly.bwMix.first, 0);
      expect(mixerOnly.gradeShadowHue, 0);
    });

    test('calibration, point colour and red-eye copy separately', () {
      final source = EditRecipe.neutral.copyWith(
        calibrationRedHue: 0.3,
        pointColors: const <PointColorDef>[PointColorDef()],
        redeyeSpots: const <RedEyeSpot>[RedEyeSpot(x: 0.2, y: 0.3)],
      );

      final modified = CopiedSettings.detectModifiedSections(source);
      expect(modified.contains(RecipeSection.calibration), isTrue);
      expect(modified.contains(RecipeSection.pointColor), isTrue);
      expect(modified.contains(RecipeSection.redEye), isTrue);

      final applied = CopiedSettings(
        recipe: source,
        sections: {RecipeSection.redEye},
      ).applyTo(EditRecipe.neutral);
      expect(applied.redeyeSpots, hasLength(1));
      expect(applied.pointColors, isEmpty);
      expect(applied.calibrationRedHue, 0);
    });
  });
}
