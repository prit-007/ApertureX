import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aperturex/core/theme/app_theme.dart';
import 'package:aperturex/features/editor/editor_screen.dart';
import 'package:aperturex/ui/desktop/desktop_workspace_home.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('AppTheme uses optical brass darkroom seed instead of generic blue', () {
    expect(AppTheme.seed, const Color(0xFFE2A44F));
    final dark = AppTheme.dark();
    expect(dark.colorScheme.primary, const Color(0xFFE2A44F));
    expect(dark.colorScheme.surface, const Color(0xFF0E0E0F));
  });

  testWidgets(
    'DesktopWorkspaceHome opens a single picked image straight into EditorScreen',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dummyJpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: DesktopWorkspaceHome(
              pickImage: () async => (path: '/tmp/sample.jpg', bytes: dummyJpeg),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Open a photograph'), findsOneWidget);
      expect(find.byKey(const Key('desktop-open-photo-btn')), findsOneWidget);
      expect(find.byKey(const Key('desktop-browse-folder-btn')), findsOneWidget);

      await tester.tap(find.byKey(const Key('desktop-open-photo-btn')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(EditorScreen), findsOneWidget);
    },
  );
}
