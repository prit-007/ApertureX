import 'dart:convert' show jsonDecode;

import 'package:aperturex/engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/rust_engine.dart';

void main() {
  setUpAll(initRustEngine);

  test(
    'contactSheetRender and printAutoLayout compute valid non-overlapping pages',
    () async {
      final cs = await AxEngine.contactSheetRender(
        photoIds: const [1, 2, 3, 4, 5],
        columns: 2,
        rows: 2,
      );
      expect(cs.pageCount, 2);
      expect(cs.totalCells, 5);
      expect(cs.firstPageWidthPx, greaterThan(0));

      final layoutJson = await AxEngine.printAutoLayout(
        photoCount: 4,
        pageWidthPx: 1200,
        pageHeightPx: 1800,
        cellWidthPx: 500,
        cellHeightPx: 700,
      );
      final map = jsonDecode(layoutJson) as Map<String, dynamic>;
      expect(map['total_pages'], 1);
      expect(map['no_overlap'], isTrue);
    },
    skip: rustEngineSkipReason,
  );
}
