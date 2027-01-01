import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../edit/active_image.dart';
import '../../edit/recipe.dart';
import '../../edit/recipe_controller.dart';
import '../../edit/retouch_patch.dart';
import '../../engine/engine.dart';
import '../../l10n/app_strings.dart';
import '../../viewport/canvas_transform.dart';
import 'parameter_slider_row.dart';

/// Currently selected retouch patch index for inspector/editing (null = none).
class SelectedRetouchPatchIndex extends Notifier<int?> {
  @override
  int? build() => null;
  void select(int? index) => state = index;
}

final selectedRetouchPatchIndexProvider =
    NotifierProvider<SelectedRetouchPatchIndex, int?>(
  SelectedRetouchPatchIndex.new,
);

/// Active brush settings for retouching.
class RetouchBrushSettings {
  const RetouchBrushSettings({
    this.mode = RetouchMode.heal,
    this.radius = 0.05,
    this.feather = 0.5,
    this.opacity = 1.0,
  });

  final RetouchMode mode;
  final double radius;
  final double feather;
  final double opacity;

  RetouchBrushSettings copyWith({
    RetouchMode? mode,
    double? radius,
    double? feather,
    double? opacity,
  }) => RetouchBrushSettings(
    mode: mode ?? this.mode,
    radius: radius ?? this.radius,
    feather: feather ?? this.feather,
    opacity: opacity ?? this.opacity,
  );
}

class RetouchBrushNotifier extends Notifier<RetouchBrushSettings> {
  @override
  RetouchBrushSettings build() => const RetouchBrushSettings();

  void setMode(RetouchMode mode) => state = state.copyWith(mode: mode);
  void setRadius(double radius) => state = state.copyWith(radius: radius);
  void setFeather(double feather) => state = state.copyWith(feather: feather);
  void setOpacity(double opacity) => state = state.copyWith(opacity: opacity);
}

final retouchBrushProvider =
    NotifierProvider<RetouchBrushNotifier, RetouchBrushSettings>(
  RetouchBrushNotifier.new,
);

/// Retouch & Blemish Removal Controls (Lightroom Parity).
class RetouchControls extends ConsumerWidget {
  const RetouchControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final patches = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.retouchPatches),
    );
    final redeyeSpots = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.redeyeSpots),
    );
    final notifier = ref.read(recipeControllerProvider.notifier);
    final selectedIndex = ref.watch(selectedRetouchPatchIndexProvider);
    final brush = ref.watch(retouchBrushProvider);
    final brushNotifier = ref.read(retouchBrushProvider.notifier);

    // If a patch is selected, controls edit that patch; otherwise they edit defaults.
    final selectedPatch = (selectedIndex != null &&
            selectedIndex >= 0 &&
            selectedIndex < patches.length)
        ? patches[selectedIndex]
        : null;

    final currentMode = selectedPatch?.mode ?? brush.mode;
    final currentRadius = selectedPatch?.radius ?? brush.radius;
    final currentFeather = selectedPatch?.feather ?? brush.feather;
    final currentOpacity = selectedPatch?.opacity ?? brush.opacity;

    void addSpot(RetouchMode mode) {
      HapticFeedback.selectionClick();
      final transform = ref.read(canvasTransformProvider);
      final centerNorm = transform?.viewportCenterNormalized();
      final double defaultX = centerNorm?.dx ?? 0.5;
      final double defaultY = centerNorm?.dy ?? 0.5;

      final double tx = patches.isEmpty
          ? defaultX
          : ((defaultX + (patches.length * 0.04 - 0.02)) % 0.8 + 0.1);
      final double ty = patches.isEmpty
          ? defaultY
          : ((defaultY + (patches.length * 0.04 - 0.02)) % 0.8 + 0.1);
      final double sx = (tx > 0.5 ? tx - 0.10 : tx + 0.10).clamp(0.05, 0.95);
      final double sy = (ty > 0.5 ? ty - 0.10 : ty + 0.10).clamp(0.05, 0.95);

      final newPatch = RetouchPatch(
        targetX: tx,
        targetY: ty,
        sourceX: sx,
        sourceY: sy,
        radius: brush.radius,
        feather: brush.feather,
        opacity: brush.opacity,
        mode: mode,
      );

      final idx = patches.length;
      notifier.addRetouchPatch(newPatch);
      ref.read(selectedRetouchPatchIndexProvider.notifier).select(idx);
    }

    return Material(
      type: MaterialType.transparency,
      child: ListView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.sm),
        children: [
          // Studio Action Card: add heal/clone points directly
          Container(
            padding: const EdgeInsets.all(Insets.sm),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh.withValues(alpha: 0.45),
              borderRadius: Radii.mdAll,
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: Insets.xs,
                  runSpacing: Insets.xs,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.tonalIcon(
                      key: const Key('retouch-add-remove'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: const Color(0xFFB388FF).withValues(alpha: 0.15),
                        foregroundColor: const Color(0xFFB388FF),
                        side: BorderSide(color: const Color(0xFFB388FF).withValues(alpha: 0.4)),
                        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
                      ),
                      onPressed: () => addSpot(RetouchMode.remove),
                      icon: const Icon(Icons.auto_fix_off_outlined, size: 16),
                      label: Text('${AppStrings.of(context).retouchRemove} +', style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    FilledButton.tonalIcon(
                      key: const Key('retouch-add-heal'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: scheme.primary.withValues(alpha: 0.15),
                        foregroundColor: scheme.primary,
                        side: BorderSide(color: scheme.primary.withValues(alpha: 0.4)),
                        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
                      ),
                      onPressed: () => addSpot(RetouchMode.heal),
                      icon: const Icon(Icons.auto_fix_high, size: 16),
                      label: Text(AppStrings.of(context).retouchHealSpotPlus, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    FilledButton.tonalIcon(
                      key: const Key('retouch-add-clone'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: scheme.secondary.withValues(alpha: 0.15),
                        foregroundColor: scheme.secondary,
                        side: BorderSide(color: scheme.secondary.withValues(alpha: 0.4)),
                        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
                      ),
                      onPressed: () => addSpot(RetouchMode.clone),
                      icon: const Icon(Icons.copy, size: 16),
                      label: Text(AppStrings.of(context).retouchCloneSpotPlus, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    FilledButton.tonalIcon(
                      key: const Key('retouch-add-fill'),
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        backgroundColor: const Color(0xFF64B5F6).withValues(alpha: 0.15),
                        foregroundColor: const Color(0xFF64B5F6),
                        side: BorderSide(color: const Color(0xFF64B5F6).withValues(alpha: 0.4)),
                        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
                      ),
                      onPressed: () => addSpot(RetouchMode.fill),
                      icon: const Icon(Icons.format_color_fill, size: 16),
                      label: Text('${AppStrings.of(context).retouchFill} +', style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    if (selectedPatch != null && selectedIndex != null)
                      OutlinedButton.icon(
                        key: const Key('retouch-reset-source'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
                        ),
                        onPressed: () async {
                          HapticFeedback.selectionClick();
                          final p = selectedPatch;
                          double sx = (p.targetX > 0.5 ? p.targetX - 0.08 : p.targetX + 0.08).clamp(0.05, 0.95);
                          double sy = (p.targetY > 0.5 ? p.targetY - 0.08 : p.targetY + 0.08).clamp(0.05, 0.95);
                          final bytes = ref.read(activeImageBytesProvider);
                          if (bytes != null) {
                            try {
                              final decoded = await AxEngine.decodeAnalysisProxy(bytes);
                              final autoSrc = await AxEngine.retouchAutoSource(
                                decoded.rgba,
                                decoded.width,
                                decoded.height,
                                targetX: p.targetX,
                                targetY: p.targetY,
                                radius: p.radius,
                              );
                              if (autoSrc != null) {
                                sx = autoSrc.x.clamp(0.05, 0.95);
                                sy = autoSrc.y.clamp(0.05, 0.95);
                              }
                            } catch (e, st) {
                              axLog(
                                LogDomain.editor,
                                'retouch auto-source lookup failed; using offset fallback',
                                level: LogLevel.warning,
                                error: e.toString(),
                                stack: st.toString(),
                              );
                            }
                          }
                          notifier.updateRetouchPatchAt(
                            selectedIndex,
                            p.copyWith(sourceX: sx, sourceY: sy),
                          );
                        },
                        icon: const Icon(Icons.replay, size: 16),
                        label: Text(AppStrings.of(context).retouchFindSource),
                      ),
                    if (selectedPatch != null && selectedIndex != null)
                      OutlinedButton.icon(
                        key: const Key('retouch-find-better-source'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
                        ),
                        onPressed: () async {
                          HapticFeedback.selectionClick();
                          final p = selectedPatch;
                          double sx = ((p.sourceX + 0.12) % 0.8 + 0.1).clamp(0.05, 0.95);
                          double sy = ((p.sourceY + 0.08) % 0.8 + 0.1).clamp(0.05, 0.95);
                          final bytes = ref.read(activeImageBytesProvider);
                          if (bytes != null) {
                            try {
                              final decoded = await AxEngine.decodeAnalysisProxy(bytes);
                              final nextSrc = await AxEngine.retouchAutoSource(
                                decoded.rgba,
                                decoded.width,
                                decoded.height,
                                targetX: p.targetX,
                                targetY: p.targetY,
                                radius: p.radius,
                                avoidX: p.sourceX,
                                avoidY: p.sourceY,
                              );
                              if (nextSrc != null) {
                                sx = nextSrc.x.clamp(0.05, 0.95);
                                sy = nextSrc.y.clamp(0.05, 0.95);
                              }
                            } catch (e, st) {
                              axLog(
                                LogDomain.editor,
                                'retouch find-better-source failed; using stepped fallback',
                                level: LogLevel.warning,
                                error: e.toString(),
                                stack: st.toString(),
                              );
                            }
                          }
                          notifier.updateRetouchPatchAt(
                            selectedIndex,
                            p.copyWith(sourceX: sx, sourceY: sy),
                          );
                        },
                        icon: const Icon(Icons.auto_awesome, size: 16),
                        label: Text(AppStrings.of(context).retouchFindBetterSource),
                      ),
                    OutlinedButton.icon(
                      key: const Key('retouch-detect-dust'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
                      ),
                      onPressed: () async {
                        final bytes = ref.read(activeImageBytesProvider);
                        if (bytes == null) return;
                        HapticFeedback.selectionClick();
                        final decoded = await AxEngine.decodeAnalysisProxy(bytes);
                        final spots = await AxEngine.retouchDetectDust(
                          decoded.rgba,
                          decoded.width,
                          decoded.height,
                        );
                        for (final s in spots.take(20)) {
                          notifier.addRetouchPatch(RetouchPatch(
                            targetX: s.x,
                            targetY: s.y,
                            sourceX: (s.x > 0.5 ? s.x - 0.06 : s.x + 0.06).clamp(0.05, 0.95),
                            sourceY: (s.y > 0.5 ? s.y - 0.06 : s.y + 0.06).clamp(0.05, 0.95),
                            radius: s.radius.clamp(0.01, 0.15),
                            mode: RetouchMode.remove,
                          ));
                        }
                      },
                      icon: const Icon(Icons.grain, size: 16),
                      label: Text(AppStrings.of(context).retouchDetectDust),
                    ),
                    OutlinedButton.icon(
                      key: const Key('retouch-detect-blemishes'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
                      ),
                      onPressed: () async {
                        final bytes = ref.read(activeImageBytesProvider);
                        if (bytes == null) return;
                        HapticFeedback.selectionClick();
                        final decoded = await AxEngine.decodeAnalysisProxy(bytes);
                        final spots = await AxEngine.retouchDetectBlemishes(
                          decoded.rgba,
                          decoded.width,
                          decoded.height,
                          const [],
                        );
                        for (final s in spots.take(20)) {
                          notifier.addRetouchPatch(RetouchPatch(
                            targetX: s.x,
                            targetY: s.y,
                            sourceX: (s.x > 0.5 ? s.x - 0.06 : s.x + 0.06).clamp(0.05, 0.95),
                            sourceY: (s.y > 0.5 ? s.y - 0.06 : s.y + 0.06).clamp(0.05, 0.95),
                            radius: s.radius.clamp(0.01, 0.15),
                            mode: RetouchMode.heal,
                          ));
                        }
                      },
                      icon: const Icon(Icons.face_retouching_off, size: 16),
                      label: Text(AppStrings.of(context).retouchDetectBlemishes),
                    ),
                    OutlinedButton.icon(
                      key: const Key('retouch-add-redeye'),
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 8),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        final transform = ref.read(canvasTransformProvider);
                        final centerNorm = transform?.viewportCenterNormalized();
                        final spot = RedEyeSpot(
                          x: (centerNorm?.dx ?? 0.5).clamp(0.02, 0.98),
                          y: (centerNorm?.dy ?? 0.5).clamp(0.02, 0.98),
                          radius: brush.radius.clamp(0.01, 0.1),
                          darken: 0.8,
                        );
                        notifier.setRedEyeSpots(<RedEyeSpot>[
                          ...redeyeSpots,
                          spot,
                        ]);
                      },
                      icon: const Icon(Icons.visibility_off_outlined, size: 16),
                      label: Text(AppStrings.of(context).retouchRedEyeSpotPlus),
                    ),
                  ],
                ),
                const SizedBox(height: Insets.xs),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Center(
                    child: SegmentedButton<RetouchMode>(
                      style: SegmentedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        selectedBackgroundColor: scheme.primary.withValues(alpha: 0.25),
                        selectedForegroundColor: scheme.primary,
                      ),
                      segments: [
                        ButtonSegment<RetouchMode>(
                          value: RetouchMode.remove,
                          label: Text(AppStrings.of(context).retouchRemove),
                          icon: const Icon(Icons.auto_fix_off_outlined, size: 16),
                        ),
                        ButtonSegment<RetouchMode>(
                          value: RetouchMode.heal,
                          label: Text(AppStrings.of(context).retouchHeal),
                          icon: const Icon(Icons.auto_fix_high, size: 16),
                        ),
                        ButtonSegment<RetouchMode>(
                          value: RetouchMode.clone,
                          label: Text(AppStrings.of(context).retouchClone),
                          icon: const Icon(Icons.copy, size: 16),
                        ),
                        ButtonSegment<RetouchMode>(
                          value: RetouchMode.fill,
                          label: Text(AppStrings.of(context).retouchFill),
                          icon: const Icon(Icons.format_color_fill, size: 16),
                        ),
                      ],
                      selected: {
                        if (currentMode == RetouchMode.remove ||
                            currentMode == RetouchMode.heal ||
                            currentMode == RetouchMode.clone ||
                            currentMode == RetouchMode.fill)
                          currentMode
                        else
                          RetouchMode.heal,
                      },
                      onSelectionChanged: (set) {
                        HapticFeedback.selectionClick();
                        final newMode = set.first;
                        brushNotifier.setMode(newMode);
                        if (selectedPatch != null && selectedIndex != null) {
                          notifier.updateRetouchPatchAt(
                            selectedIndex,
                            selectedPatch.copyWith(mode: newMode),
                          );
                        }
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Insets.sm),

          // If patches exist, show horizontal patch selection bar
          if (patches.isNotEmpty) ...[
            SizedBox(
              height: 38,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                itemCount: patches.length,
                itemBuilder: (context, idx) {
                  final p = patches[idx];
                  final isSelected = idx == selectedIndex;
                  final (icon, modeLabel) = switch (p.mode) {
                    RetouchMode.heal => (Icons.auto_fix_high, AppStrings.of(context).retouchHeal),
                    RetouchMode.clone => (Icons.copy, AppStrings.of(context).retouchClone),
                    RetouchMode.skinSmooth => (Icons.face_retouching_natural, AppStrings.of(context).retouchSkinSmooth),
                    RetouchMode.eyeBrighten => (Icons.remove_red_eye, AppStrings.of(context).retouchEyeBrighten),
                    RetouchMode.teethWhiten => (Icons.sentiment_very_satisfied, AppStrings.of(context).retouchTeethWhiten),
                    RetouchMode.remove => (Icons.auto_fix_off_outlined, AppStrings.of(context).retouchRemove),
                    RetouchMode.fill => (Icons.colorize_outlined, AppStrings.of(context).retouchFill),
                  };
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            icon,
                            size: 13,
                            color: isSelected ? scheme.primary : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text('#${idx + 1} $modeLabel'),
                        ],
                      ),
                      selected: isSelected,
                      onSelected: (_) {
                        HapticFeedback.selectionClick();
                        ref.read(selectedRetouchPatchIndexProvider.notifier).select(idx);
                      },
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: Insets.xs),
          ],

          // Spot Parameters Card
          Container(
            padding: const EdgeInsets.all(Insets.sm),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh.withValues(alpha: 0.35),
              borderRadius: Radii.mdAll,
              border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        selectedPatch != null
                            ? 'Spot #${selectedIndex! + 1} (${switch (currentMode) {
                                RetouchMode.heal => AppStrings.of(context).retouchHeal,
                                RetouchMode.clone => AppStrings.of(context).retouchClone,
                                RetouchMode.skinSmooth => AppStrings.of(context).retouchSkinSmooth,
                                RetouchMode.eyeBrighten => AppStrings.of(context).retouchEyeBrighten,
                                RetouchMode.teethWhiten => AppStrings.of(context).retouchTeethWhiten,
                                RetouchMode.remove => AppStrings.of(context).retouchRemove,
                                RetouchMode.fill => AppStrings.of(context).retouchFill,
                              }})'
                            : AppStrings.of(context).retouchSpotSettings,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (selectedPatch != null) ...[
                      const SizedBox(width: Insets.xs),
                      Text(
                        '(${((selectedPatch.targetX) * 100).round()}%, ${((selectedPatch.targetY) * 100).round()}%)',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: Insets.xs),

                // Radius Slider
                _RetouchSliderRow(
                  label: 'Size',
                  value: currentRadius.clamp(0.01, 0.25),
                  defaultValue: 0.05,
                  min: 0.01,
                  max: 0.25,
                  displayPercent: (currentRadius * 100).round(),
                  scheme: scheme,
                  textTheme: theme.textTheme,
                  onChanged: (val) {
                    brushNotifier.setRadius(val);
                    if (selectedPatch != null && selectedIndex != null) {
                      notifier.updateRetouchPatchAt(
                        selectedIndex,
                        selectedPatch.copyWith(radius: val),
                      );
                    }
                  },
                ),

                // Feather Slider
                _RetouchSliderRow(
                  label: 'Feather',
                  value: currentFeather.clamp(0.0, 1.0),
                  defaultValue: 0.5,
                  min: 0.0,
                  max: 1.0,
                  displayPercent: (currentFeather * 100).round(),
                  scheme: scheme,
                  textTheme: theme.textTheme,
                  onChanged: (val) {
                    brushNotifier.setFeather(val);
                    if (selectedPatch != null && selectedIndex != null) {
                      notifier.updateRetouchPatchAt(
                        selectedIndex,
                        selectedPatch.copyWith(feather: val),
                      );
                    }
                  },
                ),

                // Opacity Slider
                _RetouchSliderRow(
                  label: 'Opacity',
                  value: currentOpacity.clamp(0.0, 1.0),
                  defaultValue: 1.0,
                  min: 0.0,
                  max: 1.0,
                  displayPercent: (currentOpacity * 100).round(),
                  scheme: scheme,
                  textTheme: theme.textTheme,
                  onChanged: (val) {
                    brushNotifier.setOpacity(val);
                    if (selectedPatch != null && selectedIndex != null) {
                      notifier.updateRetouchPatchAt(
                        selectedIndex,
                        selectedPatch.copyWith(opacity: val),
                      );
                    }
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: Insets.sm),
          Wrap(
            spacing: 8,
            runSpacing: Insets.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${patches.length} ${patches.length == 1 ? 'patch' : 'patches'} applied',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (selectedPatch != null && selectedIndex != null)
                TextButton.icon(
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: Text(AppStrings.of(context).retouchDeletePatch),
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.error,
                  ),
                  onPressed: () {
                    notifier.removeRetouchPatchAt(selectedIndex);
                    ref.read(selectedRetouchPatchIndexProvider.notifier).select(null);
                  },
                ),
              if (patches.isNotEmpty)
                TextButton(
                  onPressed: () {
                    notifier.clearRetouchPatches();
                    ref.read(selectedRetouchPatchIndexProvider.notifier).select(null);
                  },
                  child: Text(AppStrings.of(context).retouchClearAll),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RetouchSliderRow extends StatelessWidget {
  const _RetouchSliderRow({
    required this.label,
    required this.value,
    required this.defaultValue,
    required this.min,
    required this.max,
    required this.displayPercent,
    required this.scheme,
    required this.textTheme,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double defaultValue;
  final double min;
  final double max;
  final int displayPercent;
  final ColorScheme scheme;
  final TextTheme textTheme;
  final ValueChanged<double> onChanged;

  bool get isDefault => (value - defaultValue).abs() < 0.005;

  Future<void> _promptNumber(BuildContext context) async {
    HapticFeedback.selectionClick();
    final result = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _RetouchValueSheet(
        label: label,
        initial: displayPercent.toString(),
        min: (min * 100).round(),
        max: (max * 100).round(),
      ),
    );
    if (result != null) {
      onChanged((result / 100.0).clamp(min, max));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ParameterSliderRow(
      label: label,
      value: value,
      defaultValue: defaultValue,
      min: min,
      max: max,
      displayValue: '$displayPercent%',
      onChanged: (val) {
        final oldP = (value * 100).round();
        final newP = (val * 100).round();
        if (oldP != newP && newP % 5 == 0) {
          HapticFeedback.selectionClick();
        }
        onChanged(val);
      },
      onTapValue: () => _promptNumber(context),
    );
  }
}

class _RetouchValueSheet extends StatefulWidget {
  const _RetouchValueSheet({
    required this.label,
    required this.initial,
    required this.min,
    required this.max,
  });

  final String label;
  final String initial;
  final int min;
  final int max;

  @override
  State<_RetouchValueSheet> createState() => _RetouchValueSheetState();
}

class _RetouchValueSheetState extends State<_RetouchValueSheet> {
  late final TextEditingController _controller;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.initial.length,
      );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _pop(double? value) {
    if (_popped || !mounted) return;
    _popped = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Padding(
        padding: Insets.sheet,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Set ${widget.label} (${widget.min}%–${widget.max}%)',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: Insets.md),
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: false),
              decoration: const InputDecoration(
                suffixText: '%',
                border: OutlineInputBorder(),
              ),
              onSubmitted: (t) => _pop(double.tryParse(t)),
            ),
            const SizedBox(height: Insets.md),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => _pop(null),
                  child: Text(AppStrings.of(context).retouchCancel),
                ),
                const SizedBox(width: Insets.sm),
                FilledButton(
                  onPressed: () => _pop(double.tryParse(_controller.text)),
                  child: Text(AppStrings.of(context).retouchSet),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
