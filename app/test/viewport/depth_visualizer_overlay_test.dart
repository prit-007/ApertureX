import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:aperturex/edit/lens_blur_controller.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/ui/common/mask_controls.dart';
import 'package:aperturex/viewport/depth_visualizer_overlay.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _TestLensBlurController extends LensBlurController {
  _TestLensBlurController(this._initial);
  final LensBlurState _initial;

  @override
  LensBlurState build() {
    ref.listen<bool>(
      recipeControllerProvider.select((s) => s.recipe.blurEnabled),
      (prev, next) {
        if (prev == next) return;
        state = state.copyWith(
          status: next ? LensBlurStatus.ready : LensBlurStatus.off,
        );
      },
    );
    return _initial;
  }
}

void main() {
  testWidgets(
    'DepthVisualizerOverlay generates heatmap on toggle ON, updates on focal scrub, and unmounts on toggle OFF',
    (tester) async {
      final calls = <(double, double)>[];
      final cachedDepth = Float32List.fromList(List<double>.filled(16, 0.5));

      final container = ProviderContainer(
        overrides: [
          lensBlurControllerProvider.overrideWith(
            () => _TestLensBlurController(
              LensBlurState(
                status: LensBlurStatus.ready,
                showDepthVisualizer: false,
                cachedDepth: cachedDepth,
                depthWidth: 4,
                depthHeight: 4,
              ),
            ),
          ),
          depthVisualizerProvider.overrideWithValue(
            (depth, w, h, focalPoint, focalRange) async {
              calls.add((focalPoint, focalRange));
              final rgba = Uint8List(w * h * 4);
              for (var i = 0; i < w * h; i++) {
                rgba[i * 4] = 0;
                rgba[i * 4 + 1] = 180;
                rgba[i * 4 + 2] = 200;
                rgba[i * 4 + 3] = 255;
              }
              return rgba;
            },
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(recipeControllerProvider.notifier).setBlurEnabled(true);

      Future<ui.Image> testDecode(Uint8List rgba, int w, int h) async {
        final rec = ui.PictureRecorder();
        final canvas = ui.Canvas(rec);
        canvas.drawRect(
          ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          ui.Paint()..color = const Color(0xFF00B4C8),
        );
        return rec.endRecording().toImageSync(w, h);
      }

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 200,
                child: DepthVisualizerOverlay(imageDecoder: testDecode),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially OFF -> no heatmap generated or mounted.
      expect(calls, isEmpty);
      expect(find.byKey(const Key('depth-visualizer-overlay')), findsNothing);

      // Toggle ON -> generates heatmap and mounts RawImage overlay.
      container.read(lensBlurControllerProvider.notifier).toggleDepthVisualizer(true);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(calls, hasLength(1));
      expect(find.byKey(const Key('depth-visualizer-overlay')), findsOneWidget);

      // Scrub focal point -> updates live with new focalPoint.
      container
          .read(recipeControllerProvider.notifier)
          .update(Parameter.blurFocalPoint, 0.72);
      await tester.pump();
      await tester.pumpAndSettle();

      expect(calls, hasLength(2));
      expect(calls.last.$1, closeTo(0.72, 1e-4));

      // Toggle OFF -> overlay disappears cleanly.
      container.read(lensBlurControllerProvider.notifier).toggleDepthVisualizer(false);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('depth-visualizer-overlay')), findsNothing);
    },
  );
}
