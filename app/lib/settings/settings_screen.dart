import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import '../core/theme/design_tokens.dart';
import '../core/updater/app_updater.dart';
import '../core/updater/update_dialog.dart';
import '../engine/engine.dart';
import '../features/ai_plugins/ai_plugin_store.dart';
import '../features/ai_plugins/ai_plugins_screen.dart';
import '../features/ai_plugins/plugin_builder_screen.dart';
import '../features/denoise/denoise_manager_sheet.dart';
import '../features/guide/app_guide_screen.dart';
import '../features/logs/logs_screen.dart';
import '../features/onboarding/onboarding_screen.dart';
import '../features/people/people_sheet.dart';
import '../l10n/app_strings.dart';
import '../ui/common/app_primitives.dart';
import '../ui/common/app_sheet.dart';
import '../ui/common/editor_guide_sheet.dart';
import '../ui/common/pro_controls.dart';
import '../ui/settings/settings_about_sheet.dart' show kOfflineClaim;
import '../ui/settings/settings_hub.dart';
import '../ui/settings/workspace_customizer_screen.dart';
import 'about_screen.dart';
import 'ai_consent.dart';
import 'app_settings.dart';
import 'export_settings.dart';
import 'shell_preference.dart';
import 'xmp_sidecar_preference.dart';

/// Provider to dynamically extract the app version from [PackageInfo] with fallback to [AppUpdater.currentVersion].
final appVersionProvider = FutureProvider<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    final build = info.buildNumber.isNotEmpty ? '+${info.buildNumber}' : '';
    final ver = '${info.version}$build';
    return ver.isNotEmpty ? ver : AppUpdater.currentVersion;
  } catch (e, st) {
    axLog(LogDomain.app, 'PackageInfo load fallback: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
    return AppUpdater.currentVersion;
  }
});

/// App-wide comprehensive settings screen.
///
/// Centralizes appearance, interface shell, stylus controls, engine performance,
/// export presets, local AI privacy, and diagnostics into clean Material 3 card sections.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Widget _cardSection({
    required BuildContext context,
    required List<Widget> children,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 2),
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        color: theme.colorScheme.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final s = AppStrings.of(context);
    final themeMode = ref.watch(themeModeProvider);
    final glassmorphic = ref.watch(glassmorphicUiProvider);
    final shell = ref.watch(shellPreferenceProvider);
    final stylus = ref.watch(stylusSettingsProvider);
    final tileLimit = ref.watch(tileCacheSettingsProvider);
    final zeroCopy = ref.watch(zeroCopyTextureProvider);
    final export = ref.watch(exportSettingsProvider);
    final aiConsent = ref.watch(aiConsentProvider);
    final installedAiCount = ref.watch(aiPluginProvider).installedPlugins.length;
    final appVersion =
        ref.watch(appVersionProvider).asData?.value ?? AppUpdater.currentVersion;
    final strings = AppStrings.of(context);

    final settingsList = ListView(
      padding: const EdgeInsets.only(top: Insets.xs, bottom: Insets.xxl),
      children: [
          _cardSection(
            context: context,
            children: [
              ListTile(
                leading: Icon(Icons.tune, color: theme.colorScheme.primary),
                title: Text(strings.settingsHub, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(strings.workspaceAndShellDesc, style: const TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.open_in_new, size: 20),
                onTap: () => SettingsHub.show(context),
              ),
            ],
          ),
          const SizedBox(height: Insets.xs),
          // ─── 1. Appearance & Theme ──────────────────────────────────
          const SectionHeader('Appearance'),
          _cardSection(
            context: context,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Insets.md, Insets.sm, Insets.md, Insets.xs),
                child: SegmentedButton<ThemeMode>(
                  segments:  [
                    ButtonSegment(value: ThemeMode.system, label: Text(AppStrings.of(context).systemTheme)),
                    ButtonSegment(value: ThemeMode.light, label: Text(AppStrings.of(context).lightTheme)),
                    ButtonSegment(value: ThemeMode.dark, label: Text(AppStrings.of(context).darkTheme)),
                  ],
                  selected: {themeMode},
                  onSelectionChanged: (s) =>
                      ref.read(themeModeProvider.notifier).setThemeMode(s.first),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                child: ProToggleRow(
                  key: const Key('settings-screen-glassmorphic-toggle'),
                  title: 'Glassmorphic UI',
                  subtitle:
                      'Translucent frosted-glass panels and HUD so the photo stays visible behind controls',
                  value: glassmorphic,
                  onChanged: (val) =>
                      ref.read(glassmorphicUiProvider.notifier).setEnabled(val),
                ),
              ),
            ],
          ),

          // ─── 2. Interface Shell & Layout ────────────────────────────
          const SectionHeader('Interface Shell'),
          _cardSection(
            context: context,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.sm),
                child: SegmentedButton<AppShellKind>(
                  segments:  [
                    ButtonSegment(
                      value: AppShellKind.lightroom,
                      icon: const Icon(Icons.tune),
                      label: Text(AppStrings.of(context).settingsPrecisionPanels),
                    ),
                    ButtonSegment(
                      value: AppShellKind.snapseed,
                      icon: const Icon(Icons.gesture),
                      label: Text(AppStrings.of(context).settingsSnapseedGestures),
                    ),
                  ],
                  selected: {shell},
                  onSelectionChanged: (s) =>
                      ref.read(shellPreferenceProvider.notifier).select(s.first),
                ),
              ),
            ],
          ),

          // ─── 3. Stylus & Touch Controls ─────────────────────────────
          const SectionHeader('Stylus & Input'),
          _cardSection(
            context: context,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                child: ProToggleRow(
                  key: const Key('settings-screen-palm-rejection'),
                  title: 'Palm Rejection',
                  subtitle: 'Filter touch events when using an active stylus pen',
                  value: stylus.palmRejection,
                  onChanged: (val) =>
                      ref.read(stylusSettingsProvider.notifier).setPalmRejection(val),
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                child: ProToggleRow(
                  key: const Key('settings-screen-pressure-sensitivity'),
                  title: 'Pressure Sensitivity',
                  subtitle: 'Vary brush flow and stroke thickness with pen pressure',
                  value: stylus.pressureSensitivity,
                  onChanged: (val) =>
                      ref.read(stylusSettingsProvider.notifier).setPressureSensitivity(val),
                ),
              ),
              const Divider(height: 1),
               ListTile(
                dense: true,
                leading: const Icon(Icons.cleaning_services_outlined),
                title: Text(AppStrings.of(context).settingsInvertedStylusEraser),
                subtitle: Text(AppStrings.of(context).settingsInvertedStylusEraserDesc),
              ),
            ],
          ),

          // ─── 4. Engine & Hardware Acceleration ──────────────────────
          const SectionHeader('Engine & Performance'),
          _cardSection(
            context: context,
            children: [
              Padding(
                padding: const EdgeInsets.all(Insets.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppStrings.of(context).settingsTileCacheLimit,
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: Insets.xs),
                    SegmentedButton<int>(
                      segments:  [
                        const ButtonSegment(value: 256, label: Text('256 MB')),
                        ButtonSegment(value: 512, label: Text(AppStrings.of(context).settingsTileLimitDefault)),
                        const ButtonSegment(value: 1024, label: Text('1024 MB')),
                      ],
                      selected: {tileLimit},
                      onSelectionChanged: (s) {
                        ref.read(tileCacheSettingsProvider.notifier).setLimitMb(s.first);
                        AxEngine.setMemoryBudget(s.first).catchError((_) => 0);
                      },
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.storage_outlined),
                title: Text(AppStrings.of(context).settingsPreviewCacheTitle),
                subtitle: AxEngine.isNativeInitialized
                    ? FutureBuilder<List<Object>>(
                        future: Future.wait<Object>([
                          AxEngine.previewCacheStats(),
                          AxEngine.sessionMemoryStats(),
                        ]),
                        builder: (context, snap) {
                          if (!snap.hasData) return const SizedBox.shrink();
                          final cache = snap.data![0] as dynamic;
                          final mem = snap.data![1] as dynamic;
                          final mb = ((cache.bytes as BigInt).toInt() / (1024 * 1024))
                              .toStringAsFixed(1);
                          final memMb = ((mem.residentBytes as BigInt).toInt() / (1024 * 1024))
                              .toStringAsFixed(1);
                          return Text('$mb MB (${cache.entries}) · $memMb MB');
                        },
                      )
                    : null,
                trailing: TextButton(
                  key: const Key('settings-clear-preview-cache'),
                  onPressed: () async {
                    if (AxEngine.isNativeInitialized) {
                      await AxEngine.previewCacheClear();
                    }
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          AppStrings.of(context).settingsPreviewCacheCleared,
                        ),
                      ),
                    );
                  },
                  child: Text(AppStrings.of(context).settingsClearPreviewCache),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                key: const Key('settings-denoise-models'),
                leading: const Icon(Icons.grain_outlined),
                title: Text(AppStrings.of(context).settingsDenoiseModels),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showAppSheet(context, const DenoiseManagerSheet()),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                child: ProToggleRow(
                  icon: Icons.speed_rounded,
                  title: 'Zero-Copy Texture Pipeline (60 FPS)',
                  subtitle: zeroCopy
                      ? 'Direct GPU zero-copy hardware texture delivery active'
                      : 'Fragment-shader return-frame pipeline active',
                  value: zeroCopy,
                  onChanged: (val) {
                    ref.read(zeroCopyTextureProvider.notifier).setEnabled(val);
                  },
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                child: ProToggleRow(
                  icon: Icons.description_outlined,
                  title: AppStrings.of(context).settingsXmpSidecar,
                  subtitle: AppStrings.of(context).settingsXmpSidecarDesc,
                  value: ref.watch(xmpSidecarPreferenceProvider),
                  onChanged: (val) {
                    ref.read(xmpSidecarPreferenceProvider.notifier).setEnabled(val);
                    if (AxEngine.isNativeInitialized) {
                      AxEngine.engineExecute(
                        'xmp.prefs',
                        paramsJson: '{"autoWrite":$val}',
                      ).catchError((_) => '{}');
                    }
                  },
                ),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                child: ProToggleRow(
                  icon: Icons.color_lens_outlined,
                  title: 'Wide-Gamut Color Space (Display P3)',
                  subtitle: export.colorSpace == 1
                      ? 'Display-P3 wide color gamut active for preview & export'
                      : 'sRGB standard color space active (tap to enable Display-P3)',
                  value: export.colorSpace == 1,
                  onChanged: (enabled) {
                    ref.read(exportSettingsProvider.notifier).setColorSpace(enabled ? 1 : 0);
                  },
                ),
              ),
            ],
          ),

          // ─── 5. Export Presets & Quality Defaults ───────────────────
          const SectionHeader('Export Defaults'),
          _cardSection(
            context: context,
            children: [
              Padding(
                padding: const EdgeInsets.all(Insets.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(AppStrings.of(context).exportQualityLabel(export.quality)),
                        const Spacer(),
                      ],
                    ),
                    ProScrubTrack(
                      value: export.quality.toDouble(),
                      min: 60,
                      max: 100,
                      defaultValue: 92,
                      onChanged: (v) =>
                          ref.read(exportSettingsProvider.notifier).setQuality(v.round()),
                    ),
                    const SizedBox(height: Insets.xs),
                    Text(
                      AppStrings.of(context).settingsMaximumDimension,
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: Insets.xs),
                    SegmentedButton<int>(
                      segments:  [
                        ButtonSegment(value: 0, label: Text(AppStrings.of(context).settingsOriginal)),
                        const ButtonSegment(value: 2048, label: Text('2048 px')),
                        const ButtonSegment(value: 1080, label: Text('1080 px')),
                        const ButtonSegment(value: 720, label: Text('720 px')),
                      ],
                      selected: {export.maxDim},
                      onSelectionChanged: (s) =>
                          ref.read(exportSettingsProvider.notifier).setMaxDim(s.first),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // ─── 6. Privacy & Offline Guarantee ─────────────────────────
          const SectionHeader('Privacy & Local AI'),
          _cardSection(
            context: context,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: Insets.md),
                child: ProToggleRow(
                  key: const Key('settings-screen-ai-consent'),
                  title: 'On-device AI Processing',
                  subtitle:
                      'Enables intelligent masking: Select Subject, Sky, and Depth-based Lens Blur. 100% on-device processing, zero telemetry.',
                  value: aiConsent == AiConsentStatus.granted,
                  onChanged: (val) {
                    if (val) {
                      ref.read(aiConsentProvider.notifier).grantConsent();
                    } else {
                      ref.read(aiConsentProvider.notifier).revokeConsent();
                    }
                  },
                ),
              ),
              const Divider(height: 1),
              ListTile(
                key: const Key('settings-people-index'),
                leading: const Icon(Icons.face_retouching_natural_outlined),
                title: Text(AppStrings.of(context).galleryPeopleAndFaces),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showAppSheet(context, const PeopleSheet()),
              ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(Insets.md),
                child: Card.outlined(
                  child: Padding(
                    padding: const EdgeInsets.all(Insets.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.security, size: 20, color: theme.colorScheme.primary),
                            const SizedBox(width: Insets.sm),
                            Text(
                              AppStrings.of(context).settingsFdroidPrivacy,
                              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const SizedBox(height: Insets.xs),
                        Text(
                          kOfflineClaim,
                          key: const Key('settings-offline-claim'),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.hub_outlined),
                title: Text(AppStrings.of(context).settingsAiModelsPlugins),
                subtitle: Text(AppStrings.of(context).settingsAiModelsPluginsDesc),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (installedAiCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        margin: const EdgeInsets.only(right: 6),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          AppStrings.of(context).settingsAiActiveCount(installedAiCount),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AiPluginsScreen(),
                    ),
                  );
                },
              ),
              const Divider(height: 1),
              ListTile(
                key: const Key('settings-workspace-customizer-tile'),
                leading: const Icon(Icons.dashboard_customize_outlined),
                title: Text(s.workspaceAndControls),
                subtitle: Text(s.workspaceAndControlsDesc),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const WorkspaceCustomizerScreen(),
                    ),
                  );
                },
              ),
              const Divider(height: 1),
              ListTile(
                key: const Key('settings-plugin-builder-tile'),
                leading: const Icon(Icons.build_circle_outlined),
                title: Text(s.pluginAndControlStudio),
                subtitle: Text(s.pluginAndControlStudioDesc),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const PluginBuilderScreen(),
                    ),
                  );
                },
              ),
            ],
          ),

          // ─── 7. Diagnostics & Logs ──────────────────────────────────
          const SectionHeader('Diagnostics'),
          _cardSection(
            context: context,
            children: [
              ListenableBuilder(
                listenable: activityLog,
                builder: (context, _) => ListTile(
                  leading: const Icon(Icons.receipt_long),
                  title: Text(AppStrings.of(context).settingsActivityLogCount(activityLog.length)),
                  subtitle: Text(AppStrings.of(context).settingsDiagnosticsDesc),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const LogsScreen()),
                    );
                  },
                ),
              ),
            ],
          ),

          // ─── 8. Help & Academy ──────────────────────────────────────
          const SectionHeader('Help & Academy'),
          _cardSection(
            context: context,
            children: [
              ListTile(
                leading: const Icon(Icons.school_outlined),
                title: Text(AppStrings.of(context).settingsAcademy),
                subtitle: Text(AppStrings.of(context).settingsAcademyDesc),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const AppGuideScreen()),
                  );
                },
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.tour_outlined),
                title: Text(AppStrings.of(context).settingsOnboardingTour),
                subtitle: Text(AppStrings.of(context).settingsOnboardingTourDesc),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => OnboardingScreen.show(context),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.gesture),
                title: Text(AppStrings.of(context).settingsGesturesShortcuts),
                subtitle: Text(AppStrings.of(context).settingsGesturesShortcutsDesc),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => EditorGuideSheet.show(context),
              ),
            ],
          ),

          // ─── 9. About, Version & Updates ────────────────────────────
          const SectionHeader('About & Developers'),
          _cardSection(
            context: context,
            children: [
              ListTile(
                leading: const Icon(Icons.system_update_outlined),
                title: Text(AppStrings.of(context).settingsCheckForUpdates),
                subtitle: Text(AppStrings.of(context).settingsCheckForUpdatesDesc),
                trailing: const Icon(Icons.cloud_download_outlined),
                onTap: () => UpdateDialog.checkAndShow(context),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(AppStrings.of(context).settingsAboutDevelopers),
                subtitle: Text("Developer's Paradise · Prit Vasani · Version $appVersion"),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.article_outlined),
                title: Text(AppStrings.of(context).settingsOpenSourceLicenses),
                subtitle: Text(AppStrings.of(context).settingsOpenSourceLicensesDesc),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'ApertureX',
                  applicationVersion: appVersion,
                  applicationLegalese: 'GPL-3.0-or-later',
                ),
              ),
              const Divider(height: 1),
               ListTile(
                leading: const Icon(Icons.balance_outlined),
                title: Text(AppStrings.of(context).settingsLgplNotice),
                subtitle: Text(AppStrings.of(context).settingsLgplNoticeDesc),
              ),
            ],
          ),
          const SizedBox(height: Insets.xxl),
        ],
      );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            leading: Navigator.of(context).canPop()
                ? IconButton(
                    key: const Key('settings-back-btn'),
                    tooltip: 'Back',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => Navigator.of(context).maybePop(),
                  )
                : null,
            title: Text(strings.settings),
            actions: [
              TextButton.icon(
                key: const Key('settings-nav-plugins-btn'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PluginBuilderScreen(),
                  ),
                ),
                icon: const Icon(Icons.extension_outlined, size: 17),
                label: Text(s.pluginAndControlStudio),
              ),
              const SizedBox(width: Insets.xs),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 840) {
                return settingsList;
              }
              final scheme = theme.colorScheme;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    key: const Key('settings-desktop-sidebar'),
                    width: 248,
                    child: Material(
                      color: scheme.surfaceContainerLow,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border(
                            right: BorderSide(
                              color: scheme.outlineVariant.withValues(alpha: 0.5),
                              width: 0.75,
                            ),
                          ),
                        ),
                        child: ListView(
                          padding: const EdgeInsets.all(Insets.sm),
                          children: [
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.dashboard_customize_outlined, size: 18),
                              title: Text(s.workspaceAndControls),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const WorkspaceCustomizerScreen(),
                                ),
                              ),
                            ),
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.build_circle_outlined, size: 18),
                              title: Text(s.pluginAndControlStudio),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const PluginBuilderScreen(),
                                ),
                              ),
                            ),
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.auto_awesome_outlined, size: 18),
                              title: Text(strings.settingsAiModelsPlugins),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const AiPluginsScreen(),
                                ),
                              ),
                            ),
                            const Divider(height: Insets.md),
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.receipt_long_outlined, size: 18),
                              title: Text(strings.settingsDiagnosticsDesc),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const LogsScreen(),
                                ),
                              ),
                            ),
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.menu_book_outlined, size: 18),
                              title: Text(strings.settingsAcademy),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const AppGuideScreen(),
                                ),
                              ),
                            ),
                            ListTile(
                              dense: true,
                              leading: const Icon(Icons.info_outline, size: 18),
                              title: Text(strings.aboutApertureX),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => const AboutScreen(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 760),
                        child: settingsList,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
