import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/features/import/import_sheet.dart';
import 'package:aperturex/features/import/library_models.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_io/io.dart';

import '../helpers/rust_engine.dart';

void main() {
  test(
    'AxEngine.importPhotos detects duplicates, reports failed paths, and updates libraryOverview',
    () async {
      await initRustEngine();
      final tempDir = await Directory.systemTemp.createTemp('ax_import_flow_');
      try {
        final photoA = File('${tempDir.path}/a.jpg');
        await photoA.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
        final photoDup = File('${tempDir.path}/a_copy.jpg');
        await photoDup.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]);
        final missing = '${tempDir.path}/missing.jpg';

        final r1 = LibraryImportSummary.fromRust(
          await AxEngine.importPhotos([photoA.path, photoDup.path, missing]),
        );
        expect(r1.importedCount, 1);
        expect(r1.duplicates, 1);
        expect(r1.failedFiles.length, 1);

        final overview = LibraryOverviewSummary.fromRust(
          await AxEngine.libraryOverview(),
        );
        expect(overview.total, greaterThanOrEqualTo(1));
        final list = await AxEngine.photos();
        expect(list, isNotEmpty);
      } finally {
        await tempDir.delete(recursive: true);
      }
    },
    skip: rustEngineSkipReason,
  );

  testWidgets('ImportSheet displays report, failed files, and snackbar', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportSheet(
            pickPaths: () async => ['/tmp/a.jpg', '/tmp/dup.jpg', '/tmp/missing.jpg'],
            runImport: (paths, {bool moveFiles = false, bool importDuplicates = false}) async {
              return const LibraryImportSummary(
                importedIds: [1],
                duplicates: 1,
                existingIds: [1],
                failedFiles: ['/tmp/missing.jpg: not found'],
              );
            },
            fetchOverview: () async => const LibraryOverviewSummary(
              total: 5,
              edited: 2,
              unedited: 3,
              deleted: 0,
              albumCount: 1,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('import-pick-btn')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('import-report-summary')), findsOneWidget);
    expect(find.textContaining('Imported: 1'), findsOneWidget);
    expect(find.textContaining('Duplicates: 1'), findsOneWidget);
    expect(find.textContaining('missing.jpg'), findsOneWidget);
    expect(find.byKey(const Key('import-overview-text')), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });
}
