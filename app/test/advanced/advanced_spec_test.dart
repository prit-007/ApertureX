import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/color/advanced_spec.dart';
import 'package:aperturex/edit/recipe.dart';

void main() {
  group('EditRecipe advanced fields', () {
    test('a neutral recipe carries an empty B&W mixer and no red-eye spots', () {
      const r = EditRecipe.neutral;
      expect(r.bwMix, hasLength(8));
      expect(r.bwMix.every((v) => v == 0), isTrue);
      expect(r.redeyeSpots, isEmpty);
    });

    test('the B&W mixer and red-eye spots round-trip through JSON', () {
      final recipe = const EditRecipe().copyWith(
        treatment: 'bw',
        bwMix: const <double>[0.1, -0.2, 0.3, 0, 0, 0, 0, 0],
        redeyeSpots: const <RedEyeSpot>[
          RedEyeSpot(x: 0.25, y: 0.75, radius: 0.03, darken: 0.9),
        ],
      );

      final decoded = EditRecipe.fromJson(recipe.toJson());

      expect(decoded.treatment, 'bw');
      expect(decoded.bwMix[1], -0.2);
      expect(decoded.redeyeSpots, hasLength(1));
      expect(decoded.redeyeSpots.first.x, 0.25);
      expect(decoded.redeyeSpots.first.darken, 0.9);
      expect(decoded, recipe);
    });

    test('a short B&W mixer list is padded to eight bands', () {
      final decoded = EditRecipe.fromJson(<String, Object?>{
        'bwMix': <double>[0.5],
      });
      expect(decoded.bwMix, hasLength(8));
      expect(decoded.bwMix.first, 0.5);
      expect(decoded.bwMix[7], 0);
    });
  });

  group('AdvancedSpec', () {
    test('maps the recipe onto the bridge-facing values', () {
      final recipe = const EditRecipe().copyWith(
        treatment: 'bw',
        bwMix: const <double>[0.1, -0.2, 0.3, 0, 0, 0, 0, 0],
        hdrMaxEv: 1.5,
        sdrBrightness: 0.25,
        sdrHighlights: -0.5,
        redeyeSpots: const <RedEyeSpot>[RedEyeSpot(x: 0.5, y: 0.5)],
      );

      final spec = AdvancedSpec.fromRecipe(recipe);

      expect(spec.isBw, isTrue);
      expect(spec.treatmentIndex, 1);
      expect(spec.bwMix[1], -0.2);
      expect(spec.hdrMaxEv, 1.5);
      expect(spec.sdrBrightness, 0.25);
      expect(spec.sdrHighlights, -0.5);
      expect(spec.redeyeSpots, hasLength(1));
    });

    test('the color treatment maps to index zero', () {
      const spec = AdvancedSpec();
      expect(spec.isBw, isFalse);
      expect(spec.treatmentIndex, 0);
    });
  });
}
