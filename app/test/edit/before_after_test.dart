import 'package:aperturex/edit/before_after_provider.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/edit/snapshots_provider.dart';
import 'package:aperturex/viewport/compare_hold.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the before/after view captures the settings per photo', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(recipeControllerProvider.notifier);
    controller.update(Parameter.exposure, 1.5);
    controller.commit(label: 'Exposure');

    expect(container.read(recipeControllerProvider).beforeRecipe, isNull);

    container.read(beforeAfterViewProvider.notifier).toggle();

    final captured = container.read(recipeControllerProvider).beforeRecipe;
    expect(captured, isNotNull);
    expect(captured!.exposure, 1.5);
    expect(container.read(beforeAfterViewProvider), isTrue);
    expect(container.read(snapshotCompareEnabledProvider), isTrue);
    expect(container.read(snapshotCompareRecipeProvider)!.exposure, 1.5);
    expect(container.read(compareHoldProvider), isTrue);
  });

  test('toggling back shows the live edit again', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(recipeControllerProvider.notifier);
    controller.update(Parameter.exposure, 1.5);
    controller.commit(label: 'Exposure');

    final view = container.read(beforeAfterViewProvider.notifier);
    view.toggle();
    controller.update(Parameter.exposure, -0.5);
    controller.commit(label: 'Exposure again');
    view.toggle();

    expect(container.read(beforeAfterViewProvider), isFalse);
    expect(container.read(snapshotCompareEnabledProvider), isFalse);
    expect(container.read(snapshotCompareRecipeProvider), isNull);
    expect(container.read(compareHoldProvider), isFalse);
    expect(container.read(recipeControllerProvider).recipe.exposure, -0.5);
  });

  test('loading a photo clears the captured before state', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(recipeControllerProvider.notifier);
    controller.update(Parameter.exposure, 1.5);
    controller.commit(label: 'Exposure');
    container.read(beforeAfterViewProvider.notifier).toggle();
    expect(container.read(recipeControllerProvider).beforeRecipe, isNotNull);

    controller.loadRecipe(controller.state.recipe);

    expect(container.read(recipeControllerProvider).beforeRecipe, isNull);
  });
}
