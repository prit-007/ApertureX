import 'dart:typed_data';

import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/src/rust/api/export.dart' show HdrExposureSpec;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../helpers/rust_engine.dart';

void main() {
  setUpAll(initRustEngine);

  test(
    'PNG and JPEG export formats decode back with matching dimensions',
    () async {
      const w = 16;
      const h = 16;
      final rgba = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        rgba[i * 4] = 120;
        rgba[i * 4 + 1] = 160;
        rgba[i * 4 + 2] = 200;
        rgba[i * 4 + 3] = 255;
      }

      final pngBytes = await AxEngine.exportPng(rgba: rgba, width: w, height: h);
      final decodedPng = img.decodePng(pngBytes);
      expect(decodedPng, isNotNull);
      expect(decodedPng!.width, w);
      expect(decodedPng.height, h);

      final jpgBytes = await AxEngine.encodeJpegRgba(
        rgba: rgba,
        width: w,
        height: h,
        quality: 90,
      );
      final decodedJpg = img.decodeJpg(jpgBytes);
      expect(decodedJpg, isNotNull);
      expect(decodedJpg!.width, w);
      expect(decodedJpg.height, h);

      final webpBytes = await AxEngine.exportEncodeFormat(
        rgba,
        width: w,
        height: h,
        formatName: 'webp',
      );
      expect(webpBytes.length, greaterThan(12));
      expect(String.fromCharCodes(webpBytes.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(webpBytes.sublist(8, 12)), 'WEBP');

      final hdrDng = await AxEngine.exportHdrDng([
        HdrExposureSpec(rgba: rgba, width: w, height: h, ev: -1.0),
        HdrExposureSpec(rgba: rgba, width: w, height: h, ev: 0.0),
      ]);
      expect(hdrDng.length, greaterThan(16));
      expect(String.fromCharCodes(hdrDng.sublist(0, 2)), 'II');
    },
    skip: rustEngineSkipReason,
  );
}
