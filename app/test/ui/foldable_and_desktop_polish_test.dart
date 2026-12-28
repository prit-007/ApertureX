import 'dart:typed_data';
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aperturex/core/theme/app_theme.dart';
import 'package:aperturex/core/theme/window_size_class.dart';
import 'package:aperturex/ui/app_shell.dart';
import 'package:aperturex/ui/desktop/desktop_workspace_home.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('horizontalHingeBounds detects Flip tabletop fold and ignores vertical hinge', () {
    const horizontalFold = DisplayFeature(
      bounds: Rect.fromLTWH(0, 410, 400, 24),
      type: DisplayFeatureType.hinge,
      state: DisplayFeatureState.postureHalfOpened,
    );
    const verticalFold = DisplayFeature(
      bounds: Rect.fromLTWH(410, 0, 24, 800),
      type: DisplayFeatureType.hinge,
      state: DisplayFeatureState.postureHalfOpened,
    );

    expect(horizontalHingeBounds([horizontalFold]), horizontalFold.bounds);
    expect(verticalHingeBounds([horizontalFold]), isNull);

    expect(horizontalHingeBounds([verticalFold]), isNull);
    expect(verticalHingeBounds([verticalFold]), verticalFold.bounds);
  });

  testWidgets('DesktopWorkspaceHome renders without overflow on compact desktop window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(760, 480);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const DesktopWorkspaceHome(),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Open a photograph'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AppShell adapts to horizontal Flip fold posture without overflow', (
    tester,
  ) async {
    const horizontalFold = DisplayFeature(
      bounds: Rect.fromLTWH(0, 380, 412, 24),
      type: DisplayFeatureType.hinge,
      state: DisplayFeatureState.postureHalfOpened,
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(412, 820),
            displayFeatures: [horizontalFold],
          ),
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: AppShell(
                imageBytes: Uint8List(0),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('DesktopWorkspaceHome Settings opens SettingsScreen with desktop sidebar and working Back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: AppTheme.dark(),
          home: const DesktopWorkspaceHome(),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('desktop-plugins-btn')), findsOneWidget);
    expect(find.byKey(const Key('desktop-guide-btn')), findsOneWidget);
    expect(find.byKey(const Key('desktop-settings-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('desktop-settings-btn')));
    await tester.pumpAndSettle();

    // Desktop SettingsScreen renders sidebar + back button (never trapped!)
    expect(find.byKey(const Key('settings-desktop-sidebar')), findsOneWidget);
    expect(find.byKey(const Key('settings-back-btn')), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-back-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Open a photograph'), findsOneWidget);
  });
}
