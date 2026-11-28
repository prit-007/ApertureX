import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/settings/app_settings.dart';
import 'package:aperturex/settings/shell_preference.dart';
import 'package:aperturex/ui/app_shell.dart';
import 'package:aperturex/ui/common/pro_controls.dart';
import 'package:aperturex/ui/lightroom/lightroom_shell.dart';
import 'package:aperturex/ui/snapseed/snapseed_shell.dart';
import 'package:aperturex/ui/common/brush_toolbar.dart';
import 'package:aperturex/ui/precision_gear.dart';
import 'package:aperturex/viewport/exposure_assist.dart';
import 'package:aperturex/viewport/image_canvas.dart';

void main() {
  late ProviderContainer container;
  setUp(() => container = ProviderContainer());
  tearDown(() => container.dispose());

  Future<void> pumpShell(WidgetTester tester) => tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: AppShell())),
    ),
  );

  testWidgets('defaults to the Lightroom shell over the shared canvas', (
    tester,
  ) async {
    await pumpShell(tester);

    expect(find.byType(LightroomShell), findsOneWidget);
    expect(find.byType(SnapseedShell), findsNothing);
    expect(find.byType(ImageCanvas), findsOneWidget);
  });

  testWidgets('switching shells keeps the recipe and canvas identical', (
    tester,
  ) async {
    await pumpShell(tester);

    // Edit through the shared controller, as the Lightroom shell would.
    container
        .read(recipeControllerProvider.notifier)
        .update(Parameter.exposure, 1.5);
    await tester.pump();
    final before = container.read(recipeControllerProvider).recipe;

    // Switch shells via the preference (no longer a chrome toggle).
    container
        .read(shellPreferenceProvider.notifier)
        .select(AppShellKind.snapseed);
    // The first-run ghost hint loops forever, so don't pumpAndSettle here.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(SnapseedShell), findsOneWidget);
    expect(find.byType(LightroomShell), findsNothing);
    expect(find.byType(ImageCanvas), findsOneWidget); // canvas is shared
    expect(container.read(recipeControllerProvider).recipe, before);
    expect(before.exposure, 1.5);
  });

  testWidgets('the editor shell exposes no debug floating buttons', (
    tester,
  ) async {
    await pumpShell(tester);
    expect(find.byType(FloatingActionButton), findsNothing);
  });

  testWidgets('the Lightroom panel can collapse for a full-screen image', (
    tester,
  ) async {
    await pumpShell(tester);
    expect(find.byType(LightroomShell), findsOneWidget);

    await tester.tap(find.text('Hide tools'));
    await tester.pumpAndSettle();
    expect(find.byType(LightroomShell), findsNothing);

    await tester.tap(find.text('Show tools'));
    await tester.pumpAndSettle();
    expect(find.byType(LightroomShell), findsOneWidget);
  });

  group('adaptive layout (issue #34)', () {
    testWidgets('portrait phone stacks the panel under the canvas', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpShell(tester);

      // Portrait: canvas and panel share the column (canvas gets flex 3).
      expect(find.byType(LightroomShell), findsOneWidget);
      expect(find.byType(ImageCanvas), findsOneWidget);
    });

    testWidgets('landscape/tablet splits canvas + fixed sidebar', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpShell(tester);

      // Wide: the sidebar hosts the panel; both halves still exist.
      expect(find.byType(LightroomShell), findsOneWidget);
      expect(find.byType(ImageCanvas), findsOneWidget);

      final row = find.descendant(
        of: find.byType(AppShell),
        matching: find.byType(Row),
      );
      expect(row, findsWidgets);

      // Tap Effects & Detail Master Tab, then Blur sub-tab
      await tester.tap(find.text('Effects & Detail'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blur'));
      await tester.pumpAndSettle();
      expect(find.byType(ProToggleRow), findsWidgets);

      // Tap Pro Tools Master Tab, then Optics sub-tab
      await tester.scrollUntilVisible(
        find.text('Pro Tools'),
        80,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Pro Tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pro Tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Optics'));
      await tester.pumpAndSettle();
      expect(find.byType(ProToggleRow), findsWidgets);
    });

    testWidgets('uses OrientationBuilder to adapt portrait vs landscape', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpShell(tester);

      // OrientationBuilder must be present in the widget tree for
      // portrait/landscape layout branching.
      expect(find.byType(OrientationBuilder), findsWidgets);
    });
  });

  group('Stylus pressure (issue #35)', () {
    testWidgets('brushPressureProvider defaults to 0', (tester) async {
      await pumpShell(tester);
      expect(container.read(brushPressureProvider), 0.0);
    });

    testWidgets('brushPressureProvider accepts pressure updates', (
      tester,
    ) async {
      await pumpShell(tester);

      final notifier =
          container.read(brushPressureProvider.notifier);
      notifier.setPressure(0.75);
      await tester.pump();

      expect(container.read(brushPressureProvider), 0.75);

      notifier.setPressure(0.0);
      await tester.pump();
      expect(container.read(brushPressureProvider), 0.0);
    });

    testWidgets('brushPressureProvider clamps pressure to 0..1', (
      tester,
    ) async {
      await pumpShell(tester);

      final notifier =
          container.read(brushPressureProvider.notifier);
      notifier.setPressure(-0.5);
      expect(container.read(brushPressureProvider), 0.0);

      notifier.setPressure(1.5);
      expect(container.read(brushPressureProvider), 1.0);
    });

    testWidgets('displays False Color IRE legend when falseColor assist mode is engaged', (
      tester,
    ) async {
      await pumpShell(tester);

      expect(find.byKey(const Key('false-color-ire-legend')), findsNothing);

      // Engage False Color
      container.read(exposureAssistProvider.notifier).setMode(ExposureAssistMode.falseColor);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('false-color-ire-legend')), findsOneWidget);
      expect(find.text('100 CLIP'), findsOneWidget);
      expect(find.text('70 SKIN'), findsOneWidget);
      expect(find.text('0 CRUSH'), findsOneWidget);

      // Disengage
      container.read(exposureAssistProvider.notifier).setMode(ExposureAssistMode.off);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('false-color-ire-legend')), findsNothing);
    });

    testWidgets('displays floating live scrub HUD pill when parameter slider is dragged', (
      tester,
    ) async {
      await pumpShell(tester);

      expect(find.byKey(const Key('live-scrub-hud-pill')), findsNothing);

      // Claim active track on Exposure and set value to 1.25
      container.read(recipeControllerProvider.notifier).update(Parameter.exposure, 1.25);
      container.read(activeTrackProvider.notifier).claim(Parameter.exposure);
      await tester.pumpAndSettle();

      // Pill appears with parameter label and formatted value
      final hudPill = find.byKey(const Key('live-scrub-hud-pill'));
      expect(hudPill, findsOneWidget);
      expect(find.descendant(of: hudPill, matching: find.text('Exposure')), findsOneWidget);
      expect(find.descendant(of: hudPill, matching: find.text('+1.25')), findsOneWidget);

      // Release active track
      container.read(activeTrackProvider.notifier).release(Parameter.exposure);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('live-scrub-hud-pill')), findsNothing);
    });

    testWidgets('canvasGestureModeProvider panZoom mode disables on-canvas edit interpreter', (
      tester,
    ) async {
      // Set to Snapseed shell where editInterpreter is normally active
      container
          .read(shellPreferenceProvider.notifier)
          .select(AppShellKind.snapseed);

      // Set gesture mode to panZoom
      container
          .read(canvasGestureModeProvider.notifier)
          .setMode(CanvasGestureMode.panZoom);

      await pumpShell(tester);
      await tester.pump(const Duration(milliseconds: 200));

      final canvasFinder = find.byType(ImageCanvas);
      expect(canvasFinder, findsOneWidget);
      final canvasWidget = tester.widget<ImageCanvas>(canvasFinder);
      expect(canvasWidget.editInterpreter, isNull);
    });

    testWidgets('canvasGestureModeProvider gestures mode enables on-canvas interpreter in Lightroom', (
      tester,
    ) async {
      // Set to Lightroom shell
      container
          .read(shellPreferenceProvider.notifier)
          .select(AppShellKind.lightroom);

      // Set gesture mode to gestures
      container
          .read(canvasGestureModeProvider.notifier)
          .setMode(CanvasGestureMode.gestures);

      await pumpShell(tester);
      await tester.pump(const Duration(milliseconds: 200));

      final canvasFinder = find.byType(ImageCanvas);
      expect(canvasFinder, findsOneWidget);
      final canvasWidget = tester.widget<ImageCanvas>(canvasFinder);
      expect(canvasWidget.editInterpreter, isNotNull);
    });
  });
}


