import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/recipe.dart';
import '../../edit/recipe_controller.dart';
import '../../l10n/app_strings.dart';
import 'lightroom_common.dart';

/// The master tabs bar: a scrollable row of 6 consolidated Master Tabs.
///
/// Tapping a tab switches the active section. If the current tab has
/// uncommitted changes, an Apply / Discard / Cancel modal is shown first.
class MasterTabsBar extends ConsumerWidget {
  const MasterTabsBar({
    super.key,
    required this.activeTab,
    required this.tabEntryRecipe,
    required this.dirtyState,
    required this.onTabChanged,
    required this.scrollController,
  });

  final MasterTab activeTab;
  final EditRecipe? tabEntryRecipe;
  final LightroomDirtyState dirtyState;
  final ValueChanged<MasterTab> onTabChanged;
  final ScrollController scrollController;

  static const List<MasterTab> _masterTabs = [
    MasterTab.lightColor,
    MasterTab.effectsDetail,
    MasterTab.cropGeometry,
    MasterTab.proTools,
    MasterTab.looksPresets,
    MasterTab.masks,
    MasterTab.plugins,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final hasTabChanges = dirtyState.hasTabChanges;
    final controller = ref.read(recipeControllerProvider.notifier);

    IconData tabIcon(MasterTab tab) => switch (tab) {
      MasterTab.lightColor => Icons.tune_outlined,
      MasterTab.effectsDetail => Icons.auto_awesome_outlined,
      MasterTab.cropGeometry => Icons.crop_outlined,
      MasterTab.proTools => Icons.build_circle_outlined,
      MasterTab.looksPresets => Icons.movie_filter_outlined,
      MasterTab.masks => Icons.layers_outlined,
      MasterTab.plugins => Icons.extension_outlined,
    };

    Widget chip(MasterTab tab, bool selected, bool isModified,
        VoidCallback onTap) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onLongPress: isModified
              ? () {
                  HapticFeedback.mediumImpact();
                  _resetTabSection(context, controller, ref.read(recipeControllerProvider).recipe, tab);
                }
              : null,
          child: AnimatedContainer(
            duration: AppMotion.responsive(context, Durations.short2),
            curve: Easing.standard,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: selected
                  ? scheme.surfaceContainerHigh.withValues(alpha: 0.72)
                  : Colors.transparent,
              border: Border(
                bottom: BorderSide(
                  color: selected ? scheme.primary : Colors.transparent,
                  width: 2.0,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  tabIcon(tab),
                  size: 14,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Text(
                  masterTabLabel(tab, AppStrings.of(context)),
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 0.2,
                    color: selected
                        ? scheme.onSurface
                        : scheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (isModified) ...[
                  const SizedBox(width: 5),
                  Container(
                    key: Key('applied-dot-${tab.name}'),
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 38,
      child: ListView(
        key: const Key('lightroom-master-tabs-bar'),
        controller: scrollController,
        physics: const BouncingScrollPhysics(),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        children: [
          for (final tab in _masterTabs)
            chip(
              tab,
              tab == activeTab,
              (dirtyState.modifiedMasterMask &
                      (1 << _masterTabs.indexOf(tab))) !=
                  0,
              () {
                HapticFeedback.selectionClick();
                // Tapping the currently active tab should never silently
                // commit changes.
                if (tab == activeTab) return;

                // Modal guard: block switching tabs while the current tab has
                // uncommitted changes. Offer Apply / Discard / Cancel so the
                // user is never stuck.
                if (hasTabChanges) {
                  HapticFeedback.heavyImpact();
                  _showUncommittedChangesDialog(
                    context: context,
                    notifier: controller,
                    tabLabel: masterTabLabel(activeTab),
                    onApply: () {
                      controller.commit(
                          label: 'Applied ${masterTabLabel(activeTab)}');
                      onTabChanged(tab);
                      final idx = _masterTabs.indexOf(tab);
                      _scrollToTab(scrollController, idx, context);
                    },
                    onDiscard: () {
                      controller.loadRecipe(
                        tabEntryRecipe!,
                        label:
                            'Discarded ${masterTabLabel(activeTab)} changes',
                      );
                      onTabChanged(tab);
                      final idx = _masterTabs.indexOf(tab);
                      _scrollToTab(scrollController, idx, context);
                    },
                  );
                  return;
                }
                onTabChanged(tab);
                final idx = _masterTabs.indexOf(tab);
                _scrollToTab(scrollController, idx, context);
              },
            ),
        ],
      ),
    );
  }
}

void _scrollToTab(ScrollController controller, int idx, BuildContext context) {
  if (!controller.hasClients) return;
  final target = (idx * 110.0 - 40.0).clamp(
    0.0,
    controller.position.maxScrollExtent,
  );
  controller.animateTo(
    target,
    duration: AppMotion.responsive(context, AppMotion.shortDuration),
    curve: AppMotion.standardCurve,
  );
}

void _resetTabSection(
  BuildContext context,
  RecipeController controller,
  EditRecipe current,
  MasterTab tab,
) {
  const n = EditRecipe.neutral;
  final updated = switch (tab) {
    MasterTab.lightColor => current.copyWith(
        exposure: n.exposure,
        contrast: n.contrast,
        highlights: n.highlights,
        shadows: n.shadows,
        whites: n.whites,
        blacks: n.blacks,
        temperature: n.temperature,
        tint: n.tint,
        vibrance: n.vibrance,
        saturation: n.saturation,
        masterCurve: n.masterCurve,
        redCurve: n.redCurve,
        greenCurve: n.greenCurve,
        blueCurve: n.blueCurve,
        hsl: n.hsl,
        gradeShadowHue: n.gradeShadowHue,
        gradeShadowSat: n.gradeShadowSat,
        gradeShadowLum: n.gradeShadowLum,
        gradeMidHue: n.gradeMidHue,
        gradeMidSat: n.gradeMidSat,
        gradeMidLum: n.gradeMidLum,
        gradeHighlightHue: n.gradeHighlightHue,
        gradeHighlightSat: n.gradeHighlightSat,
        gradeHighlightLum: n.gradeHighlightLum,
        gradeBlending: n.gradeBlending,
        gradeBalance: n.gradeBalance,
      ),
    MasterTab.effectsDetail => current.copyWith(
        texture: n.texture,
        clarity: n.clarity,
        dehaze: n.dehaze,
        vignette: n.vignette,
        grain: n.grain,
        sharpen: n.sharpen,
        denoiseLuma: n.denoiseLuma,
        denoiseChroma: n.denoiseChroma,
        aiDenoise: n.aiDenoise,
        blurEnabled: n.blurEnabled,
        blurAmount: n.blurAmount,
      ),
    MasterTab.cropGeometry => current.copyWith(
        crop: n.crop,
        rotation: n.rotation,
        flipH: n.flipH,
        flipV: n.flipV,
        straighten: n.straighten,
        perspectiveX: n.perspectiveX,
        perspectiveY: n.perspectiveY,
        skewX: n.skewX,
        skewY: n.skewY,
      ),
    MasterTab.masks => current.copyWith(layers: const []),
    _ => null,
  };
  if (updated == null) return;
  final label = masterTabLabel(tab, AppStrings.of(context));
  controller.loadRecipe(updated, label: 'Reset $label');
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text('Reset $label'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: controller.undo,
      ),
      duration: const Duration(seconds: 2),
    ),
  );
}

Future<void> _showUncommittedChangesDialog({
  required BuildContext context,
  required RecipeController notifier,
  required String tabLabel,
  required VoidCallback onApply,
  required VoidCallback onDiscard,
}) async {
  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Uncommitted changes in $tabLabel'),
      content: const Text(
        'You have uncommitted changes. Apply them, discard, or cancel?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop('discard'),
          child: const Text('Discard'),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop('cancel'),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop('apply'),
          child: const Text('Apply'),
        ),
      ],
    ),
  );
  if (result == 'apply') {
    onApply();
  } else if (result == 'discard') {
    onDiscard();
  }
}
