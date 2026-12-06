import 'package:flutter/gestures.dart';

/// Stylus palm-rejection, eraser detection, and pressure-sensitivity helpers
/// for brush and masking canvases.
abstract final class StylusInput {
  /// Returns true if [event] is allowed when [stylusOnly] is enabled.
  /// Accepts `PointerDeviceKind.stylus` and `PointerDeviceKind.invertedStylus`,
  /// rejecting touch/trackpad inputs when palm rejection is active.
  static bool isAllowed(PointerEvent event, {required bool stylusOnly}) {
    if (!stylusOnly) return true;
    return event.kind == PointerDeviceKind.stylus ||
        event.kind == PointerDeviceKind.invertedStylus;
  }

  /// Returns true when the pro pen is flipped to its eraser end.
  static bool isEraser(PointerEvent event) =>
      event.kind == PointerDeviceKind.invertedStylus;

  /// Scales [baseOpacity] by `event.pressure` (`0.05..1.0`) for stylus strokes,
  /// returning [baseOpacity] unchanged for non-pressure devices (mouse/touch).
  static double pressureOpacity(PointerEvent event, double baseOpacity) {
    if (event.kind != PointerDeviceKind.stylus &&
        event.kind != PointerDeviceKind.invertedStylus) {
      return baseOpacity.clamp(0.0, 1.0);
    }
    final p = event.pressure > 0 ? event.pressure : 1.0;
    return (baseOpacity * p.clamp(0.05, 1.0)).clamp(0.0, 1.0);
  }
}
