import 'package:aperturex/features/crop/crop_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('CropGuideOverlay includes social safe-zones and Golden Triangle', () {
    final labels = CropGuideOverlay.values.map((g) => g.label).toList();
    expect(labels, contains('Golden Triangle'));
    expect(labels, contains('Fibonacci'));
    expect(labels, contains('IG 4:5'));
    expect(labels, contains('9:16 Reels'));
    expect(labels, contains('Print 3:2'));
  });
}
