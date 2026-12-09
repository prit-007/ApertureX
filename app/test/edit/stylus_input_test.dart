import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/stylus_input.dart';

void main() {
  test('StylusInput rejects touch when stylusOnly is true', () {
    const touch = PointerDownEvent(kind: PointerDeviceKind.touch);
    const stylus = PointerDownEvent(kind: PointerDeviceKind.stylus, pressure: 0.4);
    const eraser = PointerDownEvent(kind: PointerDeviceKind.invertedStylus, pressure: 0.8);

    expect(StylusInput.isAllowed(touch, stylusOnly: true), isFalse);
    expect(StylusInput.isAllowed(touch, stylusOnly: false), isTrue);
    expect(StylusInput.isAllowed(stylus, stylusOnly: true), isTrue);
    expect(StylusInput.isAllowed(eraser, stylusOnly: true), isTrue);
    expect(StylusInput.isEraser(eraser), isTrue);
    expect(StylusInput.isEraser(stylus), isFalse);
  });

  test('StylusInput scales opacity by stylus pressure', () {
    const stylus = PointerMoveEvent(kind: PointerDeviceKind.stylus, pressure: 0.5);
    const mouse = PointerMoveEvent(kind: PointerDeviceKind.mouse);

    expect(StylusInput.pressureOpacity(stylus, 0.8), closeTo(0.4, 1e-6));
    expect(StylusInput.pressureOpacity(mouse, 0.8), closeTo(0.8, 1e-6));
  });
}
