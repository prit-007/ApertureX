import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/src/rust/api/engine.dart';

void main() {
  test('EngineError variants map to messages', () {
    const cmd = EngineError.command('bad id');
    const render = EngineError.render('decode failed');
    const lib = EngineError.library_('locked');
    final noPhoto = EngineError.noPhoto(BigInt.from(42));

    expect(cmd, isA<EngineError_Command>());
    expect(render, isA<EngineError_Render>());
    expect(lib, isA<EngineError_Library>());
    expect(noPhoto, isA<EngineError_NoPhoto>());
  });
}
