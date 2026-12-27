import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe_controller.dart';
import '../../features/ai_plugins/ai_plugin_model.dart';
import '../../features/ai_plugins/ai_plugin_store.dart';
import '../../settings/workspace_ui_settings.dart';
import 'pro_controls.dart';

/// Computes the union of built-in `Parameter.name`s hidden by any active
/// installed plugin's [PluginUiPlacement.hideParameters].
Set<String> pluginHiddenParameterNames(List<AiPluginModel> installedPlugins) {
  final hidden = <String>{};
  for (final p in installedPlugins) {
    if (!p.isInstalled || !p.isEnabled) continue;
    final list = p.uiPlacement?.hideParameters;
    if (list != null) {
      hidden.addAll(list);
    }
  }
  return hidden;
}

/// Reactive UI slot that injects dynamic sliders, toggles, and 1-tap action
/// buttons for any installed & enabled plugin targeting [section].
///
/// Installing a plugin immediately reveals its controls here; disabling or
/// deleting the plugin removes them immediately.
class PluginUiSlot extends ConsumerWidget {
  const PluginUiSlot({
    super.key,
    this.section,
    this.includeAllSections = false,
  });

  final RecipeSection? section;
  final bool includeAllSections;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(
      aiPluginProvider.select((s) => s.installedPlugins),
    );
    final uiSettings = ref.watch(workspaceUiSettingsProvider);
    final pluginParams = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.pluginParams),
    );
    final notifier = ref.read(recipeControllerProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    final matching = [
      for (final p in installed)
        if (p.isInstalled &&
            p.isEnabled &&
            (includeAllSections ||
                p.uiPlacement?.lightroomSection == section?.name) &&
            (p.controls.isNotEmpty ||
                (p.uiPlacement?.actionLabel?.isNotEmpty ?? false)))
          p,
    ];

    if (matching.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final plugin in matching) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Insets.lg,
              Insets.sm,
              Insets.lg,
              Insets.xs,
            ),
            child: Container(
              key: Key('plugin-ui-slot-${plugin.id}'),
              padding: const EdgeInsets.all(Insets.md),
              decoration: ProSurface.panel(
                scheme,
                borderRadius: Radii.smAll,
                color: scheme.surfaceContainerLow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                        switch (plugin.kind) {
                          PluginKind.onnx => Icons.memory_outlined,
                          PluginKind.formula => Icons.functions_outlined,
                          PluginKind.automation => Icons.bolt_outlined,
                        },
                        size: 14,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          plugin.name,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      if (plugin.uiPlacement?.actionLabel case final action?)
                        TextButton(
                          key: Key('plugin-action-${plugin.id}'),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            for (final ctrl in plugin.controls) {
                              final current =
                                  pluginParams[plugin.id]?[ctrl.id] ??
                                  ctrl.defaultValue;
                              if (pluginParams[plugin.id]?[ctrl.id] == null) {
                                notifier.updatePluginParam(
                                  plugin.id,
                                  ctrl.id,
                                  ctrl.defaultValue,
                                );
                              }
                              if (ctrl.targetParameter case final target?) {
                                final param = Parameter.values
                                    .where((p) => p.name == target)
                                    .firstOrNull;
                                if (param != null) {
                                  notifier.update(param, current);
                                }
                              }
                            }
                            notifier.commit(label: action);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('$action applied')),
                            );
                          },
                          child: Text(action),
                        ),
                    ],
                  ),
                  for (final ctrl in plugin.controls)
                    if (uiSettings.isPluginControlVisible(plugin.id, ctrl.id))
                      _DynamicPluginControlRow(
                        plugin: plugin,
                        control: ctrl,
                        value:
                            pluginParams[plugin.id]?[ctrl.id] ??
                            ctrl.defaultValue,
                        onChanged: (v) {
                          notifier.updatePluginParam(plugin.id, ctrl.id, v);
                          if (ctrl.targetParameter case final target?) {
                            final param = Parameter.values
                                .where((p) => p.name == target)
                                .firstOrNull;
                            if (param != null) {
                              notifier.update(param, v);
                            }
                          }
                        },
                        onCommit: () => notifier.commit(
                          label: '${plugin.name} · ${ctrl.label}',
                        ),
                        onReset: () {
                          notifier.resetPluginParam(plugin.id, ctrl.id);
                          notifier.commit(
                            label: 'Reset ${ctrl.label}',
                          );
                        },
                      ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DynamicPluginControlRow extends StatelessWidget {
  const _DynamicPluginControlRow({
    required this.plugin,
    required this.control,
    required this.value,
    required this.onChanged,
    required this.onCommit,
    required this.onReset,
  });

  final AiPluginModel plugin;
  final AiPluginControl control;
  final double value;
  final ValueChanged<double> onChanged;
  final VoidCallback onCommit;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (control.type == 'toggle') {
      final active = value >= 0.5;
      return SwitchListTile.adaptive(
        key: Key('plugin-ctrl-${plugin.id}-${control.id}'),
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(control.label, style: const TextStyle(fontSize: 12.5)),
        value: active,
        onChanged: (v) {
          HapticFeedback.selectionClick();
          onChanged(v ? 1.0 : 0.0);
          onCommit();
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: Insets.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  control.targetParameter != null
                      ? '${control.label} → ${control.targetParameter}'
                      : control.label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              GestureDetector(
                onLongPress: () {
                  HapticFeedback.selectionClick();
                  onReset();
                },
                child: Text(
                  value.toStringAsFixed(2),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: (value - control.defaultValue).abs() > 1e-4
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          ProScrubTrack(
            key: Key('plugin-ctrl-${plugin.id}-${control.id}'),
            value: value.clamp(control.min, control.max),
            min: control.min,
            max: control.max,
            defaultValue: control.defaultValue.clamp(control.min, control.max),
            height: 30,
            onChanged: onChanged,
            onChangeEnd: (_) => onCommit(),
          ),
        ],
      ),
    );
  }
}
