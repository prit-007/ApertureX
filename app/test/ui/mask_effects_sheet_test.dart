import 'package:aperturex/edit/adjustment_layer.dart';
import 'package:aperturex/edit/mask_effect.dart';
import 'package:aperturex/edit/mask_effects_provider.dart';
import 'package:aperturex/ui/mask/mask_effects_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeMaskEffects extends MaskEffectsNotifier {
  @override
  List<MaskEffect> build() => const <MaskEffect>[
    MaskEffect(name: 'Soften Skin', group: 'Portrait', favorite: true),
    MaskEffect(name: 'Sky Pop', group: 'Landscape'),
  ];
}

void main() {
  testWidgets('the effects sheet lists the saved effects', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [maskEffectsProvider.overrideWith(_FakeMaskEffects.new)],
        child: const MaterialApp(
          home: Scaffold(body: MaskEffectsSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mask Effects'), findsOneWidget);
    expect(find.text('Soften Skin'), findsOneWidget);
    expect(find.text('Sky Pop'), findsOneWidget);
    expect(find.byKey(const Key('mask-effect-favorite-Soften Skin')), findsOneWidget);
    expect(find.byKey(const Key('mask-effect-delete-Sky Pop')), findsOneWidget);
  });

  testWidgets('saving the current mask asks for a name', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [maskEffectsProvider.overrideWith(_FakeMaskEffects.new)],
        child: const MaterialApp(
          home: Scaffold(body: MaskEffectsSheet(layer: AdjustmentLayer(exposure: 0.5))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('mask-effects-save-current')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('mask-effect-name-field')), findsOneWidget);
    expect(find.text('Save effect'), findsOneWidget);
  });
}
