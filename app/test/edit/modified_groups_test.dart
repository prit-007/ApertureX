import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe_controller.dart';

void main() {
  test('modifiedGroupsReturnsGroupsChangedFromImport', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(recipeControllerProvider.notifier);
    expect(controller.modifiedGroups(), isEmpty);

    controller.update(Parameter.exposure, 1.0);
    expect(controller.modifiedGroups(), contains('light'));
  });
}
