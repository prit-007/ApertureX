import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../color/blur_spec.dart';
import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../edit/active_image.dart';
import '../../edit/adjustment_layer.dart';
import '../../edit/lens_blur_controller.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe_controller.dart';
import '../../engine/engine.dart';
import '../../l10n/app_strings.dart';
import '../../settings/ai_consent.dart';
import '../../src/rust/api/mask.dart' as rust_mask;
import '../../edit/node_editor.dart' show nodeEditorProvider;
import '../edit_activity.dart';
import 'focus_range_bar.dart';
import 'mask_controls.dart';
import 'parameter_control.dart';
import 'pro_controls.dart';

/// Function signature for subject detection used to place the focus plane.
typedef SubjectDetectorFn = Future<rust_mask.DetectedSubject?> Function(Uint8List imageBytes);

/// Riverpod provider for subject detection for depth calibration, overridable in tests.
final subjectDetectorProvider = Provider<SubjectDetectorFn>((ref) {
  return (Uint8List bytes) async {
    final decoded = await AxEngine.decodeAnalysisProxy(bytes);
    return AxEngine.detectSubject(
      decoded.rgba,
      width: decoded.width,
      height: decoded.height,
    );
  };
});

/// Blur controls: depth-aware synthetic aperture, focal point/range, bokeh blade shapes, and specular highlight boost.
///
/// Organized into collapsible ExpansionTile groups with compact chips so the
/// sheet stays uncluttered even when all blur options are engaged.
class BlurControls extends ConsumerWidget {
  const BlurControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final blurEnabled = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.blurEnabled),
    );
    final blurBokehShape = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.blurBokehShape),
    );
    final notifier = ref.read(recipeControllerProvider.notifier);

    final currentShapeIndex = blurBokehShape.clamp(0, BokehShape.values.length - 1);
    final currentShape = BokehShape.values[currentShapeIndex];

    return Theme(
      data: Theme.of(context).copyWith(
        dividerColor: Colors.transparent,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        expansionTileTheme: const ExpansionTileThemeData(
          shape: RoundedRectangleBorder(),
          collapsedShape: RoundedRectangleBorder(),
          tilePadding: EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        ),
      ),
      child: ListView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          ExpansionTile(
            initiallyExpanded: true,
            title: _PanelTitle(AppStrings.of(context).blurSectionLensBlur),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ProToggleRow(
                  compact: true,
                  icon: Icons.blur_on_outlined,
                  title: AppStrings.of(context).blurDepthAware,
                  subtitle: AppStrings.of(context).blurDepthAwareSubtitle,
                  value: blurEnabled,
                  onChanged: (val) async {
                    notifier.setBlurEnabled(val);
                    if (val) {
                      await _applySubjectFocus(context, ref);
                    }
                  },
                ),
              ),
              if (blurEnabled) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ActionChip(
                        key: const Key('blur-subject-focus'),
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.psychology, size: 14),
                        label: Text(AppStrings.of(context).blurReRunSubjectFocus, style: const TextStyle(fontSize: 12)),
                        onPressed: () async {
                          await _applySubjectFocus(context, ref);
                        },
                      ),
                      ActionChip(
                        key: const Key('blur-draw-layer'),
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.brush_outlined, size: 14),
                        label: Text(AppStrings.of(context).blurDrawLayer, style: const TextStyle(fontSize: 12)),
                        onPressed: () {
                          final nextIndex = ref
                              .read(recipeControllerProvider)
                              .recipe
                              .layers
                              .length;
                          notifier.addLayer(
                            const AdjustmentLayer(
                              maskKind: MaskKind.brush,
                              contrast: -0.25,
                              effectId: 'soften',
                            ),
                          );
                          ref.read(nodeEditorProvider.notifier).enable();
                          ref.read(nodeEditorProvider.notifier).select(nextIndex);
                          HapticFeedback.selectionClick();
                        },
                      ),
                      Consumer(
                        builder: (context, ref, _) {
                          final pinning = ref.watch(
                            lensBlurControllerProvider
                                .select((s) => s.pinSecondPersonMode),
                          );
                          return FilterChip(
                            key: const Key('blur-pin-second-person'),
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(Icons.group_add_outlined, size: 14),
                            label: Text(
                              pinning ? 'Tap 2nd Face…' : 'Pin 2nd Person',
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: pinning,
                            onSelected: (val) => ref
                                .read(lensBlurControllerProvider.notifier)
                                .togglePinSecondPerson(val),
                          );
                        },
                      ),
                      Consumer(
                        builder: (context, ref, _) {
                          final refineMode = ref.watch(
                            lensBlurControllerProvider
                                .select((s) => s.refineBrushMode),
                          );
                          return Wrap(
                            spacing: 6,
                            children: [
                              FilterChip(
                                key: const Key('blur-refine-focus'),
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.center_focus_strong, size: 14),
                                label: const Text(
                                  'Paint Focus',
                                  style: TextStyle(fontSize: 12),
                                ),
                                selected: refineMode == DepthRefineBrushMode.focus,
                                onSelected: (val) {
                                  HapticFeedback.selectionClick();
                                  ref
                                      .read(lensBlurControllerProvider.notifier)
                                      .setRefineBrushMode(
                                        val
                                            ? DepthRefineBrushMode.focus
                                            : DepthRefineBrushMode.off,
                                      );
                                },
                              ),
                              FilterChip(
                                key: const Key('blur-refine-blur'),
                                visualDensity: VisualDensity.compact,
                                avatar: const Icon(Icons.blur_on, size: 14),
                                label: const Text(
                                  'Paint Blur',
                                  style: TextStyle(fontSize: 12),
                                ),
                                selected: refineMode == DepthRefineBrushMode.blur,
                                onSelected: (val) {
                                  HapticFeedback.selectionClick();
                                  ref
                                      .read(lensBlurControllerProvider.notifier)
                                      .setRefineBrushMode(
                                        val
                                            ? DepthRefineBrushMode.blur
                                            : DepthRefineBrushMode.off,
                                      );
                                },
                              ),
                            ],
                          );
                        },
                      ),
                      Consumer(
                        builder: (context, ref, _) {
                          final confidence = ref.watch(
                            lensBlurControllerProvider.select((s) => s.depthConfidence),
                          );
                          if (confidence <= 0.0) return const SizedBox.shrink();
                          final isLow = confidence < 0.35;
                          return Tooltip(
                            triggerMode: TooltipTriggerMode.tap,
                            message:
                                'Depth confidence based on scene contrast & subject separation; use Refine Brush if edges look soft.',
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isLow ? Icons.warning_amber_rounded : Icons.auto_awesome,
                                  size: 13,
                                  color: isLow
                                      ? Theme.of(context).colorScheme.error
                                      : Theme.of(context).colorScheme.primary,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  isLow
                                      ? AppStrings.of(context).blurConfidenceLow
                                      : AppStrings.of(context).blurConfidenceReliable((confidence * 100).round()),
                                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.info_outline,
                                  size: 12,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                Consumer(
                  builder: (context, ref, _) {
                    final refineMode = ref.watch(
                      lensBlurControllerProvider.select((s) => s.refineBrushMode),
                    );
                    if (refineMode == DepthRefineBrushMode.off) {
                      return const SizedBox.shrink();
                    }
                    final radius = ref.watch(
                      lensBlurControllerProvider.select((s) => s.refineBrushRadius),
                    );
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: Row(
                        children: [
                          const Text('Brush Size', style: TextStyle(fontSize: 12)),
                          Expanded(
                            child: Slider(
                              key: const Key('blur-refine-radius'),
                              value: radius,
                              min: 0.01,
                              max: 0.25,
                              onChanged: (v) => ref
                                  .read(lensBlurControllerProvider.notifier)
                                  .setRefineBrushRadius(v),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const Key('blur-refine-edges-btn'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                            ),
                            onPressed: () {
                              final bytes = ref.read(activeImageBytesProvider);
                              if (bytes != null) {
                                HapticFeedback.selectionClick();
                                ref
                                    .read(lensBlurControllerProvider.notifier)
                                    .refineDepthEdges(bytes);
                              }
                            },
                            icon: const Icon(Icons.auto_fix_high, size: 14),
                            label: const Text('Snap Edges', style: TextStyle(fontSize: 11)),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                Consumer(
                  builder: (context, ref, _) {
                    final confidence = ref.watch(
                      lensBlurControllerProvider.select((s) => s.depthConfidence),
                    );
                    // Low-confidence banner with gradient mode switch: confidence < 0.35
                    if (confidence > 0.0 && confidence < 0.35) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        child: Container(
                          key: const Key('low-confidence-banner'), // low confidence banner
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.orange.shade100,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.orange.shade300),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.warning, color: Colors.orange, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  AppStrings.of(context).blurLowConfidence,
                                  style: TextStyle(color: Colors.orange.shade900, fontSize: 12),
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  notifier.update(Parameter.blurEnabled, 0.0);
                                  notifier.commit(label: 'Switch to Gradient');
                                },
                                child: Text(AppStrings.of(context).blurSwitchToGradient),
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  },
                ),
                Consumer(
                  builder: (context, ref, _) {
                    final visualizer = ref.watch(
                      lensBlurControllerProvider.select((s) => s.showDepthVisualizer),
                    );
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: ProToggleRow(
                        key: const Key('blur-depth-visualizer-toggle'),
                        compact: true,
                        icon: Icons.layers_outlined,
                        title: AppStrings.of(context).blurDepthVisualizer,
                        subtitle: AppStrings.of(context).blurDepthVisualizerSubtitle,
                        value: visualizer,
                        onChanged: (val) {
                          ref.read(lensBlurControllerProvider.notifier).toggleDepthVisualizer(val);
                        },
                      ),
                    );
                  },
                ),
                const _ParamPad(Parameter.blurAmount),
                const FocusRangeBar(),
                const _ParamPad(Parameter.blurFocalPoint),
                const _ParamPad(Parameter.blurFocalRange),
              ],
            ],
          ),
          if (blurEnabled) ...[
            ExpansionTile(
              initiallyExpanded: false, // Collapsed by default to save space!
              title: _PanelTitle(AppStrings.of(context).blurSectionBokehShape),
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (label, shape, amt, boost) in const [
                        ('Helios 44-2 Swirl', BokehShape.swirl, 0.72, 0.45),
                        ('Petzval Brass', BokehShape.catsEye, 0.80, 0.55),
                        ('Trioplan Bubble', BokehShape.soapBubble, 0.75, 0.60),
                        ('Industar 6-Blade', BokehShape.hexagon, 0.60, 0.30),
                        ('50mm f/1.4', BokehShape.circle, 0.65, 0.35),
                      ])
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            notifier.setBlurBokehShape(shape.index);
                            notifier.update(Parameter.blurAmount, amt);
                            notifier.update(Parameter.blurBokehBoost, boost);
                            notifier.commit(label: label);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: shape == currentShape
                                  ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.16)
                                  : Theme.of(context).colorScheme.surfaceContainerHigh.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: shape == currentShape
                                    ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.85)
                                    : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.45),
                                width: 0.75,
                              ),
                            ),
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: shape == currentShape
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: shape == currentShape
                                    ? Theme.of(context).colorScheme.primary
                                    : Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final shape in BokehShape.values)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            notifier.setBlurBokehShape(shape.index);
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 140),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: shape == currentShape
                                  ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.16)
                                  : Theme.of(context).colorScheme.surfaceContainerHigh.withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: shape == currentShape
                                    ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.85)
                                    : Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.45),
                                width: 0.75,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _bokehIcon(shape),
                                  size: 13,
                                  color: shape == currentShape
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  shape.label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: shape == currentShape
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: shape == currentShape
                                        ? Theme.of(context).colorScheme.primary
                                        : Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const _ParamPad(Parameter.blurBokehBoost),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

IconData _bokehIcon(BokehShape shape) => switch (shape) {
      BokehShape.circle => Icons.circle_outlined,
      BokehShape.pentagon => Icons.pentagon_outlined,
      BokehShape.hexagon => Icons.hexagon_outlined,
      BokehShape.septagon => Icons.filter_tilt_shift,
      BokehShape.catsEye => Icons.remove_red_eye_outlined,
      BokehShape.soapBubble => Icons.bubble_chart_outlined,
      BokehShape.swirl => Icons.cyclone,
    };

/// Uppercase section title used inside BlurControls ExpansionTiles.
class _PanelTitle extends StatelessWidget {
  const _PanelTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          letterSpacing: 1.2,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      );
}

/// Shared subject-detection flow used both when blur is first enabled and
/// when the user taps "Re-run Subject Focus". Avoids duplicating the
/// consent → detect → apply focal plane → report UX.
Future<void> _applySubjectFocus(BuildContext context, WidgetRef ref) async {
  final strings = AppStrings.of(context);
  final bytes = ref.read(activeImageBytesProvider);
  if (bytes == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(strings.blurNoPhotoFocus)),
      );
    }
    return;
  }

  final consent = await ref.read(aiConsentProvider.notifier).requestConsentDialog(context);
  if (!consent) {
    final notifier = ref.read(recipeControllerProvider.notifier);
    notifier.update(Parameter.blurAmount, 0.45);
    notifier.update(Parameter.blurFocalPoint, 0.40);
    notifier.update(Parameter.blurFocalRange, 0.25);
    notifier.commit(label: 'Lens Blur (center focus)');
    return;
  }

  ref.read(aiMaskInferringProvider.notifier).setInferring(true);
  ref.read(aiMaskStatusMessageProvider.notifier).setMessage(
      strings.blurFindingSubject);

    try {
    final detector = ref.read(subjectDetectorProvider);
    final subject = await detector(bytes);
    await ref.read(lensBlurControllerProvider.notifier).analyzeDepth(bytes);
    final blurState = ref.read(lensBlurControllerProvider);
    double focalPoint = 0.35;
    double focalRange = subject != null
        ? (subject.ry * 0.90).clamp(0.12, 0.35)
        : 0.25;

    final depth = blurState.cachedDepth;
    final dw = blurState.depthWidth;
    final dh = blurState.depthHeight;

    // Multi-person group portrait: if YuNet detects >1 face, span focal range
    // across [min_face_depth, max_face_depth] + margin so every person stays sharp.
    var usedGroupFocus = false;
    if (AxEngine.isNativeInitialized &&
        depth != null &&
        dw > 0 &&
        dh > 0 &&
        depth.length == dw * dh) {
      try {
        final decoded = await AxEngine.decodeAnalysisProxy(bytes);
        final faces = await AxEngine.detectFaces(
          decoded.rgba,
          width: decoded.width,
          height: decoded.height,
        );
        if (faces.length > 1) {
          var minFaceDepth = double.infinity;
          var maxFaceDepth = double.negativeInfinity;
          var validFaces = 0;
          for (final face in faces) {
            final px = (face.cx.clamp(0.0, 1.0) * (dw - 1)).round();
            final py = (face.cy.clamp(0.0, 1.0) * (dh - 1)).round();
            final box = <double>[];
            for (var dy = -2; dy <= 2; dy++) {
              for (var dx = -2; dx <= 2; dx++) {
                final sx = (px + dx).clamp(0, dw - 1);
                final sy = (py + dy).clamp(0, dh - 1);
                box.add(depth[sy * dw + sx].clamp(0.0, 1.0));
              }
            }
            box.sort();
            final med = box[box.length ~/ 2];
            if (med < minFaceDepth) minFaceDepth = med;
            if (med > maxFaceDepth) maxFaceDepth = med;
            validFaces++;
          }
          if (validFaces > 1) {
            focalPoint = ((minFaceDepth + maxFaceDepth) * 0.5).clamp(0.0, 1.0);
            focalRange = ((maxFaceDepth - minFaceDepth) + 0.14).clamp(0.12, 0.75);
            ref
                .read(lensBlurControllerProvider.notifier)
                .setFocusCoordinateOnly(faces.first.cx, faces.first.cy);
            usedGroupFocus = true;
          }
        }
      } catch (e, st) {
        axLog(
          LogDomain.engine,
          'Multi-face group focus fallback: $e',
          level: LogLevel.debug,
          stack: st.toString(),
        );
      }
    }

    if (!usedGroupFocus && subject != null) {
      ref
          .read(lensBlurControllerProvider.notifier)
          .setFocusCoordinateOnly(subject.cx, subject.cy);
      if (depth != null && dw > 0 && dh > 0 && depth.length == dw * dh) {
        final px = (subject.cx.clamp(0.0, 1.0) * (dw - 1)).round();
        final py = (subject.cy.clamp(0.0, 1.0) * (dh - 1)).round();
        focalPoint = depth[py * dw + px].clamp(0.0, 1.0);
      } else {
        focalPoint = (0.25 + 0.40 * subject.cy).clamp(0.15, 0.80);
      }
    }

    final notifier = ref.read(recipeControllerProvider.notifier);
    final recipe = ref.read(recipeControllerProvider).recipe;

    HapticFeedback.selectionClick();
    if (recipe.blurAmount < 0.20) {
      notifier.update(Parameter.blurAmount, 0.45);
    }
    notifier.update(Parameter.blurFocalPoint, focalPoint);
    notifier.update(Parameter.blurFocalRange, focalRange);
    notifier.commit(label: 'Subject-focused lens blur');

    if (context.mounted) {
      if (subject == null) {
        await showDialog<void>(
          context: context,
          builder: (dialogCtx) => AlertDialog(
            icon: Icon(
              Icons.info_outline,
              color: Theme.of(dialogCtx).colorScheme.primary,
            ),
            title: Text(strings.blurNoSubjectTitle),
            content: Text(strings.blurNoSubjectBody),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: Text(strings.ok),
              ),
            ],
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              strings.blurSubjectFocusPlaced(
                (focalPoint * 100).round(),
                (focalRange * 100).round(),
              ),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  } catch (error, stackTrace) {
    debugPrint('Subject focus detection error: $error\n$stackTrace');
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.blurSubjectNotDetected),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  } finally {
    if (context.mounted) {
      ref.read(aiMaskInferringProvider.notifier).setInferring(false);
      ref.read(aiMaskStatusMessageProvider.notifier).setMessage(null);
    }
  }
}

/// Pads a ParameterControl with tight 12px horizontal, 2px vertical spacing.
class _ParamPad extends StatelessWidget {
  const _ParamPad(this.param);
  final Parameter param;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: ParameterControl(parameter: param),
      );
}

/// Custom painter for interactive focus ring showing focal point and depth-of-field range.
class FocusRingPainter extends CustomPainter {
  const FocusRingPainter({
    required this.focalPoint,
    required this.focalRange,
    this.center = const Offset(100, 100),
  });

  final double focalPoint;
  final double focalRange;
  final Offset center;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final maxR = (size.shortestSide / 2) * 0.9;
    final innerR = (maxR * focalPoint).clamp(8.0, maxR);
    final outerR = (innerR + maxR * focalRange).clamp(innerR + 6.0, maxR);

    final innerPaint = Paint()
      ..color = const Color(0xFF26C6DA)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    final outerPaint = Paint()
      ..color = const Color(0xFFFFB300)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    canvas.drawCircle(c, innerR, innerPaint);
    canvas.drawCircle(c, outerR, outerPaint);
  }

  @override
  bool shouldRepaint(covariant FocusRingPainter oldDelegate) =>
      oldDelegate.focalPoint != focalPoint || oldDelegate.focalRange != focalRange;
}

/// Interactive focus ring widget: dragging the outer ring perimeter changes focal range.
class FocusRingWidget extends ConsumerStatefulWidget {
  const FocusRingWidget({super.key, this.size = 200.0});

  final double size;

  @override
  ConsumerState<FocusRingWidget> createState() => _FocusRingWidgetState();
}

class _FocusRingWidgetState extends ConsumerState<FocusRingWidget> {
  final EditActivityHandle _activity = EditActivityHandle();

  @override
  void dispose() {
    _activity.end();
    super.dispose();
  }

  void _applyPosition(Offset localPosition) {
    final center = Offset(widget.size / 2, widget.size / 2);
    final maxRadius = widget.size / 2;
    final offset = localPosition - center;
    final r = offset.distance;
    final newRange = (r / maxRadius).clamp(0.05, 0.75);
    // Angle around the ring determines the focal depth plane (near↔far).
    final angle = offset.direction; // [-pi, pi]
    final newPoint = (angle / (2 * math.pi) + 0.5) % 1.0;
    final notifier = ref.read(recipeControllerProvider.notifier);
    notifier.update(Parameter.blurFocalPoint, newPoint);
    notifier.update(Parameter.blurFocalRange, newRange);
  }

  @override
  Widget build(BuildContext context) {
    final focalPoint = ref.watch(recipeControllerProvider.select((s) => s.recipe.blurFocalPoint));
    final focalRange = ref.watch(recipeControllerProvider.select((s) => s.recipe.blurFocalRange));
    final center = Offset(widget.size / 2, widget.size / 2);

    return Semantics(
      label: 'Focus Ring Controller',
      slider: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (details) {
          HapticFeedback.selectionClick();
          _activity.begin(context);
          _applyPosition(details.localPosition);
        },
        onPanUpdate: (details) => _applyPosition(details.localPosition),
        onPanEnd: (_) {
          _activity.end();
          ref.read(recipeControllerProvider.notifier).commit(label: 'Focus Ring');
        },
        onPanCancel: () {
          _activity.end();
          ref.read(recipeControllerProvider.notifier).commit(label: 'Focus Ring');
        },
        child: CustomPaint(
          size: Size(widget.size, widget.size),
          painter: FocusRingPainter(
            focalPoint: focalPoint,
            focalRange: focalRange,
            center: center,
          ),
        ),
      ),
    );
  }
}
