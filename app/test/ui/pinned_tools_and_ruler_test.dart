import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/pinned_tools_provider.dart';
import 'package:aperturex/ui/common/parameter_control.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('pinnedToolsProvider starts with sensible darkroom defaults and toggles', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final defaults = container.read(pinnedToolsProvider);
    expect(defaults, contains(Parameter.exposure));
    expect(defaults, contains(Parameter.contrast));

    final notifier = container.read(pinnedToolsProvider.notifier);
    notifier.togglePin(Parameter.dehaze);
    expect(container.read(pinnedToolsProvider), contains(Parameter.dehaze));

    notifier.togglePin(Parameter.dehaze);
    expect(container.read(pinnedToolsProvider), isNot(contains(Parameter.dehaze)));
  });

  testWidgets('ParameterControl pin button toggles pinned state', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: ParameterControl(parameter: Parameter.dehaze),
          ),
        ),
      ),
    );

    expect(container.read(pinnedToolsProvider), isNot(contains(Parameter.dehaze)));
    await tester.tap(find.byKey(const Key('param-pin-dehaze')));
    await tester.pump();
    expect(container.read(pinnedToolsProvider), contains(Parameter.dehaze));
  });
}
