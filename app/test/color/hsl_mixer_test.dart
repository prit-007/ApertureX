import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/recipe.dart';

void main() {
  test('hslMixer8Bands has 24 values', () {
    expect(EditRecipe.neutral.hsl.length, 24);
  });
}
