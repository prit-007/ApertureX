import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:aperturex/edit/mask_algebra.dart';
import 'package:aperturex/ui/mask/mask_overlay_composer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('MaskOverlayComposer produces distinct output for all 6 MaskOverlayView modes', () {
    // 2x1 colorful base image: pixel 0 = red-orange, pixel 1 = blue-green
    final baseRgba = Uint8List.fromList([
      220, 80, 40, 255,
      40, 160, 220, 255,
    ]);
    // Pixel 0 fully masked (255), pixel 1 unmasked (0)
    final alphaPlane = Uint8List.fromList([255, 0]);
    const tint = Color(0xFFE53935);
    const opacity = 0.5;

    final outputs = <MaskOverlayView, Uint8List>{};
    for (final mode in MaskOverlayView.values) {
      outputs[mode] = MaskOverlayComposer.compose(
        baseRgba: baseRgba,
        alphaPlane: alphaPlane,
        width: 2,
        height: 1,
        viewMode: mode,
        tintColor: tint,
        opacity: opacity,
      );
    }

    // Verify all 6 modes produce pairwise-distinct byte arrays
    const modes = MaskOverlayView.values;
    for (var i = 0; i < modes.length; i++) {
      for (var j = i + 1; j < modes.length; j++) {
        expect(
          outputs[modes[i]],
          isNot(equals(outputs[modes[j]])),
          reason: '${modes[i]} must differ from ${modes[j]}',
        );
      }
    }

    // Spot check whiteOnBlack: pixel 0 is white, pixel 1 is black
    final wob = outputs[MaskOverlayView.whiteOnBlack]!;
    expect(wob.sublist(0, 4), [255, 255, 255, 255]);
    expect(wob.sublist(4, 8), [0, 0, 0, 255]);

    // Spot check imageOnBlack: pixel 0 keeps base color, pixel 1 is black
    final iob = outputs[MaskOverlayView.imageOnBlack]!;
    expect(iob.sublist(0, 4), [220, 80, 40, 255]);
    expect(iob.sublist(4, 8), [0, 0, 0, 255]);

    // Spot check imageOnWhite: pixel 0 keeps base color, pixel 1 is white
    final iow = outputs[MaskOverlayView.imageOnWhite]!;
    expect(iow.sublist(0, 4), [220, 80, 40, 255]);
    expect(iow.sublist(4, 8), [255, 255, 255, 255]);
  });
}
