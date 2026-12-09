import 'package:aperturex/edit/geometry_spec.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('GeometrySpec.fromRecipe carries the manual transform fields', () {
    final recipe = EditRecipe.neutral.copyWith(
      vertical: 0.2,
      horizontal: -0.15,
      aspect: 0.1,
      scale: 1.1,
      offsetX: 0.05,
      offsetY: -0.05,
    );
    final spec = GeometrySpec.fromRecipe(recipe);
    expect(spec.vertical, 0.2);
    expect(spec.horizontal, -0.15);
    expect(spec.aspect, 0.1);
    expect(spec.scale, 1.1);
    expect(spec.offsetX, 0.05);
    expect(spec.offsetY, -0.05);
  });
}
