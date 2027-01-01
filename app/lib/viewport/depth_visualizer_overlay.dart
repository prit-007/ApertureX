import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import '../edit/active_image.dart';
import '../edit/lens_blur_controller.dart';
import '../edit/recipe_controller.dart';
import '../ui/common/mask_controls.dart';

/// Renders the false-color Depth Map Visualizer heatmap over the active
/// viewport frame whenever `blurEnabled && showDepthVisualizer` is true.
class DepthVisualizerOverlay extends ConsumerStatefulWidget {
  const DepthVisualizerOverlay({super.key, this.imageDecoder});

  final Future<ui.Image> Function(Uint8List rgba, int w, int h)? imageDecoder;

  @override
  ConsumerState<DepthVisualizerOverlay> createState() =>
      _DepthVisualizerOverlayState();
}

class _DepthVisualizerOverlayState
    extends ConsumerState<DepthVisualizerOverlay> {
  ui.Image? _image;
  int _lastKey = 0;
  bool _loading = false;
  bool _disposed = false;
  bool _requestedDepth = false;

  @override
  void dispose() {
    _disposed = true;
    _image?.dispose();
    _image = null;
    super.dispose();
  }

  void _clearOverlay() {
    if (_image != null) {
      _image!.dispose();
      _image = null;
    }
    _lastKey = 0;
    _requestedDepth = false;
  }

  Future<ui.Image> _decodeRgba(Uint8List rgba, int w, int h) {
    final c = Completer<ui.Image>();
    ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
    return c.future;
  }

  Future<void> _syncOverlay({
    required bool active,
    required Float32List? depth,
    required int width,
    required int height,
    required double focalPoint,
    required double focalRange,
  }) async {
    if (!active) {
      if (_image != null || _lastKey != 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_disposed) {
            setState(_clearOverlay);
          }
        });
      }
      return;
    }

    if (depth == null || width <= 0 || height <= 0 || depth.length != width * height) {
      if (!_requestedDepth) {
        _requestedDepth = true;
        final bytes = ref.read(activeImageBytesProvider);
        if (bytes != null) {
          unawaited(
            ref.read(lensBlurControllerProvider.notifier).analyzeDepth(bytes),
          );
        }
      }
      return;
    }

    final nextKey = Object.hash(
      identityHashCode(depth),
      width,
      height,
      (focalPoint * 200).round(),
      (focalRange * 200).round(),
    );
    if (nextKey == _lastKey || _loading) return;

    _loading = true;
    try {
      final gen = ref.read(depthVisualizerProvider);
      final rgba = await gen(depth, width, height, focalPoint, focalRange);
      if (!mounted || _disposed || rgba.length < width * height * 4) return;
      final decoder = widget.imageDecoder ?? _decodeRgba;
      final img = await decoder(rgba, width, height);
      if (!mounted || _disposed) {
        img.dispose();
        return;
      }
      setState(() {
        _image?.dispose();
        _image = img;
        _lastKey = nextKey;
      });
    } catch (e, st) {
      axLog(
        LogDomain.editor,
        'Depth visualizer generation failed: $e',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
    } finally {
      _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final blurEnabled = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.blurEnabled),
    );
    final focalPoint = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.blurFocalPoint),
    );
    final focalRange = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.blurFocalRange),
    );
    final lensBlur = ref.watch(lensBlurControllerProvider);
    final active = blurEnabled &&
        (lensBlur.showDepthVisualizer || lensBlur.autoPeekVisualizer);

    unawaited(
      _syncOverlay(
        active: active,
        depth: lensBlur.cachedDepth,
        width: lensBlur.depthWidth,
        height: lensBlur.depthHeight,
        focalPoint: focalPoint,
        focalRange: focalRange,
      ),
    );

    if (!active || _image == null) {
      return const SizedBox.shrink();
    }

    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: 0.72,
        duration: const Duration(milliseconds: 160),
        child: RawImage(
          key: const Key('depth-visualizer-overlay'),
          image: _image,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}
