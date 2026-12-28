import 'package:aperturex/core/log/activity_log.dart';
import 'package:aperturex/core/log/log_providers.dart';
import 'package:aperturex/features/logs/logs_screen.dart';
import 'package:flutter/services.dart' show MethodCall, SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String? clipboardText;

  setUp(() {
    clipboardText = null;
    SharedPreferences.setMockInitialValues({'logs_help_seen': true});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  testWidgets('LogsScreen copies specific log entry, filtered logs, and exposes export/share', (
    tester,
  ) async {
    final log = ActivityLog();
    log.add(LogDomain.editor, 'Adjusted contrast to 0.35');
    log.add(LogDomain.error, 'Plugin timeout', error: 'TimeoutException');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [activityLogProvider.overrideWithValue(log)],
        child: const MaterialApp(home: LogsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('logs-copy-all-btn')), findsOneWidget);
    expect(find.byKey(const Key('logs-export-btn')), findsOneWidget);
    expect(find.byKey(const Key('logs-share-btn')), findsOneWidget);

    // Copy a specific single log entry (first visible is newest = Plugin timeout)
    await tester.tap(find.byIcon(Icons.content_copy_outlined).first);
    await tester.pump();
    expect(clipboardText, contains('Plugin timeout'));
    expect(clipboardText, isNot(contains('Adjusted contrast')));

    // Filter by search query and copy all filtered logs
    await tester.enterText(find.byKey(const Key('logs-search-field')), 'contrast');
    await tester.pump();
    await tester.tap(find.byKey(const Key('logs-copy-all-btn')));
    await tester.pump();
    expect(clipboardText, contains('Adjusted contrast to 0.35'));
    expect(clipboardText, isNot(contains('Plugin timeout')));
  });
}
