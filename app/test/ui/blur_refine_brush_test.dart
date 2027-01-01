import 'dart:typed_data';

import 'package:aperturex/edit/lens_blur_controller.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/ui/common/blur_controls.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Paint Focus and Paint Blur chips toggle mode and show radius + Snap Edges',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container.read(recipeControllerProvider.notifier).update(Parameter.blurEnabled, 1.0);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: BlurControls(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('blur-refine-radius')), findsNothing);

    await tester.tap(find.byKey(const Key('blur-refine-focus')));
    await tester.pumpAndSettle();

    expect(
      container.read(lensBlurControllerProvider).refineBrushMode,
      DepthRefineBrushMode.focus,
    );
    expect(find.byKey(const Key('blur-refine-radius')), findsOneWidget);
    expect(find.byKey(const Key('blur-refine-edges-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('blur-refine-blur')));
    await tester.pumpAndSettle();

    expect(
      container.read(lensBlurControllerProvider).refineBrushMode,
      DepthRefineBrushMode.blur,
    );
  });

  test('paintRefineBrushAt updates cachedDepth toward focalPoint in focus mode and away in blur mode',
      () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final recipeNotifier = container.read(recipeControllerProvider.notifier);
    recipeNotifier.update(Parameter.blurEnabled, 1.0);
    recipeNotifier.update(Parameter.blurFocalPoint, 0.2);

    final blurNotifier = container.read(lensBlurControllerProvider.notifier);
    final initialDepth = Float32List.fromList(List<double>.filled(16 * 16, 0.8));
    blurNotifier.state = blurNotifier.state.copyWith(
      cachedDepth: initialDepth,
      depthWidth: 16,
      depthHeight: 16,
    );

    // Paint Focus at center -> depth moves from 0.8 toward 0.2.
    blurNotifier.setRefineBrushMode(DepthRefineBrushMode.focus);
    blurNotifier.setRefineBrushRadius(0.15);
    blurNotifier.paintRefineBrushAt(0.5, 0.5);
    final afterFocus = blurNotifier.state.cachedDepth![8 * 16 + 8];
    expect(afterFocus, lessThan(0.5));

    // Paint Blur at center -> depth moves from afterFocus toward 1.0.
    blurNotifier.setRefineBrushMode(DepthRefineBrushMode.blur);
    blurNotifier.paintRefineBrushAt(0.5, 0.5);
    final afterBlur = blurNotifier.state.cachedDepth![8 * 16 + 8];
    expect(afterBlur, greaterThan(afterFocus));
  });
}
