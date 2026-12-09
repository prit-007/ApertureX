import 'dart:typed_data';
import 'dart:ui' show Color;

import '../../edit/mask_algebra.dart';

/// Pure-Dart mask overlay compositor supporting all 6 [MaskOverlayView] modes.
abstract final class MaskOverlayComposer {
  /// Composites [baseRgba] (`width * height * 4`) and [alphaPlane] (`width * height`,
  /// 0..255) into an RGBA8 output buffer according to [viewMode].
  static Uint8List compose({
    required Uint8List baseRgba,
    required Uint8List alphaPlane,
    required int width,
    required int height,
    required MaskOverlayView viewMode,
    required Color tintColor,
    required double opacity,
  }) {
    final pixelCount = width * height;
    if (pixelCount <= 0 ||
        baseRgba.length < pixelCount * 4 ||
        alphaPlane.length < pixelCount) {
      return Uint8List(0);
    }

    final out = Uint8List(pixelCount * 4);
    final tintR = (tintColor.r * 255.0).round().clamp(0, 255);
    final tintG = (tintColor.g * 255.0).round().clamp(0, 255);
    final tintB = (tintColor.b * 255.0).round().clamp(0, 255);
    final op = opacity.clamp(0.0, 1.0);

    for (var i = 0; i < pixelCount; i++) {
      final p = i * 4;
      final r = baseRgba[p];
      final g = baseRgba[p + 1];
      final b = baseRgba[p + 2];
      final a = baseRgba[p + 3];
      final m = alphaPlane[i] / 255.0;
      final luma = (0.2126 * r + 0.7152 * g + 0.0722 * b).round().clamp(0, 255);

      int or;
      int og;
      int ob;
      switch (viewMode) {
        case MaskOverlayView.color:
          final t = m * op;
          or = (r * (1.0 - t) + tintR * t).round().clamp(0, 255);
          og = (g * (1.0 - t) + tintG * t).round().clamp(0, 255);
          ob = (b * (1.0 - t) + tintB * t).round().clamp(0, 255);
        case MaskOverlayView.colorOnBw:
          final t = m * op;
          or = (luma * (1.0 - t) + tintR * t).round().clamp(0, 255);
          og = (luma * (1.0 - t) + tintG * t).round().clamp(0, 255);
          ob = (luma * (1.0 - t) + tintB * t).round().clamp(0, 255);
        case MaskOverlayView.imageOnBw:
          or = (luma * (1.0 - m) + r * m).round().clamp(0, 255);
          og = (luma * (1.0 - m) + g * m).round().clamp(0, 255);
          ob = (luma * (1.0 - m) + b * m).round().clamp(0, 255);
        case MaskOverlayView.imageOnBlack:
          or = (r * m).round().clamp(0, 255);
          og = (g * m).round().clamp(0, 255);
          ob = (b * m).round().clamp(0, 255);
        case MaskOverlayView.imageOnWhite:
          or = (255 * (1.0 - m) + r * m).round().clamp(0, 255);
          og = (255 * (1.0 - m) + g * m).round().clamp(0, 255);
          ob = (255 * (1.0 - m) + b * m).round().clamp(0, 255);
        case MaskOverlayView.whiteOnBlack:
          final v = (m * 255.0).round().clamp(0, 255);
          or = v;
          og = v;
          ob = v;
      }
      out[p] = or;
      out[p + 1] = og;
      out[p + 2] = ob;
      out[p + 3] = a;
    }
    return out;
  }
}
