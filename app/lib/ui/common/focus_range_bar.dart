import 'dart:typed_data';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/lens_blur_controller.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe_controller.dart';

/// Dual-handle depth focus range bar with optional depth-histogram backdrop
/// and automatic Depth Visualizer peek while dragging.
class FocusRangeBar extends ConsumerWidget {
  const FocusRangeBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final focalPoint = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.blurFocalPoint),
    );
    final focalRange = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.blurFocalRange),
    );
    final cachedDepth = ref.watch(
      lensBlurControllerProvider.select((s) => s.cachedDepth),
    );

    final half = (focalRange * 0.5).clamp(0.025, 0.375);
    final leftNorm = (focalPoint - half).clamp(0.0, 0.95);
    final rightNorm = (focalPoint + half).clamp(leftNorm + 0.05, 1.0);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Near',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFFFB300),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    'Focus Slab ${(focalPoint * 100).round()}% · ±${(half * 100).round()}%',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              const Text(
                'Far',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF26C6DA),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth.clamp(120.0, 2000.0);
              final leftPx = leftNorm * width;
              final rightPx = rightNorm * width;
              final boxWidth = (rightPx - leftPx).clamp(18.0, width);
              final clampedLeft = leftPx.clamp(0.0, width - boxWidth);

              return SizedBox(
                key: const Key('focus-range-bar'),
                height: 36,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Depth-histogram + near/far gradient backdrop
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Radii.sm),
                        child: CustomPaint(
                          painter: _DepthHistogramPainter(
                            depth: cachedDepth,
                            surfaceColor: scheme.surfaceContainerHighest,
                          ),
                        ),
                      ),
                    ),
                    // Draggable focus slab (center box)
                    Positioned(
                      left: clampedLeft,
                      top: 2,
                      width: boxWidth,
                      height: 32,
                      child: GestureDetector(
                        key: const Key('focus-range-box'),
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (_) {
                          HapticFeedback.selectionClick();
                          ref
                              .read(lensBlurControllerProvider.notifier)
                              .setAutoPeekVisualizer(true);
                        },
                        onPanUpdate: (d) {
                          final delta = d.delta.dx / width;
                          final next = (focalPoint + delta).clamp(0.0, 1.0);
                          ref
                              .read(recipeControllerProvider.notifier)
                              .update(Parameter.blurFocalPoint, next);
                        },
                        onPanEnd: (_) {
                          ref
                              .read(lensBlurControllerProvider.notifier)
                              .setAutoPeekVisualizer(false);
                          ref
                              .read(recipeControllerProvider.notifier)
                              .commit(label: 'Focus Range Bar');
                        },
                        onPanCancel: () {
                          ref
                              .read(lensBlurControllerProvider.notifier)
                              .setAutoPeekVisualizer(false);
                        },
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.9),
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                    // Left edge handle (stretches near boundary)
                    Positioned(
                      left: (clampedLeft - 8).clamp(0.0, width - 16),
                      top: 4,
                      width: 16,
                      height: 28,
                      child: GestureDetector(
                        key: const Key('focus-range-left-handle'),
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (_) {
                          HapticFeedback.selectionClick();
                          ref
                              .read(lensBlurControllerProvider.notifier)
                              .setAutoPeekVisualizer(true);
                        },
                        onPanUpdate: (d) {
                          final newLeft =
                              (leftNorm + d.delta.dx / width).clamp(0.0, rightNorm - 0.05);
                          final newCenter = ((newLeft + rightNorm) * 0.5).clamp(0.0, 1.0);
                          final newRange = (rightNorm - newLeft).clamp(0.05, 0.75);
                          final recipeNotifier =
                              ref.read(recipeControllerProvider.notifier);
                          recipeNotifier.update(Parameter.blurFocalPoint, newCenter);
                          recipeNotifier.update(Parameter.blurFocalRange, newRange);
                        },
                        onPanEnd: (_) {
                          ref
                              .read(lensBlurControllerProvider.notifier)
                              .setAutoPeekVisualizer(false);
                          ref
                              .read(recipeControllerProvider.notifier)
                              .commit(label: 'Focus Range Width');
                        },
                        onPanCancel: () {
                          ref
                              .read(lensBlurControllerProvider.notifier)
                              .setAutoPeekVisualizer(false);
                        },
                        child: const _SlabHandle(),
                      ),
                    ),
                    // Right edge handle (stretches far boundary)
                    Positioned(
                      left: (clampedLeft + boxWidth - 8).clamp(0.0, width - 16),
                      top: 4,
                      width: 16,
                      height: 28,
                      child: GestureDetector(
                        key: const Key('focus-range-right-handle'),
                        behavior: HitTestBehavior.opaque,
                        onPanStart: (_) {
                          HapticFeedback.selectionClick();
                          ref
                              .read(lensBlurControllerProvider.notifier)
                              .setAutoPeekVisualizer(true);
                        },
                        onPanUpdate: (d) {
                          final newRight =
                              (rightNorm + d.delta.dx / width).clamp(leftNorm + 0.05, 1.0);
                          final newCenter = ((leftNorm + newRight) * 0.5).clamp(0.0, 1.0);
                          final newRange = (newRight - leftNorm).clamp(0.05, 0.75);
                          final recipeNotifier =
                              ref.read(recipeControllerProvider.notifier);
                          recipeNotifier.update(Parameter.blurFocalPoint, newCenter);
                          recipeNotifier.update(Parameter.blurFocalRange, newRange);
                        },
                        onPanEnd: (_) {
                          ref
                              .read(lensBlurControllerProvider.notifier)
                              .setAutoPeekVisualizer(false);
                          ref
                              .read(recipeControllerProvider.notifier)
                              .commit(label: 'Focus Range Width');
                        },
                        onPanCancel: () {
                          ref
                              .read(lensBlurControllerProvider.notifier)
                              .setAutoPeekVisualizer(false);
                        },
                        child: const _SlabHandle(),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SlabHandle extends StatelessWidget {
  const _SlabHandle();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 6,
        height: 20,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(3),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 3,
            ),
          ],
        ),
      ),
    );
  }
}

class _DepthHistogramPainter extends CustomPainter {
  const _DepthHistogramPainter({
    required this.depth,
    required this.surfaceColor,
  });

  final Float32List? depth;
  final Color surfaceColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          colors: [
            const Color(0xFFFFB300).withValues(alpha: 0.38),
            surfaceColor.withValues(alpha: 0.75),
            const Color(0xFF00B4C8).withValues(alpha: 0.38),
          ],
        ).createShader(Offset.zero & size),
    );

    final d = depth;
    if (d == null || d.isEmpty) return;
    const bins = 32;
    final counts = List<int>.filled(bins, 0);
    final step = (d.length / 2048).ceil().clamp(1, d.length);
    var maxCount = 1;
    for (var i = 0; i < d.length; i += step) {
      final b = (d[i].clamp(0.0, 0.9999) * bins).floor();
      counts[b]++;
      if (counts[b] > maxCount) maxCount = counts[b];
    }
    final barW = size.width / bins;
    final barPaint = Paint()..color = Colors.white.withValues(alpha: 0.25);
    for (var b = 0; b < bins; b++) {
      final h = (counts[b] / maxCount) * (size.height * 0.85);
      canvas.drawRect(
        Rect.fromLTWH(b * barW, size.height - h, (barW - 1).clamp(1.0, barW), h),
        barPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DepthHistogramPainter old) => old.depth != depth;
}
