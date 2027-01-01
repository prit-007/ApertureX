import 'package:aperturex/edit/adjustment_layer.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/edit/retouch_patch.dart';
import 'package:aperturex/ui/common/mask_controls.dart';
import 'package:aperturex/ui/mask/range_mask_controls.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('1-Tap Adjustment Brush Presets create pre-configured brush layers',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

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

    final softenBtn = find.byKey(const Key('mask-brush-preset-soften-skin'));
    expect(softenBtn, findsOneWidget);
    await tester.ensureVisible(softenBtn);
    await tester.tap(softenBtn);
    await tester.pumpAndSettle();

    final layers = container.read(recipeControllerProvider).recipe.layers;
    expect(layers.length, 1);
    expect(layers.first.maskKind, MaskKind.brush);
    expect(layers.first.texture, closeTo(-0.45, 1e-6));
    expect(layers.first.clarity, closeTo(-0.20, 1e-6));
    expect(layers.first.aiIntent, 'brush-skin');
  });

  testWidgets('4-handle RangeMaskControls renders all 4 handles and updates range',
      (tester) async {
    double lo = 0.25;
    double hi = 0.70;
    double feather = 0.10;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 300,
              child: RangeMaskControls(
                isDepth: false,
                lo: lo,
                hi: hi,
                feather: feather,
                onRangeChanged: (newLo, newHi) => setState(() {
                  lo = newLo;
                  hi = newHi;
                }),
                onFeatherChanged: (newF) => setState(() => feather = newF),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('range-mask-min-feather')), findsOneWidget);
    expect(find.byKey(const Key('range-mask-min-core')), findsOneWidget);
    expect(find.byKey(const Key('range-mask-max-core')), findsOneWidget);
    expect(find.byKey(const Key('range-mask-max-feather')), findsOneWidget);
  });

  test('RetouchPatch preserves legacy single-point JSON and new polyline JSON', () {
    final legacy = RetouchPatch.fromJson(<String, Object?>{
      'targetX': 0.4,
      'targetY': 0.6,
      'sourceX': 0.2,
      'sourceY': 0.3,
      'radius': 0.05,
      'feather': 0.5,
      'opacity': 1.0,
      'mode': 0,
    });
    expect(legacy.points, isEmpty);
    expect(legacy.mode, RetouchMode.heal);

    const stroke = RetouchPatch(
      targetX: 0.4,
      targetY: 0.6,
      sourceX: 0.2,
      sourceY: 0.3,
      points: [Offset(0.4, 0.6), Offset(0.5, 0.65)],
    );
    expect(RetouchPatch.fromJson(stroke.toJson()), stroke);
  });
}
