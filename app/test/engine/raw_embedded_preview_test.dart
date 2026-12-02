
import 'package:aperturex/engine/engine.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import '../helpers/rust_engine.dart';

/// Builds a mock RAW container with an embedded JPEG preview stream.
///
/// Layout: [junk prefix][JPEG SOI(FFD8FF)...JPEG EOI(FFD9)][junk suffix]
/// This simulates the structure of a real RAW file (ARW/CR2/NEF/DNG/RW2)
/// which carries an embedded JPEG preview for fast viewport open.
///
/// The returned JPEG stream is exactly [jpegSize] bytes long.
Uint8List _buildMockRawWithEmbeddedJpeg({
  required int prefixSize,
  required int jpegSize,
  required int suffixSize,
}) {
  final mockRaw = <int>[];

  // Junk prefix (RAW header/TIFF data)
  mockRaw.addAll(List<int>.filled(prefixSize, 0xAA));

  // Embedded JPEG stream: 3-byte SOI + body + 2-byte EOI = jpegSize bytes.
  mockRaw.addAll([0xFF, 0xD8, 0xFF]); // SOI
  mockRaw.addAll(List<int>.filled(jpegSize - 5, 0x42)); // JPEG body
  mockRaw.addAll([0xFF, 0xD9]); // EOI

  // Junk suffix
  mockRaw.addAll(List<int>.filled(suffixSize, 0xBB));

  return Uint8List.fromList(mockRaw);
}

/// Builds a standalone JPEG stream of exactly [size] bytes.
Uint8List _buildJpeg(int size) {
  return Uint8List.fromList([
    0xFF, 0xD8, 0xFF, 0xE0, // SOI + APP0 marker
    ...List<int>.filled(size - 6, 0x42),
    0xFF, 0xD9, // EOI
  ]);
}

void main() {
  setUpAll(initRustEngine);

  group('Raw embedded preview fast path', () {
    test('extractRawEmbeddedPreview returns null for non-RAW bytes', () async {
      final jpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
      final result = await AxEngine.extractRawEmbeddedPreview(jpegBytes);
      expect(result, isNull);
    }, skip: rustEngineSkipReason);

    test('extractRawEmbeddedPreview returns null for empty bytes', () async {
      final result = await AxEngine.extractRawEmbeddedPreview(Uint8List(0));
      expect(result, isNull);
    }, skip: rustEngineSkipReason);

    test('extractRawEmbeddedPreview extracts embedded JPEG from mock RAW', () async {
      final mockRaw = _buildMockRawWithEmbeddedJpeg(
        prefixSize: 2048,
        jpegSize: 17000,
        suffixSize: 1024,
      );
      final result = await AxEngine.extractRawEmbeddedPreview(mockRaw);
      expect(result, isNotNull);
      expect(result!.length, 17000);
      // Verify SOI marker
      expect(result[0], 0xFF);
      expect(result[1], 0xD8);
      // Verify EOI marker
      expect(result[result.length - 2], 0xFF);
      expect(result[result.length - 1], 0xD9);
    }, skip: rustEngineSkipReason);

    test('extractRawEmbeddedPreview prefers larger embedded JPEG', () async {
      // Create a mock RAW with two embedded JPEGs - one small, one large
      final smallJpeg = _buildJpeg(1000);
      final largeJpeg = _buildJpeg(50000);

      final mockRaw = <int>[];
      mockRaw.addAll(List<int>.filled(512, 0xAA));
      mockRaw.addAll(smallJpeg);
      mockRaw.addAll(List<int>.filled(512, 0xAA));
      mockRaw.addAll(largeJpeg);
      mockRaw.addAll(List<int>.filled(512, 0xAA));

      final result = await AxEngine.extractRawEmbeddedPreview(
        Uint8List.fromList(mockRaw),
      );
      expect(result, isNotNull);
      expect(result!.length, 50000);
      // The returned stream must be the large preview on its own — not a
      // slice that starts at the thumbnail's SOI.
      expect(result[0], 0xFF);
      expect(result[1], 0xD8);
      expect(result[result.length - 2], 0xFF);
      expect(result[result.length - 1], 0xD9);
    }, skip: rustEngineSkipReason);

    test('extractRawEmbeddedPreview returns null when no valid JPEG stream found', () async {
      final mockRaw = Uint8List.fromList(List<int>.filled(2048, 0xAA));
      final result = await AxEngine.extractRawEmbeddedPreview(mockRaw);
      expect(result, isNull);
    }, skip: rustEngineSkipReason);

    test('extractRawEmbeddedPreview returns null when embedded JPEG too small', () async {
      // JPEG stream smaller than 16KB threshold should be ignored
      final mockRaw = _buildMockRawWithEmbeddedJpeg(
        prefixSize: 1024,
        jpegSize: 8 * 1024, // 8KB - below 16KB threshold
        suffixSize: 512,
      );
      final result = await AxEngine.extractRawEmbeddedPreview(mockRaw);
      expect(result, isNull);
    }, skip: rustEngineSkipReason);
  });
}
