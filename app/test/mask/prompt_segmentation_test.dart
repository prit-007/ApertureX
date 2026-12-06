import 'dart:convert' show jsonEncode;
import 'dart:typed_data';

import 'package:aperturex/engine/engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/rust_engine.dart';

void main() {
  test(
    'object mask can be created from a click/text prompt via AxEngine',
    () async {
      await initRustEngine();
      const w = 16;
      const h = 16;
      final rgba = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final i = (y * w + x) * 4;
          final subject = x >= 4 && x <= 10 && y >= 4 && y <= 10;
          rgba[i] = subject ? 220 : 30;
          rgba[i + 1] = subject ? 70 : 60;
          rgba[i + 2] = subject ? 50 : 180;
          rgba[i + 3] = 255;
        }
      }
      final handle = await AxEngine.segmentOpen(
        rgba: rgba,
        width: w,
        height: h,
      );
      try {
        final alpha = await AxEngine.segmentPrompt(
          handle: handle,
          promptJson: jsonEncode({
            'text': 'subject',
            'clicks': [
              {'x': 0.45, 'y': 0.45, 'label': 1},
            ],
          }),
          outW: 32,
          outH: 32,
        );
        expect(alpha.length, 32 * 32);
        expect(alpha.any((v) => v > 0.5), isTrue);
        expect(await AxEngine.segmentModelStatus(), isNotEmpty);
      } finally {
        await AxEngine.segmentReset(handle);
      }
    },
    skip: rustEngineSkipReason,
  );
}
