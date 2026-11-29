import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/ui/common/lab_controls.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('LabControls renders optical & cinema FX pills and updates recipe', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: LabControls()),
        ),
      ),
    );

    expect(find.text('Black Pro-Mist'), findsOneWidget);
    expect(find.text('800T Halation'), findsOneWidget);
    expect(find.text('Anamorphic Streak'), findsOneWidget);

    await tester.tap(find.byKey(const Key('lab-preset-5')));
    await tester.pump();
    expect(
      container.read(recipeControllerProvider).recipe.shaderLabPreset,
      ShaderLabPreset.proMist.id,
    );

    await tester.tap(find.byKey(const Key('lab-preset-7')));
    await tester.pump();
    expect(
      container.read(recipeControllerProvider).recipe.shaderLabPreset,
      ShaderLabPreset.anamorphic.id,
    );
  });
}
