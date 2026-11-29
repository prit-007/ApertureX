import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/edit/recipe_diff.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('RecipeDiff.compute lists only changed parameters with deltas', () {
    const a = EditRecipe(exposure: 0.2, contrast: 0.1, saturation: 0.0);
    const b = EditRecipe(exposure: 0.8, contrast: 0.1, saturation: -0.25);

    final deltas = RecipeDiff.compute(a, b);
    expect(deltas.length, 2);
    expect(deltas[0].label, 'Exposure');
    expect(deltas[0].before, closeTo(0.2, 1e-6));
    expect(deltas[0].after, closeTo(0.8, 1e-6));
    expect(deltas[1].label, 'Saturation');
    expect(deltas[1].delta, closeTo(-0.25, 1e-6));
  });
}
