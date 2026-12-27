import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aperturex/edit/active_image.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/gesture/gesture_interpreter.dart';
import 'package:aperturex/ui/lightroom/lightroom_shell.dart' show autoToneProvider;
import 'package:aperturex/ui/snapseed/edit_hud.dart';
import 'package:aperturex/ui/snapseed/snapseed_shell.dart';
import 'package:aperturex/ui/snapseed/snapseed_tools_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('snapseedFavoriteToolsProvider persists toggled favorites', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    container
        .read(snapseedFavoriteToolsProvider.notifier)
        .toggle(SnapseedToolType.curves);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('aperturex_snapseed_favs_v1'), ['curves']);
  });

  testWidgets('EditHud long-press resets parameter and tap invokes callback', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(recipeControllerProvider.notifier)
        .update(Parameter.exposure, 0.75);

    Parameter? tapped;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: EditHud(onSelectParameter: (p) => tapped = p),
          ),
        ),
      ),
    );

    final badge = find.byKey(const Key('hud-param-exposure'));
    expect(badge, findsOneWidget);

    await tester.tap(badge);
    expect(tapped, Parameter.exposure);

    await tester.longPress(badge);
    await tester.pump();
    expect(container.read(recipeControllerProvider).recipe.exposure, 0);
  });

  testWidgets('Snapseed 1-tap Auto Tone applies suggestions cleanly', (tester) async {
    final container = ProviderContainer(
      overrides: [
        autoToneProvider.overrideWithValue(
          (_) async => {'exposure': 0.55, 'contrast': 0.2},
        ),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(activeImageBytesProvider.notifier)
        .setBytes(Uint8List.fromList([1, 2, 3]));

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SnapseedShell(
              tool: GradeTool.exposure,
              category: ToolCategory.light,
              tools: const [GradeTool.exposure, GradeTool.contrast],
              onCycleCategory: () {},
              onPickTool: (_) {},
            ),
          ),
        ),
      ),
    );

    final autoBtn = find.byKey(const Key('snapseed-auto-tone-btn'));
    expect(autoBtn, findsOneWidget);
    await tester.tap(autoBtn);
    await tester.pumpAndSettle();

    expect(container.read(recipeControllerProvider).recipe.exposure, 0.55);
    expect(container.read(recipeControllerProvider).recipe.contrast, 0.2);
  });
}
