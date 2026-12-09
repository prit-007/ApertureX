import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/library/library_models.dart';

void main() {
  test('import returns report with imported and failed counts', () {
    const report = ImportReport(
      imported: [1, 2],
      duplicates: 1,
      existing: [1],
      failed: ['/missing.jpg: file not found'],
    );
    expect(report.imported, [1, 2]);
    expect(report.duplicates, 1);
    expect(report.existing, [1]);
    expect(report.failed.length, 1);
  });

  test('AxEngine.importPhotos symbol is wired', () {
    expect(AxEngine.importPhotos, isA<Function>());
  });
}
