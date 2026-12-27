import 'dart:convert';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe_controller.dart';
import '../../engine/engine.dart';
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
        for (final plugin in matching)
          _PluginScopedCard(
            key: Key('plugin-ui-slot-${plugin.id}'),
            plugin: plugin,
            showSectionTag: includeAllSections,
            visibleControls: [
              for (final ctrl in plugin.controls)
                if (uiSettings.isPluginControlVisible(plugin.id, ctrl.id)) ctrl,
            ],
            paramValues: pluginParams[plugin.id] ?? const {},
            onSyncFormulas: () => _syncActiveFormulas(installed, pluginParams),
            notifier: notifier,
          ),
      ],
    );
  }

  Future<void> _syncActiveFormulas(
    List<AiPluginModel> installed,
    Map<String, Map<String, double>> pluginParams,
  ) async {
    final active = [
      for (final p in installed)
        if (p.isInstalled &&
            p.isEnabled &&
            p.kind == PluginKind.formula &&
            (p.formulaExpression?.trim().isNotEmpty ?? false))
          {
            'expr': p.formulaExpression,
            'params': {
              for (final c in p.controls)
                c.id: pluginParams[p.id]?[c.id] ?? c.defaultValue,
            },
          },
    ];
    try {
      await AxEngine.setActivePluginFormulas(jsonEncode(active));
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Sync active plugin formulas skipped: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }
}

class _PluginScopedCard extends StatefulWidget {
  const _PluginScopedCard({
    super.key,
    required this.plugin,
    required this.showSectionTag,
    required this.visibleControls,
    required this.paramValues,
    required this.onSyncFormulas,
    required this.notifier,
  });

  final AiPluginModel plugin;
  final bool showSectionTag;
  final List<AiPluginControl> visibleControls;
  final Map<String, double> paramValues;
  final VoidCallback onSyncFormulas;
  final RecipeController notifier;

  @override
  State<_PluginScopedCard> createState() => _PluginScopedCardState();
}

class _PluginScopedCardState extends State<_PluginScopedCard> {
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final plugin = widget.plugin;
    final isModified = widget.visibleControls.any((c) {
      final v = widget.paramValues[c.id] ?? c.defaultValue;
      return (v - c.defaultValue).abs() > 1e-4;
    });

    final kindLabel = switch (plugin.kind) {
      PluginKind.onnx => 'AI',
      PluginKind.formula => 'MATH',
      PluginKind.automation => 'MACRO',
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.lg,
        Insets.sm,
        Insets.lg,
        Insets.xs,
      ),
      child: Container(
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
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: ProSurface.pill(scheme, selected: true),
                  child: Text(
                    kindLabel,
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: scheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    plugin.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                if (widget.showSectionTag &&
                    plugin.uiPlacement?.lightroomSection != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      plugin.uiPlacement!.lightroomSection.toUpperCase(),
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (isModified)
                  IconButton(
                    key: Key('plugin-reset-${plugin.id}'),
                    tooltip: 'Reset ${plugin.name}',
                    visualDensity: VisualDensity.compact,
                    iconSize: 16,
                    icon: const Icon(Icons.restart_alt_rounded),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      for (final ctrl in widget.visibleControls) {
                        widget.notifier.resetPluginParam(plugin.id, ctrl.id);
                      }
                      widget.notifier.commit(label: 'Reset ${plugin.name}');
                      widget.onSyncFormulas();
                    },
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
                            widget.paramValues[ctrl.id] ?? ctrl.defaultValue;
                        if (widget.paramValues[ctrl.id] == null) {
                          widget.notifier.updatePluginParam(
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
                            widget.notifier.update(param, current);
                          }
                        }
                      }
                      widget.notifier.commit(label: action);
                      widget.onSyncFormulas();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('$action applied')),
                      );
                    },
                    child: Text(action),
                  ),
                if (widget.visibleControls.isNotEmpty)
                  IconButton(
                    key: Key('plugin-collapse-${plugin.id}'),
                    tooltip: _expanded ? 'Collapse' : 'Expand',
                    visualDensity: VisualDensity.compact,
                    iconSize: 18,
                    icon: Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                    ),
                    onPressed: () => setState(() => _expanded = !_expanded),
                  ),
              ],
            ),
            if (_expanded)
              for (final ctrl in widget.visibleControls)
                _DynamicPluginControlRow(
                  plugin: plugin,
                  control: ctrl,
                  value: widget.paramValues[ctrl.id] ?? ctrl.defaultValue,
                  onChanged: (v) {
                    widget.notifier.updatePluginParam(plugin.id, ctrl.id, v);
                    if (ctrl.targetParameter case final target?) {
                      final param = Parameter.values
                          .where((p) => p.name == target)
                          .firstOrNull;
                      if (param != null) {
                        widget.notifier.update(param, v);
                      }
                    }
                    widget.onSyncFormulas();
                  },
                  onCommit: () => widget.notifier.commit(
                    label: '${plugin.name} · ${ctrl.label}',
                  ),
                  onReset: () {
                    widget.notifier.resetPluginParam(plugin.id, ctrl.id);
                    widget.notifier.commit(label: 'Reset ${ctrl.label}');
                    widget.onSyncFormulas();
                  },
                ),
          ],
        ),
      ),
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
