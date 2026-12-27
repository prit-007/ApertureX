import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../edit/parameter.dart';
import '../../edit/recipe_mapping.dart';
import '../../features/ai_plugins/ai_plugin_store.dart';
import '../../settings/workspace_ui_settings.dart';
import 'parameter_control.dart';
import 'plugin_ui_slot.dart';

/// Renders every visible parameter in a [RecipeSection] through the shared
/// [ParameterControl], plus any dynamic controls injected by active plugins
/// via [PluginUiSlot].
class ParameterPanel extends ConsumerWidget {
  const ParameterPanel({super.key, required this.section});

  final RecipeSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allParameters = parametersIn(section);
    final uiSettings = ref.watch(workspaceUiSettingsProvider);
    final installedPlugins = ref.watch(
      aiPluginProvider.select((s) => s.installedPlugins),
    );
    final pluginHidden = pluginHiddenParameterNames(installedPlugins);

    final visibleParameters = [
      for (final p in allParameters)
        if (uiSettings.isParameterVisible(p) && !pluginHidden.contains(p.name))
          p,
    ];

    return ListView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: const EdgeInsets.symmetric(vertical: 2),
      children: [
        for (final parameter in visibleParameters)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: RepaintBoundary(
              child: ParameterControl(parameter: parameter),
            ),
          ),
        PluginUiSlot(section: section),
      ],
    );
  }
}
