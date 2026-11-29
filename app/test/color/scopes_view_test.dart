import 'dart:typed_data';

import 'package:aperturex/color/scopes_view.dart';
import 'package:aperturex/src/rust/api/histogram.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  BroadcastScopes sampleScopes() {
    final w = Uint8List(64 * 32);
    w[0] = 255;
    final r = Uint8List(64 * 32);
    r[1] = 200;
    final g = Uint8List(64 * 32);
    g[65] = 180;
    final b = Uint8List(64 * 32);
    b[130] = 160;
    final vec = Uint8List(32 * 32);
    vec[16 * 32 + 16] = 255;
    return BroadcastScopes(
      cols: 64,
      rows: 32,
      lumaWaveform: w,
      rParade: r,
      gParade: g,
      bParade: b,
      vectorscope: vec,
    );
  }

  testWidgets('ScopesView renders lumaWaveform, rgbParade, and vectorscope', (
    tester,
  ) async {
    final scopes = sampleScopes();
    for (final mode in [
      ScopeMode.lumaWaveform,
      ScopeMode.rgbParade,
      ScopeMode.vectorscope,
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ScopesView(scopes: scopes, mode: mode, height: 72),
          ),
        ),
      );
      expect(find.byType(ScopesView), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
    }
  });
}
