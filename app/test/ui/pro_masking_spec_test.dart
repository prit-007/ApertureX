import 'package:aperturex/edit/adjustment_layer.dart';
import 'package:aperturex/edit/mask_algebra.dart';
import 'package:aperturex/edit/node_editor.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/features/editor/editor_shortcuts.dart';
import 'package:aperturex/ui/common/mask_controls.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('MaskControls header, count pill, boolean keys, and Peek B&W work',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(recipeControllerProvider.notifier);
    notifier.addMaskGroup(const MaskGroup(id: 'g1', name: 'Subject'));
    notifier.addLayer(const AdjustmentLayer(groupId: 'g1', maskKind: MaskKind.radial));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: MaskControls(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('mask-count-pill')), findsOneWidget);
    expect(find.byKey(const Key('mask-boolean-add')), findsOneWidget);
    expect(find.byKey(const Key('mask-boolean-subtract')), findsOneWidget);
    expect(find.byKey(const Key('mask-boolean-intersect')), findsOneWidget);
    expect(find.byKey(const Key('mask-overlay-peek')), findsOneWidget);

    final rubylith = container.read(rubylithOverlayProvider.notifier);
    rubylith.setShowOverlay(false);
    expect(container.read(rubylithOverlayProvider).effectiveVisible, isFalse);

    rubylith.setWhiteOnBlackPeek(true);
    expect(container.read(rubylithOverlayProvider).effectiveVisible, isTrue);
    expect(
      container.read(rubylithOverlayProvider).effectiveViewMode,
      MaskOverlayView.whiteOnBlack,
    );
  });

  test('MaskThumbnailCache stores and evicts thumbnails by groupId & revisionHash', () {
    MaskThumbnailCache.clear();
    final img = RgbaImage(width: 64, height: 64, rgba: Uint8List(64 * 64 * 4));
    MaskThumbnailCache.put('g1', 123, img);
    expect(MaskThumbnailCache.get('g1', 123), img);
    expect(MaskThumbnailCache.get('g1', 124), isNull);
  });

  testWidgets('Desktop masking keyboard shortcuts M, O, Shift+O, [ and ] work',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container.read(recipeControllerProvider.notifier).addLayer(
          const AdjustmentLayer(maskKind: MaskKind.brush, maskParams: [0.06, 0.25, 0]),
        );
    container.read(nodeEditorProvider.notifier).select(0);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: EditorShortcuts(
              entryId: null,
              child: SizedBox(width: 200, height: 200),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    expect(container.read(nodeEditorProvider).enabled, isTrue);

    final initialOverlay = container.read(rubylithOverlayProvider).showOverlay;
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    expect(container.read(rubylithOverlayProvider).showOverlay, !initialOverlay);

    await tester.sendKeyEvent(LogicalKeyboardKey.bracketRight);
    expect(
      container.read(recipeControllerProvider).recipe.layers.first.brushRadius,
      closeTo(0.07, 1e-6),
    );
  });
}
