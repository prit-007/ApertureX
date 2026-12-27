import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aperturex/core/theme/aperture_transition.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/features/presets/user_presets_provider.dart';
import 'package:aperturex/ui/lightroom/sub_tabs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('toolFromRecipe captures only non-neutral parameters', () {
    final recipe = EditRecipe.neutral.copyWith(
      exposure: 0.8,
      contrast: -0.2,
    );
    final tool = toolFromRecipe(name: 'Golden Sunset', recipe: recipe);
    expect(tool.name, 'Golden Sunset');
    expect(tool.params['exposure'], 0.8);
    expect(tool.params['contrast'], -0.2);
    expect(tool.params.containsKey('temperature'), isFalse);
  });

  test('userPresetsProvider saves and deletes custom looks', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(userPresetsProvider.notifier);
    final look = toolFromRecipe(
      name: 'Studio Matte',
      recipe: EditRecipe.neutral.copyWith(blacks: 0.35),
    );
    await notifier.savePreset(look);
    expect(container.read(userPresetsProvider).map((e) => e.name), ['Studio Matte']);

    await notifier.deletePreset('Studio Matte');
    expect(container.read(userPresetsProvider), isEmpty);
  });

  testWidgets('AperturePageRoute opens destination cleanly', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  AperturePageRoute<void>(
                    builder: (_) => const Scaffold(body: Text('Opened')),
                  ),
                );
              },
              child: const Text('Launch'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Launch'));
    await tester.pumpAndSettle();
    expect(find.text('Opened'), findsOneWidget);
  });

  testWidgets('SubTabs renders active underline indicator cleanly', (tester) async {
    var selected = 'light';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SubTabs<String>(
            tabs: const [
              ('Light', 'light', 'light', true),
              ('Color', 'color', 'color', false),
            ],
            current: selected,
            onSelect: (v) => selected = v,
            hasTabChanges: false,
            onCancel: () {},
            onApply: () {},
          ),
        ),
      ),
    );

    expect(find.text('Light'), findsOneWidget);
    expect(find.byKey(const Key('applied-dot-light')), findsOneWidget);
    await tester.tap(find.text('Color'));
    expect(selected, 'color');
  });
}
