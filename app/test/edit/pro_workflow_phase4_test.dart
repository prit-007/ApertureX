import 'dart:typed_data';

import 'package:aperturex/color/histogram_view.dart';
import 'package:aperturex/color/point_color_editor.dart';
import 'package:aperturex/edit/adjustment_layer.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/edit/recipe_snapshot.dart';
import 'package:aperturex/edit/settings_clipboard.dart';
import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/ui/common/copy_settings_sheet.dart';
import 'package:aperturex/ui/common/mask_controls.dart';
import 'package:aperturex/viewport/exposure_assist.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('EditRecipe round-trips snapshots and defaults empty for legacy JSON', () {
    final legacy = EditRecipe.fromJson(const <String, Object?>{'exposure': 0.5});
    expect(legacy.snapshots, isEmpty);

    final snap = RecipeSnapshot(
      id: 'snap_1',
      name: 'Golden Hour',
      recipe: const EditRecipe(exposure: 0.4, temperature: 12.0),
      timestamp: DateTime.utc(2027, 1, 1),
    );
    final withSnap = EditRecipe(snapshots: [snap]);
    final decoded = EditRecipe.fromJson(withSnap.toJson());
    expect(decoded.snapshots.length, 1);
    expect(decoded.snapshots.first.name, 'Golden Hour');
  });

  testWidgets('CopySettingsSheet toggles autoRecomputeAiMasks in SettingsClipboard',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: CopySettingsSheet(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final toggle = find.byKey(const Key('copy-settings-auto-recompute-ai'));
    await tester.scrollUntilVisible(
      toggle,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    final confirmBtn = find.byKey(const Key('copy-settings-confirm-btn'));
    await tester.ensureVisible(confirmBtn);
    await tester.tap(confirmBtn);
    await tester.pumpAndSettle();

    expect(
      container.read(settingsClipboardProvider.notifier).autoRecomputeAiMasks,
      isFalse,
    );
  });

  testWidgets('MaskGroupCard Duplicate & Invert creates inverted group with neutral grade',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(recipeControllerProvider.notifier);
    notifier.addMaskGroup(const MaskGroup(id: 'g1', name: 'Subject', exposure: 0.5));
    notifier.addLayer(
      const AdjustmentLayer(
        groupId: 'g1',
        maskKind: MaskKind.radial,
        exposure: 0.5,
      ),
    );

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

    await tester.tap(find.byKey(const Key('group-duplicate-invert-g1')));
    await tester.pumpAndSettle();

    final recipe = container.read(recipeControllerProvider).recipe;
    expect(recipe.maskGroups.length, 2);
    final invGroup = recipe.maskGroups[1];
    expect(invGroup.name, 'Subject (Inv)');
    expect(invGroup.inverted, isTrue);
    expect(invGroup.exposure, 0.0);
    expect(recipe.layers.length, 2);
    expect(recipe.layers[1].groupId, invGroup.id);
  });

  testWidgets('HistogramView cycles scope mode and toggles independent clipping overlays',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final hist = Histogram(
      r: Uint32List(256)..[0] = 1,
      g: Uint32List(256)..[0] = 1,
      b: Uint32List(256)..[0] = 1,
      luma: Uint32List(256)..[0] = 1,
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: HistogramView(histogram: hist),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      container.read(histogramDisplayModeProvider),
      HistogramDisplayMode.histogram,
    );
    await tester.tap(find.byKey(const Key('histogram-scope-mode-toggle')));
    await tester.pumpAndSettle();
    expect(
      container.read(histogramDisplayModeProvider),
      HistogramDisplayMode.lumaWaveform,
    );

    await tester.tap(find.byKey(const Key('histogram-shadow-clipping-toggle')));
    await tester.pumpAndSettle();
    expect(container.read(exposureAssistProvider).showShadowClipping, isTrue);
    expect(container.read(exposureAssistProvider).showHighlightClipping, isFalse);

    await tester.tap(find.byKey(const Key('histogram-highlight-clipping-toggle')));
    await tester.pumpAndSettle();
    expect(container.read(exposureAssistProvider).showHighlightClipping, isTrue);
  });

  testWidgets('PointColorEditor renders Eyedropper and Visualize Range toggle',
      (tester) async {
    bool visualized = false;
    bool picked = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => PointColorEditor(
              pointColors: const [PointColorDef()],
              onChanged: (_) {},
              onPickFromImage: () => picked = true,
              visualizeRange: visualized,
              onVisualizeRangeChanged: (v) => setState(() => visualized = v),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('point-color-eyedropper')));
    await tester.tap(find.byKey(const Key('point-color-visualize-range')));
    await tester.pumpAndSettle();

    expect(picked, isTrue);
    expect(visualized, isTrue);
  });
}
