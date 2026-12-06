import 'package:aperturex/color/advanced_spec.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/viewport/change_keys.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AdvancedSpec.fromRecipe carries the B&W treatment', () {
    final recipe = EditRecipe.neutral.copyWith(treatment: 'bw');
    expect(AdvancedSpec.fromRecipe(recipe).treatmentIndex, 1);
  });

  test('recipe round-trips the 8-band B&W mix through JSON', () {
    final recipe = EditRecipe.neutral.copyWith(
      bwMix: List<double>.filled(8, 0.25),
    );
    expect(EditRecipe.fromJson(recipe.toJson()).bwMix, recipe.bwMix);
  });

  test('gradeKeyOf invalidates LUT when treatment, bwMix, or HDR changes', () {
    final base = gradeKeyOf(EditRecipe.neutral);
    expect(
      gradeKeyOf(EditRecipe.neutral.copyWith(treatment: 'bw')),
      isNot(base),
    );
    expect(
      gradeKeyOf(
        EditRecipe.neutral.copyWith(
          bwMix: const [0.5, 0, 0, 0, 0, 0, 0, 0],
        ),
      ),
      isNot(base),
    );
    expect(
      gradeKeyOf(EditRecipe.neutral.copyWith(hdrMaxEv: 1.5)),
      isNot(base),
    );
  });
}
