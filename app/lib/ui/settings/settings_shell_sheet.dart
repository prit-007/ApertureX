import 'package:material_ui/material_ui.dart' hide ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;

import '../../l10n/app_strings.dart';
import '../../settings/app_settings.dart';
import '../../settings/shell_preference.dart';
import '../common/pro_controls.dart';

/// Settings sheet for Workspace & Shell configuration (Lightroom vs Snapseed, Theme, Glassmorphism).
class SettingsShellSheet extends ConsumerWidget {
  const SettingsShellSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => const SafeArea(child: SettingsShellSheet()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final shell = ref.watch(shellPreferenceProvider);
    final themeMode = ref.watch(themeModeProvider);
    final strings = AppStrings.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.dashboard_customize_outlined, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(strings.workspaceAndShell, style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 16),
          Text(strings.editorShellLayout, style: theme.textTheme.labelMedium),
          const SizedBox(height: 6),
          ProSegmentBar<AppShellKind>(
            key: const Key('shell-selector-segmented'),
            options: [
              (AppShellKind.lightroom, strings.panelsLightroom),
              (AppShellKind.snapseed, strings.gesturesSnapseed),
            ],
            selected: shell,
            onSelected: (s) =>
                ref.read(shellPreferenceProvider.notifier).select(s),
          ),
          const SizedBox(height: 16),
          Text(strings.themeMode, style: theme.textTheme.labelMedium),
          const SizedBox(height: 6),
          ProSegmentBar<ThemeMode>(
            key: const Key('theme-selector-segmented'),
            options: [
              (ThemeMode.system, strings.systemTheme),
              (ThemeMode.light, strings.lightTheme),
              (ThemeMode.dark, strings.darkTheme),
            ],
            selected: themeMode,
            onSelected: (s) =>
                ref.read(themeModeProvider.notifier).setThemeMode(s),
          ),
          const SizedBox(height: 16),
          ProToggleRow(
            key: const Key('settings-glassmorphic-toggle'),
            icon: Icons.blur_on_outlined,
            title: strings.glassmorphicUi,
            subtitle: strings.glassmorphicUiDesc,
            value: ref.watch(glassmorphicUiProvider),
            onChanged: (val) =>
                ref.read(glassmorphicUiProvider.notifier).setEnabled(val),
          ),
        ],
      ),
    );
  }
}
