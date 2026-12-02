
import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/engine/image_format.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import '../helpers/rust_engine.dart';

void main() {
  setUpAll(initRustEngine);

  group('HEIC / HEIF & AVIF container decode', () {
    test('detectImageFormat identifies HEIC and AVIF signatures', () {
      final heicHeader = Uint8List.fromList([
        0x00, 0x00, 0x00, 0x18, // size = 24
        0x66, 0x74, 0x79, 0x70, // 'ftyp'
        0x68, 0x65, 0x69, 0x63, // 'heic'
        0x00, 0x00, 0x00, 0x00, // minor_version
        0x6D, 0x69, 0x66, 0x31, // compatible_brand 'mif1'
      ]);
      expect(detectImageFormat(heicHeader), ImageFormat.heic);

      final avifHeader = Uint8List.fromList([
        0x00, 0x00, 0x00, 0x1C, // size = 28
        0x66, 0x74, 0x79, 0x70, // 'ftyp'
        0x61, 0x76, 0x69, 0x66, // 'avif'
        0x00, 0x00, 0x00, 0x00,
        0x6D, 0x69, 0x66, 0x31,
      ]);
      expect(detectImageFormat(avifHeader), ImageFormat.avif);
    }, skip: rustEngineSkipReason);

    test('decodeHeicRgba throws instead of returning a grey placeholder', () async {
      final builder = BytesBuilder();
      // ftyp box
      builder.add([
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70,
        0x68, 0x65, 0x69, 0x63,
        0x00, 0x00, 0x00, 0x00,
        0x6D, 0x69, 0x66, 0x31,
        0x68, 0x65, 0x69, 0x63,
      ]);
      // ispe box with width = 120, height = 80
      builder.add([
        0x00, 0x00, 0x00, 0x14, // size 20
        0x69, 0x73, 0x70, 0x65, // 'ispe'
        0x00, 0x00, 0x00, 0x00, // version/flags
        0x00, 0x00, 0x00, 0x78, // width = 120
        0x00, 0x00, 0x00, 0x50, // height = 80
      ]);

      final bytes = builder.toBytes();
      await expectLater(
        AxEngine.decodeHeicRgba(bytes),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            allOf(contains('120'), contains('80')),
          ),
        ),
      );
    }, skip: rustEngineSkipReason);

    test('decodeHeicRgba does not allocate from untrusted ispe dimensions', () async {
      final builder = BytesBuilder();
      builder.add([
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70,
        0x68, 0x65, 0x69, 0x63,
        0x00, 0x00, 0x00, 0x00,
        0x6D, 0x69, 0x66, 0x31,
        0x68, 0x65, 0x69, 0x63,
      ]);
      // A hostile ispe claiming 32767 x 32767 would be a 4 GB RGBA buffer.
      builder.add([
        0x00, 0x00, 0x00, 0x14,
        0x69, 0x73, 0x70, 0x65,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x7F, 0xFF, // width = 32767
        0x00, 0x00, 0x7F, 0xFF, // height = 32767
      ]);

      final bytes = builder.toBytes();
      await expectLater(
        AxEngine.decodeHeicRgba(bytes),
        throwsA(isA<UnsupportedError>()),
      );
    }, skip: rustEngineSkipReason);
    test('decodeHeicRgba throws UnsupportedError when no preview and no ispe found', () async {
      final builder = BytesBuilder();
      builder.add([
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70,
        0x68, 0x65, 0x69, 0x63,
        0x00, 0x00, 0x00, 0x00,
        0x6D, 0x69, 0x66, 0x31,
        0x68, 0x65, 0x69, 0x63,
      ]);
      final bytes = builder.toBytes();
      expect(
        () => AxEngine.decodeHeicRgba(bytes),
        throwsA(isA<UnsupportedError>()),
      );
    }, skip: rustEngineSkipReason);

    test('decodeHeicRgba extracts and decodes embedded JPEG preview', () async {
      // Create a small synthetic JPEG using package:image
      final syntheticJpeg = _syntheticJpeg(16, 16);

      final builder = BytesBuilder();
      // ftyp header
      builder.add([
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70,
        0x68, 0x65, 0x69, 0x63,
        0x00, 0x00, 0x00, 0x00,
      ]);
      // Embedded JPEG payload
      builder.add(syntheticJpeg);

      final bytes = builder.toBytes();
      final decoded = await AxEngine.decodeHeicRgba(bytes);
      expect(decoded.width, 16);
      expect(decoded.height, 16);
      expect(decoded.rgba.length, 16 * 16 * 4);
    }, skip: rustEngineSkipReason);

    test('decodeImageRgba routes HEIC container through decodeHeicRgba', () async {
      final builder = BytesBuilder();
      builder.add([
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70,
        0x68, 0x65, 0x69, 0x63,
        0x00, 0x00, 0x00, 0x00,
        0x6D, 0x69, 0x66, 0x31,
        0x68, 0x65, 0x69, 0x63,
      ]);
      builder.add([
        0x00, 0x00, 0x00, 0x14,
        0x69, 0x73, 0x70, 0x65,
        0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x20, // 32
        0x00, 0x00, 0x00, 0x20, // 32
      ]);
      final bytes = builder.toBytes();
      await expectLater(
        AxEngine.decodeImageRgba(bytes),
        throwsA(isA<UnsupportedError>()),
      );
    }, skip: rustEngineSkipReason);

    test('decodeHeicRgba picks the largest embedded JPEG preview', () async {
      final small = _syntheticJpeg(16, 16);
      final large = _syntheticJpeg(64, 48);

      final builder = BytesBuilder();
      builder.add([
        0x00, 0x00, 0x00, 0x18,
        0x66, 0x74, 0x79, 0x70,
        0x68, 0x65, 0x69, 0x63,
        0x00, 0x00, 0x00, 0x00,
      ]);
      builder.add(small);
      builder.add(large);

      final decoded = await AxEngine.decodeHeicRgba(builder.toBytes());
      expect(decoded.width, 64);
      expect(decoded.height, 48);
    }, skip: rustEngineSkipReason);

    test('exportHeic generates valid container decodable by decodeHeicRgba', () async {
      
      final imgCanvas = img.Image(width: 48, height: 32);
      img.fill(imgCanvas, color: img.ColorRgba8(100, 150, 200, 255));
      final rgba = imgCanvas.getBytes(order: img.ChannelOrder.rgba);

      final heicBytes = await AxEngine.exportHeic(
        rgba: rgba,
        width: 48,
        height: 32,
        quality: 90,
      );

      expect(detectImageFormat(heicBytes), ImageFormat.heic);
      final decoded = await AxEngine.decodeHeicRgba(heicBytes);
      expect(decoded.width, 48);
      expect(decoded.height, 32);
      expect(decoded.rgba.length, 48 * 32 * 4);
    }, skip: rustEngineSkipReason);

    test('exportAvif produces an honest HEIF/JPEG container, not a fake AVIF',
        () async {
      
      final imgCanvas = img.Image(width: 36, height: 24);
      img.fill(imgCanvas, color: img.ColorRgba8(220, 120, 80, 255));
      final rgba = imgCanvas.getBytes(order: img.ChannelOrder.rgba);

      final avifBytes = await AxEngine.exportAvif(
        rgba: rgba,
        width: 36,
        height: 24,
        quality: 85,
      );

      // ADR 0026: there is no AV1 encoder in the FOSS build, so the export is
      // a `mif1` + `jpeg` ISO-BMFF container. It must be detected as the HEIF
      // family and must never be dressed up as an `avif`-branded file.
      expect(detectImageFormat(avifBytes), ImageFormat.heic);
      expect(
        String.fromCharCodes(avifBytes.sublist(8, 12)),
        isNot('avif'),
        reason: 'the container must not claim AV1 compatibility it does not have',
      );

      final decoded = await AxEngine.decodeHeicRgba(avifBytes);
      expect(decoded.width, 36);
      expect(decoded.height, 24);
      expect(decoded.rgba.length, 36 * 24 * 4);
    }, skip: rustEngineSkipReason);
  });
}

/// Builds a solid-colour JPEG of the requested size.
Uint8List _syntheticJpeg(int width, int height) {
  final canvas = img.Image(width: width, height: height);
  img.fill(canvas, color: img.ColorRgba8(200, 200, 200, 255));
  return Uint8List.fromList(img.encodeJpg(canvas, quality: 80));
}
