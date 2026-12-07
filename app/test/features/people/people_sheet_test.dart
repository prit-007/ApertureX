import 'package:aperturex/features/people/people_provider.dart';
import 'package:aperturex/features/people/people_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('PeopleSheet (Phase 21)', () {
    testWidgets('displays opt-in privacy toggle, lists people, and creates person', (
      tester,
    ) async {
      final created = <String>[];
      final backend = PeopleBackend(
        listPeople: () async => [
          const PersonRecord(id: '1', name: 'Ana', memberCount: 4),
          ...created.map(
            (n) => PersonRecord(id: 'new-$n', name: n, memberCount: 0),
          ),
        ],
        createPerson: (name) async {
          created.add(name);
          return PersonRecord(id: 'new-$name', name: name, memberCount: 0);
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            peopleBackendProvider.overrideWithValue(backend),
          ],
          child: const MaterialApp(
            home: Scaffold(body: PeopleSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Opt-in is off by default
      expect(find.byKey(const Key('people-opt-in-toggle')), findsOneWidget);
      expect(find.textContaining('never leave your device'), findsOneWidget);

      // Enable opt-in
      await tester.tap(find.byKey(const Key('people-opt-in-toggle')));
      await tester.pumpAndSettle();

      expect(find.text('Ana'), findsOneWidget);

      // Create a new named person
      await tester.enterText(
        find.byKey(const Key('people-name-input')),
        'Maya',
      );
      await tester.tap(find.byKey(const Key('people-add-button')));
      await tester.pumpAndSettle();

      expect(created, ['Maya']);
      expect(find.text('Maya'), findsOneWidget);
    });
  });
}
