import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/brush_mask_params.dart';

void main() {
  group('brush mask layouts', () {
    test('the regular layout stores radius, feather and the point count', () {
      final params = emptyBrushParams(
        layout: BrushMaskLayout.regular,
        radius: 0.08,
        feather: 0.3,
      );

      expect(params, [0.08, 0.3, 0]);
      expect(brushPointCountOf(params, layout: BrushMaskLayout.regular), 0);
    });

    test('the auto layout carries the tolerance and the sampled colour', () {
      final params = emptyBrushParams(
        layout: BrushMaskLayout.auto,
        radius: 0.08,
        feather: 0.3,
        tolerance: 0.2,
        sampleRgb: const <double>[0.9, 0.2, 0.2],
      );

      expect(params.sublist(0, 7), [0.08, 0.3, 0.2, 0.9, 0.2, 0.2, 0]);
      expect(brushPointCountOf(params, layout: BrushMaskLayout.auto), 0);
    });

    test('appending a stroke keeps the header and counts the points', () {
      final params = appendBrushStroke(
        existing: emptyBrushParams(
          layout: BrushMaskLayout.auto,
          radius: 0.05,
          feather: 0.2,
          tolerance: 0.15,
          sampleRgb: const <double>[1, 0, 0],
        ),
        points: const <double>[0.1, 0.2, 0.5, 0.11, 0.21, 0.6],
        layout: BrushMaskLayout.auto,
      );

      expect(params.sublist(0, 6), [0.05, 0.2, 0.15, 1, 0, 0]);
      expect(params[6], 2);
      expect(params.length, 7 + 6);
      expect(brushPointCountOf(params, layout: BrushMaskLayout.auto), 2);
    });

    test('a second stroke is separated by a break sentinel', () {
      final first = appendBrushStroke(
        existing: emptyBrushParams(
          layout: BrushMaskLayout.regular,
          radius: 0.05,
          feather: 0.2,
        ),
        points: const <double>[0.1, 0.2, 0.5],
        layout: BrushMaskLayout.regular,
      );
      final second = appendBrushStroke(
        existing: first,
        points: const <double>[0.3, 0.4, 0.5],
        layout: BrushMaskLayout.regular,
      );

      expect(second[2], 3); // two points plus the break sentinel
      expect(second.sublist(3, 6), [0.1, 0.2, 0.5]);
      expect(second.sublist(6, 9), [-1, -1, -1]);
      expect(second.sublist(9, 12), [0.3, 0.4, 0.5]);
    });

    test('erasing keeps the auto header intact', () {
      final params = appendBrushStroke(
        existing: emptyBrushParams(
          layout: BrushMaskLayout.auto,
          radius: 0.05,
          feather: 0.2,
          tolerance: 0.15,
          sampleRgb: const <double>[1, 0, 0],
        ),
        points: const <double>[0.1, 0.2, 0.5, 0.8, 0.8, 0.5],
        layout: BrushMaskLayout.auto,
      );

      final erased = eraseBrushStroke(
        params,
        nx: 0.1,
        ny: 0.2,
        eraseRadius: 0.05,
        layout: BrushMaskLayout.auto,
      );

      expect(erased.sublist(0, 6), [0.05, 0.2, 0.15, 1, 0, 0]);
      expect(brushPointCountOf(erased, layout: BrushMaskLayout.auto), 1);
      expect(erased.sublist(7, 10), [0.8, 0.8, 0.5]);
    });

    test('the auto layout is selected for auto brush masks', () {
      expect(BrushMaskLayout.forAuto(true), BrushMaskLayout.auto);
      expect(BrushMaskLayout.forAuto(false), BrushMaskLayout.regular);
    });

    test('toggling the auto mask keeps the stroke points', () {
      final regular = appendBrushStroke(
        existing: emptyBrushParams(
          layout: BrushMaskLayout.regular,
          radius: 0.05,
          feather: 0.2,
        ),
        points: const <double>[0.1, 0.2, 0.5],
        layout: BrushMaskLayout.regular,
      );

      final auto = convertBrushLayout(
        regular,
        target: BrushMaskLayout.auto,
        tolerance: 0.15,
        sampleRgb: const <double>[1, 0, 0],
      );

      expect(auto.sublist(0, 6), [0.05, 0.2, 0.15, 1, 0, 0]);
      expect(auto[6], 1);
      expect(auto.sublist(7, 10), [0.1, 0.2, 0.5]);

      final back = convertBrushLayout(auto, target: BrushMaskLayout.regular);
      expect(back.sublist(0, 3), [0.05, 0.2, 1]);
      expect(back.sublist(3, 6), [0.1, 0.2, 0.5]);
    });
  });
}
