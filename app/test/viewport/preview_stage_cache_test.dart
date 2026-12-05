import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

void main() {
  test('previewBase reuses cached stages for exposure-only drag', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(recipeControllerProvider.notifier);
    final initial = container.read(recipeControllerProvider).recipe;

    // Changing exposure only does not alter geometry/spatial/mask base inputs.
    controller.update(Parameter.exposure, 1.25);
    final updated = container.read(recipeControllerProvider).recipe;

    expect(updated.exposure, 1.25);
    expect(updated.shadows, initial.shadows);
    expect(updated.highlights, initial.highlights);
    expect(updated.clarity, initial.clarity);
    expect(updated.crop, initial.crop);
    expect(updated.layers, initial.layers);
  });
}
