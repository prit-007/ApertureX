import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../edit/active_image.dart';
import '../../edit/crop_math.dart';
import '../../edit/recipe.dart' show fullCrop;
import '../../edit/recipe_controller.dart';
import '../../edit/upright_mode.dart';
import '../../engine/engine.dart';
import '../../l10n/app_strings.dart';
import 'guided_upright_overlay.dart';
import 'precision_rotation_dial.dart';
import 'pro_controls.dart';

enum GeometrySubTab {
  straighten,
  transform,
  perspective,
}

class _GeometryParams {
  const _GeometryParams({
    required this.crop,
    required this.flipH,
    required this.flipV,
    required this.straighten,
    required this.perspectiveX,
    required this.perspectiveY,
    required this.skewX,
    required this.skewY,
    this.vertical = 0.0,
    this.horizontal = 0.0,
    this.aspect = 0.0,
    this.scale = 1.0,
    this.offsetX = 0.0,
    this.offsetY = 0.0,
  });

  final List<double> crop;
  final bool flipH;
  final bool flipV;
  final double straighten;
  final double perspectiveX;
  final double perspectiveY;
  final double skewX;
  final double skewY;
  final double vertical;
  final double horizontal;
  final double aspect;
  final double scale;
  final double offsetX;
  final double offsetY;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _GeometryParams &&
          runtimeType == other.runtimeType &&
          listEquals(crop, other.crop) &&
          flipH == other.flipH &&
          flipV == other.flipV &&
          straighten == other.straighten &&
          perspectiveX == other.perspectiveX &&
          perspectiveY == other.perspectiveY &&
          skewX == other.skewX &&
          skewY == other.skewY &&
          vertical == other.vertical &&
          horizontal == other.horizontal &&
          aspect == other.aspect &&
          scale == other.scale &&
          offsetX == other.offsetX &&
          offsetY == other.offsetY;

  @override
  int get hashCode => Object.hash(
        Object.hashAll(crop),
        flipH,
        flipV,
        straighten,
        perspectiveX,
        perspectiveY,
        skewX,
        skewY,
        vertical,
        horizontal,
        aspect,
        scale,
        offsetX,
        offsetY,
      );
}

/// Geometry controls: aspect crop, rotate (90°), flip, straighten, perspective & skew.
/// Writes to the shared recipe; the transform is non-destructive.
class GeometryControls extends ConsumerWidget {
  const GeometryControls({super.key, this.subTab});

  final GeometrySubTab? subTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final geo = ref.watch(
      recipeControllerProvider.select(
        (s) => _GeometryParams(
          crop: s.recipe.crop,
          flipH: s.recipe.flipH,
          flipV: s.recipe.flipV,
          straighten: s.recipe.straighten,
          perspectiveX: s.recipe.perspectiveX,
          perspectiveY: s.recipe.perspectiveY,
          skewX: s.recipe.skewX,
          skewY: s.recipe.skewY,
          vertical: s.recipe.vertical,
          horizontal: s.recipe.horizontal,
          aspect: s.recipe.aspect,
          scale: s.recipe.scale,
          offsetX: s.recipe.offsetX,
          offsetY: s.recipe.offsetY,
        ),
      ),
    );
    final notifier = ref.read(recipeControllerProvider.notifier);

    final autoStraightenBtn = FilledButton.tonalIcon(
      key: const Key('geometry-auto-straighten'),
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        backgroundColor: scheme.primary.withValues(alpha: 0.15),
        foregroundColor: scheme.primary,
        side: BorderSide(color: scheme.primary.withValues(alpha: 0.4)),
      ),
      onPressed: () async {
        final bytes = ref.read(activeImageBytesProvider);
        if (bytes == null) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppStrings.of(context).geometryNoPhotoStraighten)),
          );
          return;
        }
        try {
          final decoded = await AxEngine.decodeAnalysisProxy(bytes);
          final angle = await AxEngine.detectStraightenAngle(
            decoded.rgba,
            width: decoded.width,
            height: decoded.height,
          );
          if (angle.abs() >= 0.1) {
            HapticFeedback.selectionClick();
            notifier.setStraighten(angle.clamp(-45.0, 45.0));
            notifier.commit(label: 'Auto Straighten');
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Straightened by ${angle > 0 ? '+' : ''}${angle.toStringAsFixed(1)}°',
                  ),
                  duration: const Duration(seconds: 1),
                ),
              );
            }
          } else if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppStrings.of(context).geometryHorizonStraight),
                duration: const Duration(seconds: 1),
              ),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(AppStrings.of(context).geometryStraightenFailed(e.toString()))),
            );
          }
        }
      },
      icon: const Icon(Icons.auto_fix_high, size: 16),
      label: Text(AppStrings.of(context).geometryAuto, style: const TextStyle(fontWeight: FontWeight.w600)),
    );

    final autoUprightBtn = FilledButton.tonalIcon(
      key: const Key('geometry-auto-upright'),
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        backgroundColor: scheme.secondary.withValues(alpha: 0.15),
        foregroundColor: scheme.secondary,
        side: BorderSide(color: scheme.secondary.withValues(alpha: 0.4)),
      ),
      onPressed: () async {
        final bytes = ref.read(activeImageBytesProvider);
        if (bytes == null) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppStrings.of(context).geometryNoPhotoUpright)),
          );
          return;
        }
        try {
          final decoded = await AxEngine.decodeAnalysisProxy(bytes);
          final upright = await AxEngine.detectUpright(
            decoded.rgba,
            width: decoded.width,
            height: decoded.height,
          );
          final hasStraighten = upright.straightenAngle.abs() >= 0.1;
          final hasPerspective = upright.verticalPerspective.abs() >= 0.02;
          if (hasStraighten || hasPerspective) {
            HapticFeedback.selectionClick();
            if (hasStraighten) {
              notifier.setStraighten(upright.straightenAngle.clamp(-45.0, 45.0));
            }
            if (hasPerspective) {
              notifier.setPerspectiveY(upright.verticalPerspective.clamp(-1.0, 1.0));
            }
            notifier.commit(label: 'Auto Upright');
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Upright: ${upright.straightenAngle > 0 ? '+' : ''}${upright.straightenAngle.toStringAsFixed(1)}° straighten, ${(upright.verticalPerspective * 100).toStringAsFixed(0)}% vert perspective',
                  ),
                  duration: const Duration(seconds: 2),
                ),
              );
            }
          } else if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppStrings.of(context).geometryAlreadyAligned),
                duration: const Duration(seconds: 1),
              ),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(AppStrings.of(context).geometryUprightFailed(e.toString()))),
            );
          }
        }
      },
      icon: const Icon(Icons.architecture, size: 16),
      label: Text(AppStrings.of(context).geometryUpright, style: const TextStyle(fontWeight: FontWeight.w600)),
    );

    final autoFrameBtn = FilledButton.tonalIcon(
      key: const Key('geometry-auto-frame'),
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        backgroundColor: scheme.tertiary.withValues(alpha: 0.15),
        foregroundColor: scheme.tertiary,
        side: BorderSide(color: scheme.tertiary.withValues(alpha: 0.4)),
      ),
      onPressed: () async {
        final bytes = ref.read(activeImageBytesProvider);
        if (bytes == null) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(AppStrings.of(context).geometryNoPhotoFrame)),
          );
          return;
        }
        try {
          final decoded = await AxEngine.decodeAnalysisProxy(bytes);
          // Try YuNet face detection first for portrait composition priority
          final face = await AxEngine.detectFace(
            decoded.rgba,
            width: decoded.width,
            height: decoded.height,
          );
          final subject = face != null
              ? null
              : await AxEngine.detectSubject(
                  decoded.rgba,
                  width: decoded.width,
                  height: decoded.height,
                );
          final cx = face?.cx ?? subject?.cx;
          final cy = face?.cy ?? subject?.cy;
          final rx = face != null ? face.rx * 1.3 : subject?.rx;
          final ry = face != null ? face.ry * 1.5 : subject?.ry;
          if (cx == null || cy == null || rx == null || ry == null) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppStrings.of(context).geometryNoSubject),
              ),
              );
            }
            return;
          }
          final crop = calculateAutoFrameCrop(
            cx: cx,
            cy: cy,
            rx: rx,
            ry: ry,
          );
          notifier.applyCrop(crop: crop);
          notifier.commit(label: face != null ? 'Auto Frame (Face Portrait)' : 'Auto Frame (Rule of Thirds)');
          HapticFeedback.lightImpact();
          if (context.mounted) {
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(face != null
                    ? 'Auto-framed portrait composition (Face Priority)'
                    : 'Auto-framed composition (Rule of Thirds)'),
              ),
            );
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(AppStrings.of(context).geometryFrameFailed(e.toString()))),
            );
          }
        }
      },
      icon: const Icon(Icons.crop_rotate, size: 16),
      label: Text(AppStrings.of(context).geometryAutoFrame, style: const TextStyle(fontWeight: FontWeight.w600)),
    );

    // Aspect Ratio Presets
    void applyAspect(double? aspect) {
      HapticFeedback.selectionClick();
      if (aspect == null || aspect <= 0) {
        notifier.applyCrop(crop: fullCrop);
        return;
      }
      double l = 0, t = 0, r = 1, b = 1;
      if (aspect >= 1.0) {
        final h = (1.0 / aspect).clamp(0.1, 1.0);
        t = (1.0 - h) / 2.0;
        b = t + h;
      } else {
        final w = aspect.clamp(0.1, 1.0);
        l = (1.0 - w) / 2.0;
        r = l + w;
      }
      notifier.applyCrop(crop: [l, t, r, b]);
    }

    final isCurrentlyFullCrop = isFullCrop(geo.crop);
    final cropW = (geo.crop[2] - geo.crop[0]).abs();
    final cropH = (geo.crop[3] - geo.crop[1]).abs();
    final currentAspect = cropH > 1e-4 ? cropW / cropH : 1.0;

    bool matchesAspect(double target) =>
        !isCurrentlyFullCrop && (currentAspect - target).abs() < 0.025;

    final hasAnyGeometryEdit = !isCurrentlyFullCrop ||
        geo.flipH ||
        geo.flipV ||
        geo.straighten.abs() >= 0.05 ||
        geo.perspectiveX.abs() >= 0.005 ||
        geo.perspectiveY.abs() >= 0.005 ||
        geo.skewX.abs() >= 0.005 ||
        geo.skewY.abs() >= 0.005 ||
        geo.vertical.abs() >= 0.005 ||
        geo.horizontal.abs() >= 0.005 ||
        geo.aspect.abs() >= 0.005 ||
        (geo.scale - 1.0).abs() >= 0.005 ||
        geo.offsetX.abs() >= 0.005 ||
        geo.offsetY.abs() >= 0.005;

    final aspectPresets = SizedBox(
      height: 34,
      child: ListView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: Insets.sm),
        children: [
          _AspectChip(
            label: 'Free',
            isSelected: isCurrentlyFullCrop,
            onTap: () => applyAspect(null),
            scheme: scheme,
          ),
          _AspectChip(
            label: '1:1',
            isSelected: matchesAspect(1.0),
            onTap: () => applyAspect(1.0),
            scheme: scheme,
          ),
          _AspectChip(
            label: '4:5',
            isSelected: matchesAspect(4.0 / 5.0),
            onTap: () => applyAspect(4.0 / 5.0),
            scheme: scheme,
          ),
          _AspectChip(
            label: '4:3',
            isSelected: matchesAspect(4.0 / 3.0),
            onTap: () => applyAspect(4.0 / 3.0),
            scheme: scheme,
          ),
          _AspectChip(
            label: '3:2',
            isSelected: matchesAspect(3.0 / 2.0),
            onTap: () => applyAspect(3.0 / 2.0),
            scheme: scheme,
          ),
          _AspectChip(
            label: '2:3',
            isSelected: matchesAspect(2.0 / 3.0),
            onTap: () => applyAspect(2.0 / 3.0),
            scheme: scheme,
          ),
          _AspectChip(
            label: '16:9',
            isSelected: matchesAspect(16.0 / 9.0),
            onTap: () => applyAspect(16.0 / 9.0),
            scheme: scheme,
          ),
          _AspectChip(
            label: '9:16',
            isSelected: matchesAspect(9.0 / 16.0),
            onTap: () => applyAspect(9.0 / 16.0),
            scheme: scheme,
          ),
          _AspectChip(
            label: '2.39:1',
            isSelected: matchesAspect(2.39),
            onTap: () => applyAspect(2.39),
            scheme: scheme,
          ),
          if (!isCurrentlyFullCrop)
            _AspectChip(
              label: 'Swap W↔H',
              isSelected: false,
              onTap: () => applyAspect(1.0 / currentAspect),
              scheme: scheme,
            ),
          if (hasAnyGeometryEdit)
            _AspectChip(
              label: 'Reset All',
              isSelected: false,
              onTap: () {
                HapticFeedback.selectionClick();
                notifier.applyCrop(
                  crop: fullCrop,
                  flipH: false,
                );
                if (geo.flipV) notifier.toggleFlipV();
                notifier.setStraighten(0.0);
                notifier.setPerspectiveX(0.0);
                notifier.setPerspectiveY(0.0);
                notifier.setSkewX(0.0);
                notifier.setSkewY(0.0);
                notifier.setVertical(0.0);
                notifier.setHorizontal(0.0);
                notifier.setAspect(0.0);
                notifier.setScale(1.0);
                notifier.setOffsetX(0.0);
                notifier.setOffsetY(0.0);
                notifier.commit(label: 'Reset Geometry');
              },
              scheme: scheme,
            ),
        ],
      ),
    );

    final transformButtons = Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: WrapAlignment.center,
      children: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
          ),
          onPressed: () {
            HapticFeedback.selectionClick();
            notifier.rotate(-1);
            notifier.commit(label: 'Rotate');
          },
          icon: const Icon(Icons.rotate_90_degrees_ccw, size: 16),
          label: Text(AppStrings.of(context).geometryFlipLeft),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
          ),
          onPressed: () {
            HapticFeedback.selectionClick();
            notifier.rotate(1);
            notifier.commit(label: 'Rotate');
          },
          icon: const Icon(Icons.rotate_90_degrees_cw, size: 16),
          label: Text(AppStrings.of(context).geometryFlipRight),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
            backgroundColor: geo.flipH ? scheme.primary.withValues(alpha: 0.15) : null,
            foregroundColor: geo.flipH ? scheme.primary : null,
          ),
          onPressed: () {
            HapticFeedback.selectionClick();
            notifier.toggleFlipH();
            notifier.commit(label: 'Flip H');
          },
          icon: const Icon(Icons.flip, size: 16),
          label: Text(AppStrings.of(context).geometryFlipH),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
            backgroundColor: geo.flipV ? scheme.primary.withValues(alpha: 0.15) : null,
            foregroundColor: geo.flipV ? scheme.primary : null,
          ),
          onPressed: () {
            HapticFeedback.selectionClick();
            notifier.toggleFlipV();
            notifier.commit(label: 'Flip V');
          },
          icon: const Icon(Icons.flip_camera_android, size: 16),
          label: Text(AppStrings.of(context).geometryFlipV),
        ),
      ],
    );

    final straightenSection = Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              autoStraightenBtn,
              const SizedBox(width: 8),
              autoUprightBtn,
              const SizedBox(width: 8),
              autoFrameBtn,
              const SizedBox(width: 8),
              if (geo.straighten.abs() >= 0.05)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    notifier.setStraighten(0.0);
                    notifier.commit(label: 'Reset Straighten');
                  },
                  icon: const Icon(Icons.refresh, size: 14),
                  label: Text('${geo.straighten > 0 ? '+' : ''}${geo.straighten.toStringAsFixed(1)}°'),
                ),
            ],
          ),
        ),
        const PrecisionRotationDial(),
      ],
    );

    Widget geoSliderRow({
      required String label,
      required double value,
      required ValueChanged<double> onChanged,
      required VoidCallback onChangeEnd,
      required VoidCallback onReset,
    }) {
      final isModified = value.abs() > 0.005;
      return Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: isModified ? scheme.primary : scheme.onSurfaceVariant,
                fontWeight: isModified ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: ProScrubTrack(
              value: value.clamp(-1.0, 1.0),
              min: -1.0,
              max: 1.0,
              defaultValue: 0.0,
              height: 28,
              onChanged: onChanged,
              onChangeEnd: (_) => onChangeEnd(),
              onReset: onReset,
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: onReset,
            child: Container(
              width: 50,
              alignment: Alignment.centerRight,
              child: Text(
                '${value >= 0 ? '+' : ''}${value.toStringAsFixed(2)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: isModified ? scheme.primary : scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      );
    }

    final perspectiveSection = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final mode in UprightMode.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ActionChip(
                      key: Key('geometry-upright-${mode.name}'),
                      label: Text(
                        switch (mode) {
                          UprightMode.off => AppStrings.of(context).uprightOff,
                          UprightMode.auto => AppStrings.of(context).uprightAuto,
                          UprightMode.guided => AppStrings.of(context).uprightGuided,
                          UprightMode.level => AppStrings.of(context).uprightLevel,
                          UprightMode.vertical => AppStrings.of(context).uprightVertical,
                          UprightMode.full => AppStrings.of(context).uprightFull,
                        },
                        style: const TextStyle(fontSize: 11),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () async {
                        HapticFeedback.selectionClick();
                        if (mode == UprightMode.guided) {
                          await GuidedUprightDialog.show(context);
                          return;
                        }
                        if (mode == UprightMode.off) {
                          notifier.setStraighten(0.0);
                          notifier.setPerspectiveX(0.0);
                          notifier.setPerspectiveY(0.0);
                          notifier.commit(label: 'Upright Off');
                          return;
                        }
                        final bytes = ref.read(activeImageBytesProvider);
                        if (bytes == null) return;
                        final decoded = await AxEngine.decodeAnalysisProxy(bytes);
                        final upright = await AxEngine.detectUpright(
                          decoded.rgba,
                          width: decoded.width,
                          height: decoded.height,
                        );
                        await AxEngine.composeUprightManual(
                          mode: mode.index,
                          width: decoded.width,
                          height: decoded.height,
                          rotateDeg: upright.straightenAngle,
                          vertical: upright.verticalPerspective,
                          horizontal: upright.horizontalPerspective,
                        );
                        if (mode == UprightMode.level || mode == UprightMode.auto || mode == UprightMode.full) {
                          notifier.setStraighten(upright.straightenAngle.clamp(-45.0, 45.0));
                        }
                        if (mode == UprightMode.vertical || mode == UprightMode.auto || mode == UprightMode.full) {
                          notifier.setPerspectiveY(upright.verticalPerspective.clamp(-1.0, 1.0));
                        }
                        notifier.commit(label: 'Upright ${mode.name}');
                        if (AxEngine.isNativeInitialized) {
                          AxEngine.cropFrame(0).then(
                            (_) {},
                            onError: (Object e, StackTrace st) {
                              axLog(
                                LogDomain.engine,
                                'cropFrame query failed after upright',
                                level: LogLevel.warning,
                                error: e.toString(),
                                stack: st.toString(),
                              );
                            },
                          );
                          AxEngine.viewGeometry(0).then(
                            (_) {},
                            onError: (Object e, StackTrace st) {
                              axLog(
                                LogDomain.engine,
                                'viewGeometry query failed after upright',
                                level: LogLevel.warning,
                                error: e.toString(),
                                stack: st.toString(),
                              );
                            },
                          );
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          geoSliderRow(
            label: 'Perspective X',
            value: geo.perspectiveX,
            onChanged: (v) => notifier.setPerspectiveX(v),
            onChangeEnd: () => notifier.commit(label: 'Perspective X'),
            onReset: () {
              notifier.setPerspectiveX(0.0);
              notifier.commit(label: 'Reset Perspective X');
            },
          ),
          geoSliderRow(
            label: 'Perspective Y',
            value: geo.perspectiveY,
            onChanged: (v) => notifier.setPerspectiveY(v),
            onChangeEnd: () => notifier.commit(label: 'Perspective Y'),
            onReset: () {
              notifier.setPerspectiveY(0.0);
              notifier.commit(label: 'Reset Perspective Y');
            },
          ),
          geoSliderRow(
            label: 'Skew X',
            value: geo.skewX,
            onChanged: (v) => notifier.setSkewX(v),
            onChangeEnd: () => notifier.commit(label: 'Skew X'),
            onReset: () {
              notifier.setSkewX(0.0);
              notifier.commit(label: 'Reset Skew X');
            },
          ),
          geoSliderRow(
            label: 'Skew Y',
            value: geo.skewY,
            onChanged: (v) => notifier.setSkewY(v),
            onChangeEnd: () => notifier.commit(label: 'Skew Y'),
            onReset: () {
              notifier.setSkewY(0.0);
              notifier.commit(label: 'Reset Skew Y');
            },
          ),
        ],
      ),
    );

    if (subTab == GeometrySubTab.straighten) {
      return straightenSection;
    } else if (subTab == GeometrySubTab.transform) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: autoFrameBtn,
            ),
            aspectPresets,
            const SizedBox(height: 8),
            transformButtons,
            const SizedBox(height: 8),
            geoSliderRow(
              label: 'Manual Vertical',
              value: geo.vertical,
              onChanged: (v) => notifier.setVertical(v),
              onChangeEnd: () => notifier.commit(label: 'Manual Vertical'),
              onReset: () {
                notifier.setVertical(0.0);
                notifier.commit(label: 'Reset Manual Vertical');
              },
            ),
            geoSliderRow(
              label: 'Manual Horizontal',
              value: geo.horizontal,
              onChanged: (v) => notifier.setHorizontal(v),
              onChangeEnd: () => notifier.commit(label: 'Manual Horizontal'),
              onReset: () {
                notifier.setHorizontal(0.0);
                notifier.commit(label: 'Reset Manual Horizontal');
              },
            ),
            geoSliderRow(
              label: 'Manual Aspect',
              value: geo.aspect,
              onChanged: (v) => notifier.setAspect(v),
              onChangeEnd: () => notifier.commit(label: 'Manual Aspect'),
              onReset: () {
                notifier.setAspect(0.0);
                notifier.commit(label: 'Reset Manual Aspect');
              },
            ),
            geoSliderRow(
              label: 'Manual Offset X',
              value: geo.offsetX,
              onChanged: (v) => notifier.setOffsetX(v),
              onChangeEnd: () => notifier.commit(label: 'Manual Offset X'),
              onReset: () {
                notifier.setOffsetX(0.0);
                notifier.commit(label: 'Reset Manual Offset X');
              },
            ),
            geoSliderRow(
              label: 'Manual Offset Y',
              value: geo.offsetY,
              onChanged: (v) => notifier.setOffsetY(v),
              onChangeEnd: () => notifier.commit(label: 'Manual Offset Y'),
              onReset: () {
                notifier.setOffsetY(0.0);
                notifier.commit(label: 'Reset Manual Offset Y');
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                children: [
                  const SizedBox(height: 8),
                  Slider(
                    value: geo.scale,
                    min: 0.5,
                    max: 2.0,
                    divisions: 30,
                    label: geo.scale.toStringAsFixed(2),
                    onChanged: (v) => notifier.setScale(v),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    } else if (subTab == GeometrySubTab.perspective) {
      return perspectiveSection;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Aspect Presets
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: aspectPresets,
        ),
        const SizedBox(height: 4),

        // Transform Buttons Card
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Container(
            padding: const EdgeInsets.all(Insets.sm),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(Radii.md),
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
            ),
            child: transformButtons,
          ),
        ),

        // Straighten & Dial
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(
            children: [
              straightenSection,
              const SizedBox(height: 8),
              perspectiveSection,
            ],
          ),
        ),
      ],
    );
  }
}

class _AspectChip extends StatelessWidget {
  const _AspectChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.scheme,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: isSelected
                ? scheme.primary.withValues(alpha: 0.2)
                : scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(Radii.pill),
            border: Border.all(
              color: isSelected
                  ? scheme.primary
                  : scheme.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
