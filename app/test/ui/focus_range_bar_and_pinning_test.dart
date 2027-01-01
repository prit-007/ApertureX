import 'dart:typed_data';

import 'package:aperturex/edit/lens_blur_controller.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/ui/common/focus_range_bar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _SeededLensBlurController extends LensBlurController {
  _SeededLensBlurController(this._initial);
  final LensBlurState _initial;

  @override
  LensBlurState build() => _initial;
}

void main() {
  testWidgets(
    'FocusRangeBar drags focalPoint, stretches focalRange handles, and auto-peeks Depth Visualizer',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(recipeControllerProvider.notifier);
      notifier.setBlurEnabled(true);
      notifier.update(Parameter.blurFocalPoint, 0.50);
      notifier.update(Parameter.blurFocalRange, 0.20);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                child: FocusRangeBar(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('focus-range-bar')), findsOneWidget);
      expect(
        container.read(lensBlurControllerProvider).autoPeekVisualizer,
        isFalse,
      );

      // Drag center focus box right -> focalPoint increases, auto-peek turns ON then OFF.
      final box = find.byKey(const Key('focus-range-box'));
      final gesture = await tester.startGesture(tester.getCenter(box));
      await tester.pump();
      expect(
        container.read(lensBlurControllerProvider).autoPeekVisualizer,
        isTrue,
      );
      await gesture.moveBy(const Offset(48, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(
        container.read(lensBlurControllerProvider).autoPeekVisualizer,
        isFalse,
      );
      expect(
        container.read(recipeControllerProvider).recipe.blurFocalPoint,
        greaterThan(0.55),
      );

      // Drag right handle outward -> focalRange widens.
      final beforeRange =
          container.read(recipeControllerProvider).recipe.blurFocalRange;
      await tester.drag(
        find.byKey(const Key('focus-range-right-handle')),
        const Offset(36, 0),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(recipeControllerProvider).recipe.blurFocalRange,
        greaterThan(beforeRange),
      );
    },
  );

  test(
    'LensBlurController.pinSecondaryFocusPoint expands focal slab across two people',
    () {
      // Left half at depth 0.25 (person 1), right half at depth 0.55 (person 2)
      final depth = Float32List(16);
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 4; x++) {
          depth[y * 4 + x] = x < 2 ? 0.25 : 0.55;
        }
      }

      final container = ProviderContainer(
        overrides: [
          lensBlurControllerProvider.overrideWith(
            () => _SeededLensBlurController(
              LensBlurState(
                status: LensBlurStatus.ready,
                cachedDepth: depth,
                depthWidth: 4,
                depthHeight: 4,
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final blur = container.read(lensBlurControllerProvider.notifier);
      blur.setFocusPoint(0.0, 0.5); // person 1 -> depth 0.25
      expect(
        container.read(recipeControllerProvider).recipe.blurFocalPoint,
        closeTo(0.25, 1e-4),
      );

      blur.pinSecondaryFocusPoint(1.0, 0.5); // person 2 -> depth 0.55
      final recipe = container.read(recipeControllerProvider).recipe;
      expect(recipe.blurFocalPoint, closeTo(0.40, 1e-4));
      expect(recipe.blurFocalRange, closeTo(0.42, 1e-4)); // (0.55 - 0.25) + 0.12
    },
  );
}
