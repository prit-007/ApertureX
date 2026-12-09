import 'dart:convert' show jsonDecode;
import 'dart:typed_data';

import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/src/rust/api/output.dart' show ApiOutputImage;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/rust_engine.dart';

void main() {
  setUpAll(initRustEngine);

  test(
    'reelExportFrames emits a valid frame-sequence manifest',
    () async {
      final manifestJson = await AxEngine.reelExportFrames(
        images: [
          ApiOutputImage(
            photoId: 1,
            width: 4,
            height: 4,
            rgba: Uint8List.fromList(List<int>.filled(4 * 4 * 4, 128)),
          ),
        ],
        width: 4,
        height: 4,
        fps: 24,
      );
      final map = jsonDecode(manifestJson) as Map<String, dynamic>;
      expect(map['fps'], 24);
      expect(map['total_frames'], greaterThan(0));
    },
    skip: rustEngineSkipReason,
  );
}
