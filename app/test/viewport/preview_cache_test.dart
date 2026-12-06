import 'dart:typed_data';

import 'package:aperturex/engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/rust_engine.dart';

void main() {
  test(
    'reopening a photo reuses the cached preview instead of re-baking',
    () async {
      await initRustEngine();
      await AxEngine.previewCacheClear();
      final contentHash = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final payload = Uint8List.fromList([10, 20, 30, 255, 40, 50, 60, 255]);

      expect(
        await AxEngine.previewCacheGet(
          contentHash: contentHash,
          settingsHash: 101,
          width: 2,
          height: 1,
        ),
        isNull,
      );

      await AxEngine.previewCachePut(
        contentHash: contentHash,
        settingsHash: 101,
        width: 2,
        height: 1,
        rgba: payload,
      );

      final hit = await AxEngine.previewCacheGet(
        contentHash: contentHash,
        settingsHash: 101,
        width: 2,
        height: 1,
      );
      expect(hit, equals(payload));

      // Different settingsHash must miss instead of serving stale pixels.
      final staleMiss = await AxEngine.previewCacheGet(
        contentHash: contentHash,
        settingsHash: 202,
        width: 2,
        height: 1,
      );
      expect(staleMiss, isNull);

      final stats = await AxEngine.previewCacheStats();
      expect(stats.entryCount, greaterThanOrEqualTo(1));
      expect(stats.totalBytes.toInt(), greaterThanOrEqualTo(payload.length));
    },
    skip: rustEngineSkipReason,
  );
}
