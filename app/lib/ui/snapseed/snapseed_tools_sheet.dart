import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';

import '../../color/camera_calibration_editor.dart';
import '../../color/point_color_editor.dart';
import '../../core/theme/design_tokens.dart';
import '../../edit/adjustment_layer.dart';
import '../../edit/node_editor.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe.dart';
import '../../edit/recipe_controller.dart';
import '../../gesture/gesture_interpreter.dart';
import '../common/blur_controls.dart';
import '../common/color_grading_editor.dart';
import '../common/editor_guide_sheet.dart';
import '../common/film_controls.dart';
import '../common/geometry_controls.dart';
import '../common/hsl_mixer.dart';
import '../common/lab_controls.dart';
import '../common/mask_controls.dart';
import '../common/optics_controls.dart';
import '../common/plugin_ui_slot.dart';
import '../common/retouch_controls.dart';
import '../common/tone_curve_editor.dart';
import '../common/double_exposure_sheet.dart';

enum SnapseedToolType {
  tuneImage,
  details,
  curves,
  whiteBalance,
  cropRotate,
  straighten,
  selective,
  brush,
  healing,
  lensBlur,
  masking,
  vignette,
  film,
  optics,
  shaderLab,
  hslMixer,
  colorGrading,
  perspective,
  pointColor,
  cameraCalibration,
  doubleExposure,
}

const String _kSnapseedFavsKey = 'aperturex_snapseed_favs_v1';

class SnapseedFavoriteToolsNotifier extends Notifier<List<SnapseedToolType>> {
  @override
  List<SnapseedToolType> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final names = prefs.getStringList(_kSnapseedFavsKey);
      if (names == null || names.isEmpty) return;
      final restored = <SnapseedToolType>[];
      for (final name in names) {
        for (final t in SnapseedToolType.values) {
          if (t.name == name && !restored.contains(t)) {
            restored.add(t);
            break;
          }
        }
      }
      if (restored.isNotEmpty) {
        state = restored;
      }
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to load Snapseed favorite tools: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }

  Future<void> _save(List<SnapseedToolType> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _kSnapseedFavsKey,
        [for (final t in list) t.name],
      );
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to save Snapseed favorite tools: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }

  void toggle(SnapseedToolType id) {
    final next = state.contains(id)
        ? [for (final t in state) if (t != id) t]
        : [...state, id];
    state = next;
    _save(next);
  }
}

final snapseedFavoriteToolsProvider =
    NotifierProvider<SnapseedFavoriteToolsNotifier, List<SnapseedToolType>>(
  SnapseedFavoriteToolsNotifier.new,
);

class SnapseedToolDef {
  const SnapseedToolDef({
    required this.id,
    required this.label,
    required this.icon,
    this.category,
    this.tool,
  });

  final SnapseedToolType id;
  final String label;
  final IconData icon;
  final ToolCategory? category;
  final GradeTool? tool;
}

const List<SnapseedToolDef> snapseedToolsList = [
  SnapseedToolDef(
    id: SnapseedToolType.tuneImage,
    label: 'Tune Image',
    icon: Icons.tune,
    category: ToolCategory.light,
    tool: GradeTool.exposure,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.details,
    label: 'Details',
    icon: Icons.details,
    category: ToolCategory.detail,
    tool: GradeTool.sharpen,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.curves,
    label: 'Curves',
    icon: Icons.show_chart,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.whiteBalance,
    label: 'White Balance',
    icon: Icons.thermostat,
    category: ToolCategory.color,
    tool: GradeTool.temperature,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.cropRotate,
    label: 'Crop & Rotate',
    icon: Icons.crop_rotate,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.straighten,
    label: 'Straighten',
    icon: Icons.rotate_90_degrees_cw,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.selective,
    label: 'Selective',
    icon: Icons.add_location_alt,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.brush,
    label: 'Brush',
    icon: Icons.brush,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.healing,
    label: 'Healing',
    icon: Icons.auto_fix_high,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.lensBlur,
    label: 'Lens Blur',
    icon: Icons.blur_on,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.masking,
    label: 'Masks & Layers',
    icon: Icons.layers_outlined,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.vignette,
    label: 'Vignette',
    icon: Icons.vignette,
    category: ToolCategory.effects,
    tool: GradeTool.vignette,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.film,
    label: 'Film & Grain',
    icon: Icons.movie_filter,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.optics,
    label: 'Optics',
    icon: Icons.camera,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.shaderLab,
    label: 'Shader Lab',
    icon: Icons.science,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.hslMixer,
    label: 'HSL Mixer',
    icon: Icons.palette_outlined,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.colorGrading,
    label: 'Color Grading',
    icon: Icons.tonality_outlined,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.perspective,
    label: 'Perspective',
    icon: Icons.transform_outlined,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.pointColor,
    label: 'Point Color',
    icon: Icons.colorize_outlined,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.cameraCalibration,
    label: 'Calibration',
    icon: Icons.camera_enhance_outlined,
  ),
  SnapseedToolDef(
    id: SnapseedToolType.doubleExposure,
    label: 'Double Exposure',
    icon: Icons.layers_outlined,
  ),
];

/// Grouped categorized map of tools for the Snapseed Tools Sheet.
final Map<String, List<SnapseedToolDef>> snapseedCategorizedTools = {
  'Adjustments': [
    snapseedToolsList[0], // Tune Image
    snapseedToolsList[2], // Curves
    snapseedToolsList[3], // White Balance
    snapseedToolsList[15], // HSL Mixer
    snapseedToolsList[16], // Color Grading
    snapseedToolsList[18], // Point Color
    snapseedToolsList[19], // Camera Calibration
    snapseedToolsList[20], // Double Exposure
  ],
  'Details & Optics': [
    snapseedToolsList[1], // Details
    snapseedToolsList[13], // Optics
  ],
  'Composition': [
    snapseedToolsList[4], // Crop & Rotate
    snapseedToolsList[5], // Straighten
    snapseedToolsList[17], // Perspective
  ],
  'Creative & Retouch': [
    snapseedToolsList[6], // Selective
    snapseedToolsList[7], // Brush
    snapseedToolsList[8], // Healing
    snapseedToolsList[9], // Lens Blur
    snapseedToolsList[10], // Masks & Layers
    snapseedToolsList[11], // Vignette
    snapseedToolsList[12], // Film & Grain
    snapseedToolsList[14], // Shader Lab
  ],
};

/// A Snapseed-style comprehensive tools bottom sheet displaying an organized
/// grid of all 14 creative editing tools with iconic circular buttons.
class SnapseedToolsSheet extends ConsumerWidget {
  const SnapseedToolsSheet({
    super.key,
    required this.onSelectCategoryAndTool,
    this.onOpenStraighten,
    this.onOpenCrop,
  });

  final void Function(ToolCategory category, GradeTool tool) onSelectCategoryAndTool;
  final VoidCallback? onOpenStraighten;
  final VoidCallback? onOpenCrop;

  void _handleToolTap(BuildContext context, WidgetRef ref, SnapseedToolDef tool) {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop();

    switch (tool.id) {
      case SnapseedToolType.selective:
        ref.read(nodeEditorProvider.notifier).enable();
      case SnapseedToolType.brush:
        final idx = ref.read(recipeControllerProvider).recipe.layers.length;
        ref.read(recipeControllerProvider.notifier).addLayer(
              const AdjustmentLayer(
                maskKind: MaskKind.brush,
                maskParams: [0.06, 0.25, 0],
                exposure: 0.6,
              ),
            );
        ref.read(nodeEditorProvider.notifier).enable();
        ref.read(nodeEditorProvider.notifier).select(idx);
      case SnapseedToolType.straighten:
        onOpenStraighten?.call();
      case SnapseedToolType.cropRotate:
        onOpenCrop?.call();
      case SnapseedToolType.curves:
        _showToolPanel(context, 'Curves', const ToneCurveEditor());
      case SnapseedToolType.lensBlur:
        _showToolPanel(context, 'Lens Blur', const BlurControls());
      case SnapseedToolType.masking:
        _showToolPanel(context, 'Masks & Layers', const MaskControls());
      case SnapseedToolType.film:
        _showToolPanel(context, 'Film & Grain', const FilmControls());
      case SnapseedToolType.optics:
        _showToolPanel(context, 'Optics', const OpticsControls());
      case SnapseedToolType.shaderLab:
        _showToolPanel(context, 'Shader Lab', const LabControls());
      case SnapseedToolType.healing:
        _showToolPanel(context, 'Healing', const RetouchControls());
      case SnapseedToolType.hslMixer:
        _showToolPanel(context, 'HSL Color Mixer', const HslMixer());
      case SnapseedToolType.colorGrading:
        _showToolPanel(context, 'Color Grading Wheels', const ColorGradingEditor());
      case SnapseedToolType.perspective:
        _showToolPanel(context, 'Perspective & Geometry', const GeometryControls());
      case SnapseedToolType.pointColor:
        _showToolPanel(
          context,
          'Point Color',
          Consumer(
            builder: (context, ref, _) {
              final recipe = ref.watch(recipeControllerProvider.select((s) => s.recipe));
              final notifier = ref.read(recipeControllerProvider.notifier);
              return PointColorEditor(
                pointColors: recipe.pointColors,
                onChanged: (list) =>
                    notifier.loadRecipe(recipe.copyWith(pointColors: list), label: 'Point Color'),
              );
            },
          ),
        );
      case SnapseedToolType.cameraCalibration:
        _showToolPanel(
          context,
          'Camera Calibration',
          Consumer(
            builder: (context, ref, _) {
              final recipe = ref.watch(recipeControllerProvider.select((s) => s.recipe));
              final notifier = ref.read(recipeControllerProvider.notifier);
              return CameraCalibrationEditor(
                shadowTint: recipe.calibrationShadowTint,
                redHue: recipe.calibrationRedHue,
                redSat: recipe.calibrationRedSat,
                greenHue: recipe.calibrationGreenHue,
                greenSat: recipe.calibrationGreenSat,
                blueHue: recipe.calibrationBlueHue,
                blueSat: recipe.calibrationBlueSat,
                onChanged: ({
                  double? shadowTint,
                  double? redHue,
                  double? redSat,
                  double? greenHue,
                  double? greenSat,
                  double? blueHue,
                  double? blueSat,
                }) {
                  notifier.loadRecipe(
                    recipe.copyWith(
                      calibrationShadowTint: shadowTint,
                      calibrationRedHue: redHue,
                      calibrationRedSat: redSat,
                      calibrationGreenHue: greenHue,
                      calibrationGreenSat: greenSat,
                      calibrationBlueHue: blueHue,
                      calibrationBlueSat: blueSat,
                    ),
                    label: 'Calibration',
                  );
                },
              );
            },
          ),
        );
      case SnapseedToolType.doubleExposure:
        _showToolPanel(
          context,
          'Double Exposure',
          Consumer(
            builder: (context, ref, _) {
              final recipe = ref.watch(recipeControllerProvider.select((s) => s.recipe));
              final notifier = ref.read(recipeControllerProvider.notifier);
              return DoubleExposureSheet(
                layer: recipe.doubleExposure,
                onChanged: (layer) {
                  notifier.loadRecipe(
                    recipe.copyWith(doubleExposure: layer),
                    label: 'Double Exposure',
                  );
                },
                onPickImage: () {
                  // Image picking is handled by the sheet's own UI
                },
              );
            },
          ),
        );
      default:
        if (tool.category != null && tool.tool != null) {
          onSelectCategoryAndTool(tool.category!, tool.tool!);
        }
    }
  }

  void _showToolPanel(BuildContext context, String title, Widget body) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Material(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.lg)),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                const SizedBox(height: Insets.xs),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.xs),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        title.toUpperCase(),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.check, size: 20),
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(child: body),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;

    return Material(
      color: scheme.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.lg)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Insets.md, Insets.sm, Insets.md, Insets.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Grab handle
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: Insets.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'TOOLS',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Guide & Gestures',
                        icon: const Icon(Icons.help_outline, size: 20),
                        onPressed: () => EditorGuideSheet.show(context),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: Insets.xs),
              Consumer(
                builder: (context, ref, _) {
                  final favIds = ref.watch(snapseedFavoriteToolsProvider);
                  final favTools = [
                    for (final id in favIds)
                      ...snapseedToolsList.where((t) => t.id == id),
                  ];
                  if (favTools.isEmpty) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.star_rounded, size: 12, color: scheme.primary),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'PINNED FAVORITES · LONG-PRESS TO UNPIN',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 32,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: favTools.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 6),
                          itemBuilder: (context, idx) {
                            final tool = favTools[idx];
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _handleToolTap(context, ref, tool),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                decoration: ProSurface.pill(scheme, selected: true),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(tool.icon, size: 14, color: scheme.primary),
                                    const SizedBox(width: 5),
                                    Text(
                                      tool.label,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                        color: scheme.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: Insets.sm),
                    ],
                  );
                },
              ),
              Expanded(
                child: CustomScrollView(
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: Insets.xs,
                      ),
                      sliver: SliverGrid.builder(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: Insets.sm,
                          crossAxisSpacing: Insets.xs,
                          childAspectRatio: 0.88,
                        ),
                        itemCount: snapseedToolsList.length,
                        itemBuilder: (context, index) {
                          final tool = snapseedToolsList[index];
                          return _SnapseedToolTile(
                            tool: tool,
                            onTap: () => _handleToolTap(context, ref, tool),
                            onLongPress: () {
                              HapticFeedback.mediumImpact();
                              ref
                                  .read(snapseedFavoriteToolsProvider.notifier)
                                  .toggle(tool.id);
                            },
                          );
                        },
                      ),
                    ),
                    const SliverToBoxAdapter(
                      child: PluginUiSlot(includeAllSections: true),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SnapseedToolTile extends ConsumerWidget {
  const _SnapseedToolTile({
    required this.tool,
    required this.onTap,
    this.onLongPress,
  });

  final SnapseedToolDef tool;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final isModified = ref.watch(
      recipeControllerProvider.select(
        (s) => isSnapseedToolModified(s.recipe, tool.id),
      ),
    );

    return InkWell(
      borderRadius: Radii.mdAll,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Badge(
            isLabelVisible: isModified,
            smallSize: 7,
            backgroundColor: scheme.primary,
            alignment: const AlignmentDirectional(0.85, -0.85),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isModified
                    ? scheme.primaryContainer.withValues(alpha: 0.5)
                    : scheme.surfaceContainerHighest,
                border: Border.all(
                  color: isModified
                      ? scheme.primary.withValues(alpha: 0.6)
                      : scheme.outlineVariant.withValues(alpha: 0.35),
                  width: 1,
                ),
              ),
              child: Icon(
                tool.icon,
                size: 23,
                color: isModified ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            tool.label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: isModified ? FontWeight.w700 : FontWeight.w500,
              color: isModified ? scheme.primary : scheme.onSurface,
            ),
          ),
        ],
      ),
    );
  }
}

/// Returns true if [id] has active adjustments in [recipe].
bool isSnapseedToolModified(EditRecipe recipe, SnapseedToolType id) => switch (id) {
  SnapseedToolType.tuneImage => isSectionModified(recipe, RecipeSection.light),
  SnapseedToolType.details => isSectionModified(recipe, RecipeSection.detail),
  SnapseedToolType.curves => isSectionModified(recipe, RecipeSection.tone),
  SnapseedToolType.whiteBalance => recipe.temperature != 0 || recipe.tint != 0,
  SnapseedToolType.cropRotate =>
    recipe.rotation != 0 || recipe.flipH || recipe.flipV || recipe.crop != fullCrop,
  SnapseedToolType.straighten => recipe.straighten != 0,
  SnapseedToolType.selective => recipe.layers.isNotEmpty,
  SnapseedToolType.brush => recipe.layers.any((l) => l.maskKind == MaskKind.brush),
  SnapseedToolType.healing => recipe.retouchPatches.isNotEmpty,
  SnapseedToolType.lensBlur => isSectionModified(recipe, RecipeSection.blur),
  SnapseedToolType.masking => recipe.layers.isNotEmpty,
  SnapseedToolType.vignette => recipe.vignette != 0,
  SnapseedToolType.film => isSectionModified(recipe, RecipeSection.film),
  SnapseedToolType.optics => isSectionModified(recipe, RecipeSection.optics),
  SnapseedToolType.shaderLab => isSectionModified(recipe, RecipeSection.lab),
  SnapseedToolType.hslMixer => recipe.hsl != neutralHsl,
  SnapseedToolType.colorGrading =>
    recipe.gradeShadowSat != 0 || recipe.gradeMidSat != 0 || recipe.gradeHighlightSat != 0,
  SnapseedToolType.perspective =>
    recipe.perspectiveX != 0 || recipe.perspectiveY != 0 || recipe.skewX != 0 || recipe.skewY != 0,
  SnapseedToolType.pointColor => recipe.pointColors.isNotEmpty,
  SnapseedToolType.cameraCalibration =>
    recipe.calibrationShadowTint != 0 ||
        recipe.calibrationRedHue != 0 ||
        recipe.calibrationRedSat != 0 ||
        recipe.calibrationGreenHue != 0 ||
        recipe.calibrationGreenSat != 0 ||
        recipe.calibrationBlueHue != 0 ||
        recipe.calibrationBlueSat != 0,
  SnapseedToolType.doubleExposure => recipe.doubleExposure != null,
};

