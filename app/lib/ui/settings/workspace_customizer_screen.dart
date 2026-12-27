import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/parameter.dart';
import '../../edit/pinned_tools_provider.dart';
import '../../features/ai_plugins/ai_plugin_store.dart';
import '../../settings/workspace_ui_settings.dart';

/// Dedicated navigable page from Settings giving the user complete control over
/// which built-in sliders and plugin controls appear in the editor UI.
class WorkspaceCustomizerScreen extends ConsumerStatefulWidget {
  const WorkspaceCustomizerScreen({super.key});

  @override
  ConsumerState<WorkspaceCustomizerScreen> createState() =>
      _WorkspaceCustomizerScreenState();
}

class _WorkspaceCustomizerScreenState
    extends ConsumerState<WorkspaceCustomizerScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final uiState = ref.watch(workspaceUiSettingsProvider);
    final uiNotifier = ref.read(workspaceUiSettingsProvider.notifier);
    final pinned = ref.watch(pinnedToolsProvider);
    final pinnedNotifier = ref.read(pinnedToolsProvider.notifier);
    final installedPlugins = ref.watch(
      aiPluginProvider.select((s) => s.installedPlugins),
    );

    final q = _query.trim().toLowerCase();
    final params = [
      for (final p in Parameter.values)
        if (q.isEmpty ||
            specOf(p).label.toLowerCase().contains(q) ||
            p.name.toLowerCase().contains(q))
          p,
    ];

    final pluginsWithControls = [
      for (final plugin in installedPlugins)
        if (plugin.isInstalled && plugin.controls.isNotEmpty) plugin,
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Workspace & Controls'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(Insets.md),
        children: [
          // 1-tap workspace presets
          Container(
            padding: const EdgeInsets.all(Insets.md),
            decoration: ProSurface.panel(scheme, borderRadius: Radii.smAll),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Quick Workspace Profiles',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: Insets.xs),
                Text(
                  'Strip the editor down to 6 essentials or show every pro control.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: Insets.md),
                Wrap(
                  spacing: Insets.sm,
                  runSpacing: Insets.xs,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('workspace-preset-minimal'),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        uiNotifier.applyMinimalPreset();
                      },
                      icon: const Icon(Icons.filter_6_outlined, size: 16),
                      label: const Text('Minimal (6 Essential)'),
                    ),
                    FilledButton.icon(
                      key: const Key('workspace-preset-pro'),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        uiNotifier.applyFullProPreset();
                      },
                      icon: const Icon(Icons.tune_outlined, size: 16),
                      label: const Text('Full Pro Studio'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: Insets.md),

          // Search filter
          TextField(
            key: const Key('workspace-search-field'),
            onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(
              hintText: 'Filter sliders & controls…',
              prefixIcon: Icon(Icons.search, size: 18),
              isDense: true,
            ),
          ),
          const SizedBox(height: Insets.md),

          if (pluginsWithControls.isNotEmpty) ...[
            Text(
              'Installed Plugin Controls',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: scheme.primary,
              ),
            ),
            const SizedBox(height: Insets.xs),
            for (final plugin in pluginsWithControls)
              Container(
                key: Key('customizer-plugin-group-${plugin.id}'),
                margin: const EdgeInsets.only(bottom: Insets.sm),
                padding: const EdgeInsets.all(Insets.sm),
                decoration: ProSurface.panel(
                  scheme,
                  borderRadius: Radii.smAll,
                  color: scheme.surfaceContainerLow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                            plugin.kind.name.toUpperCase(),
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            plugin.name,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          plugin.uiPlacement?.lightroomSection ?? 'effects',
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: Insets.xs),
                    for (final ctrl in plugin.controls)
                      SwitchListTile.adaptive(
                        key: Key('customizer-plugin-${plugin.id}-${ctrl.id}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(ctrl.label),
                        subtitle: Text(
                          'Range [${ctrl.min}..${ctrl.max}]${ctrl.targetParameter != null ? ' → ${ctrl.targetParameter}' : ''}',
                        ),
                        value: uiState.isPluginControlVisible(
                          plugin.id,
                          ctrl.id,
                        ),
                        onChanged: (_) {
                          HapticFeedback.selectionClick();
                          uiNotifier.togglePluginControl(plugin.id, ctrl.id);
                        },
                      ),
                  ],
                ),
              ),
            const Divider(height: Insets.xl),
          ],

          Text(
            'Built-in Controls (${Parameter.values.length - uiState.hiddenParameters.length}/${Parameter.values.length} visible)',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: Insets.xs),
          for (final p in params)
            ListTile(
              dense: true,
              title: Text(specOf(p).label),
              subtitle: Text('${specOf(p).min} to ${specOf(p).max}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: pinned.contains(p)
                        ? 'Unpin from My Dock'
                        : 'Pin to My Dock',
                    icon: Icon(
                      pinned.contains(p)
                          ? Icons.push_pin
                          : Icons.push_pin_outlined,
                      size: 18,
                      color: pinned.contains(p)
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      pinnedNotifier.togglePin(p);
                    },
                  ),
                  Switch.adaptive(
                    key: Key('customizer-param-${p.name}'),
                    value: uiState.isParameterVisible(p),
                    onChanged: (_) {
                      HapticFeedback.selectionClick();
                      uiNotifier.toggleParameter(p);
                    },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
