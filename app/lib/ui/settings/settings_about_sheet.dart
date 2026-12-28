import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/updater/app_updater.dart';
import '../../l10n/app_strings.dart';
import '../../settings/about_screen.dart';

/// The verifiable trust line (#76): stated in the settings footer and the
/// About dialog, and enforced against pubspec drift by
/// `test/core/offline_guard_test.dart`.
const String kOfflineClaim =
    '100% On-Device Processing. Zero Cloud Analytics. No AI training on your photos. '
    'Network is used only when you explicitly request updates, community presets, or AI model downloads.';

/// Settings sheet for About ApertureX, developers, and open-source licenses.
class SettingsAboutSheet extends StatelessWidget {
  const SettingsAboutSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => const SafeArea(child: SettingsAboutSheet()),
    );
  }

  static Future<String> _resolveVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final build = info.buildNumber.isNotEmpty ? '+${info.buildNumber}' : '';
      final ver = '${info.version}$build';
      return ver.isNotEmpty ? 'v$ver' : 'v${AppUpdater.currentVersion}';
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'SettingsAboutSheet PackageInfo fallback: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
      return 'v${AppUpdater.currentVersion}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppStrings.of(context);

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(strings.aboutApertureX, style: theme.textTheme.titleMedium),
            ],
          ),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.info_outline),
            title: Text(strings.appOverviewAndPhilosophy, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final ver = await _resolveVersion();
              if (!context.mounted) return;
              Navigator.of(context).maybePop();
              showAboutDialog(
                context: context,
                applicationName: 'ApertureX',
                applicationVersion: ver,
                applicationLegalese: 'GPLv3 / FOSS Photo Editor',
                children: [
                  const SizedBox(height: 16),
                  const Text(kOfflineClaim),
                ],
              );
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.people_outline),
            title: Text(strings.developersAndMaintainers, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              Navigator.of(context).maybePop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
              );
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.article_outlined),
            title: Text(strings.openSourceLicenses, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final ver = await _resolveVersion();
              if (!context.mounted) return;
              Navigator.of(context).maybePop();
              showLicensePage(
                context: context,
                applicationName: 'ApertureX',
                applicationVersion: ver,
              );
            },
          ),
          const SizedBox(height: 16),
          Center(
            child: FutureBuilder<String>(
              future: _resolveVersion(),
              builder: (context, snapshot) {
                final ver = snapshot.data ?? 'v${AppUpdater.currentVersion}';
                return Text(
                  'ApertureX $ver · 16-bit Linear Float',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: Insets.xs),
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Insets.md),
              child: Text(
                kOfflineClaim,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                  fontSize: 12.0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
