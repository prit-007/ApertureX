import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:aperturex/ui/app_shell.dart';
import 'package:aperturex/ui/common/pro_controls.dart';
import 'package:aperturex/ui/lightroom/lightroom_shell.dart';
import 'package:aperturex/viewport/image_canvas.dart';

void main() {
  late ProviderContainer container;

  setUp(() => container = ProviderContainer());
  tearDown(() => container.dispose());

  Future<void> pumpPortrait(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: AppShell())),
      ),
    );
    await tester.pump();
  }

  final body = find.byKey(const Key('lightroom-sheet-body'));
  double bodyHeight(WidgetTester tester) => tester.getSize(body).height;

  testWidgets('the photo occupies the unobstructed viewport in Lightroom mode (issue #32)', (
    tester,
  ) async {
    await pumpPortrait(tester);

    // Docked tray at half snap (0.42): canvas occupies ~58% of portrait height,
    // leaving 42% for scrollable Lightroom controls; collapsing restores full photo.
    expect(tester.getSize(find.byType(ImageCanvas)).height, closeTo(844 * 0.58, 35));
  });

  testWidgets('the sheet starts docked and drags between snap points', (
    tester,
  ) async {
    await pumpPortrait(tester);
    expect(bodyHeight(tester), closeTo(844 * 0.42, 2));

    // Pull up toward the full snap point.
    await tester.drag(find.text('Hide tools'), const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(bodyHeight(tester), closeTo(844 * 0.72, 2));

    // Push down toward the docked snap point.
    await tester.drag(find.text('Hide tools'), const Offset(0, 250));
    await tester.pumpAndSettle();
    expect(bodyHeight(tester), closeTo(844 * 0.42, 2));

    // Push down toward the peek snap point.
    await tester.drag(find.text('Hide tools'), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(bodyHeight(tester), closeTo(844 * 0.28, 2));
  });

  testWidgets('at peek the first parameter track is fully inside the sheet body', (
    tester,
  ) async {
    await pumpPortrait(tester);

    // Navigate to the peek snap: half -> peek.
    await tester.drag(find.text('Hide tools'), const Offset(0, 120));
    await tester.pumpAndSettle();
    expect(bodyHeight(tester), closeTo(844 * 0.28, 2));

    final track = find.byKey(const Key('param-track-exposure'));
    expect(track, findsOneWidget);
    expect(track.hitTestable(), findsOneWidget);

    final bodyRect = tester.getRect(body);
    final trackRect = tester.getRect(track);
    expect(
      bodyRect.contains(trackRect.topLeft) &&
          bodyRect.contains(trackRect.bottomRight),
      isTrue,
      reason: 'exposure track $trackRect is not fully within peek body $bodyRect',
    );
  });

  testWidgets('short device (360x640) peek is floored so controls stay visible', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: AppShell())),
      ),
    );
    await tester.pump();

    // Docked at half (0.42); drag down toward peek. Floor (220px) ensures controls remain visible.
    expect(bodyHeight(tester), closeTo(640 * 0.42, 2));
    await tester.drag(find.text('Hide tools'), const Offset(0, 90));
    await tester.pumpAndSettle();
    expect(bodyHeight(tester), closeTo(220, 2));
    expect(tester.takeException(), isNull);

    final track = find.byKey(const Key('param-track-exposure'));
    expect(track, findsOneWidget);
    expect(track.hitTestable(), findsOneWidget);

    final bodyRect = tester.getRect(body);
    final trackRect = tester.getRect(track);
    expect(
      bodyRect.contains(trackRect.topLeft) &&
          bodyRect.contains(trackRect.bottomRight),
      isTrue,
      reason: 'exposure track $trackRect is not fully within peek body $bodyRect',
    );
  });

  testWidgets('the grab bar collapses the sheet for a clean canvas', (
    tester,
  ) async {
    await pumpPortrait(tester);
    expect(find.byType(LightroomShell), findsOneWidget);

    await tester.tap(find.text('Hide tools'));
    // Pump intermediate frames where height sweeps through 0..88px
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(bodyHeight(tester), 0);
    expect(find.byType(LightroomShell), findsNothing);
    // The photo expands to full screen in immersive preview.
    expect(tester.getSize(find.byType(ImageCanvas)).height, closeTo(844, 35));

    await tester.tap(find.text('Show tools'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(bodyHeight(tester), closeTo(844 * 0.42, 2));
    expect(find.byType(LightroomShell), findsOneWidget);
  });

  testWidgets('double tapping the grab bar toggles maximize', (tester) async {
    await pumpPortrait(tester);
    expect(bodyHeight(tester), closeTo(844 * 0.42, 2));

    // Double tap to maximize
    await tester.tap(find.text('Hide tools'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Hide tools'));
    await tester.pumpAndSettle();
    expect(bodyHeight(tester), closeTo(844 * 0.72, 2));

    // Double tap again to restore docked
    await tester.tap(find.text('Hide tools'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Hide tools'));
    await tester.pumpAndSettle();
    expect(bodyHeight(tester), closeTo(844 * 0.42, 2));
  });

  testWidgets('the tool panel within the sheet scrolls properly within bounds', (
    tester,
  ) async {
    await pumpPortrait(tester);
    expect(bodyHeight(tester), closeTo(844 * 0.42, 2));

    // In LightroomShell at half-height, the parameter list should be bounded to the sheet
    // and allow smooth vertical scrolling.
    final scrollable = find.byType(Scrollable).last;
    expect(scrollable, findsOneWidget);

    final scrollState = tester.state<ScrollableState>(scrollable);
    expect(scrollState.position.pixels, 0.0);

    // Drag up to scroll the parameters down
    await tester.drag(scrollable, const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(scrollState.position.pixels, greaterThan(0.0));
  });

  testWidgets(
    'switching to blur, optics, and masking tabs renders without intermediate DecoratedBox ListTile error',
    (tester) async {
      await pumpPortrait(tester);

      final chipBar = find.byKey(const Key('lightroom-master-tabs-bar'));

      // Tap Effects & Detail -> Blur sub-tab
      await tester.tap(find.text('Effects & Detail'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Blur'));
      await tester.pumpAndSettle();
      expect(find.byType(ProToggleRow), findsWidgets);

      final chipBarScrollable = find.descendant(
        of: chipBar,
        matching: find.byType(Scrollable),
      );

      // Ensure Pro Tools is visible and tap it
      await tester.scrollUntilVisible(find.text('Pro Tools'), 50, scrollable: chipBarScrollable);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pro Tools'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Optics'));
      await tester.pumpAndSettle();
      expect(find.byType(ProToggleRow), findsWidgets);

      // Ensure Masks is visible and tap it
      await tester.scrollUntilVisible(find.text('Masks'), 50, scrollable: chipBarScrollable);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Masks'));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'in landscape the bottom sheet fractions are capped to 40% maximum height',
    (tester) async {
      // Landscape compact phone viewport (540x360), below split threshold (560)
      tester.view.physicalSize = const Size(540, 360);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: AppShell())),
        ),
      );
      await tester.pump();

      // Starts at half snap in landscape: 360 * 0.25 = 90
      expect(bodyHeight(tester), closeTo(360 * 0.25, 2));

      // Drag up to full snap: should clamp to 40% (360 * 0.40 = 144)
      await tester.drag(find.text('Hide tools'), const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(bodyHeight(tester), closeTo(360 * 0.40, 2));
    },
  );
}


