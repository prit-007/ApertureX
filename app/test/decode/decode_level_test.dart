import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/decode_level.dart';

void main() {
  test('decodeLevel selects thumb for small targets', () {
    expect(decodeLevel(256), DecodeLevel.thumb);
    expect(decodeLevel(1024), DecodeLevel.preview);
    expect(decodeLevel(4000), DecodeLevel.full);
  });
}
