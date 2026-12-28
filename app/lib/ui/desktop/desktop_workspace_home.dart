import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_io/io.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/aperture_transition.dart';
import '../../core/theme/design_tokens.dart';
import '../../features/ai_plugins/plugin_builder_screen.dart';
import '../../features/editor/editor_screen.dart';
import '../../features/guide/app_guide_screen.dart';
import '../../gallery/gallery_screen.dart';
import '../../settings/settings_screen.dart';

const String _kRecentFilesKey = 'aperturex_recent_files_v1';
const int _kMaxRecentFiles = 6;

/// Records a file path in the desktop recent-files strip.
Future<void> recordDesktopRecentFile(String path) async {
  if (path.isEmpty) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getStringList(_kRecentFilesKey) ?? const [];
    final updated = <String>[
      path,
      ...existing.where((p) => p != path),
    ].take(_kMaxRecentFiles).toList();
    await prefs.setStringList(_kRecentFilesKey, updated);
  } catch (e, st) {
    axLog(
      LogDomain.app,
      'Failed to record recent file: $e',
      level: LogLevel.debug,
      error: '$e',
      stack: '$st',
    );
  }
}

/// Returns true when the current host should boot into the single-photo
/// Photoshop-style desktop darkroom instead of indexing a mobile photo library.
bool shouldUseDesktopWorkspaceHome({bool? override}) {
  if (override != null) return override;
  if (kIsWeb) return false;
  return Platform.isLinux || Platform.isWindows || Platform.isMacOS;
}

/// Callback seam for picking a single image file on desktop (injectable in tests).
typedef PickImageFileFn = Future<({String path, Uint8List bytes})?> Function();

Future<({String path, Uint8List bytes})?> _defaultPickImageFile() async {
  final picked = await FilePicker.pickFile(type: FileType.image);
  if (picked == null) return null;
  final bytes = await picked.readAsBytes();
  return (path: picked.path ?? '', bytes: bytes);
}

/// Photoshop-style single-photo studio home for Desktop (Linux, Windows, macOS).
///
/// Opens directly into a calm darkroom canvas without scanning or indexing an
/// entire folder library. Users pick one photo (or click a recent file / sample)
/// and go straight into [EditorScreen], while [GalleryScreen] remains 1 click
/// away under "Browse Folder".
class DesktopWorkspaceHome extends ConsumerStatefulWidget {
  const DesktopWorkspaceHome({
    super.key,
    this.pickImage,
  });

  final PickImageFileFn? pickImage;

  @override
  ConsumerState<DesktopWorkspaceHome> createState() =>
      _DesktopWorkspaceHomeState();
}

class _DesktopWorkspaceHomeState extends ConsumerState<DesktopWorkspaceHome> {
  List<String> _recentPaths = const [];
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  Future<void> _loadRecent() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_kRecentFilesKey) ?? const [];
      if (mounted) setState(() => _recentPaths = list);
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to load desktop recent files: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }

  Future<void> _openPickedImage() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final picker = widget.pickImage ?? _defaultPickImageFile;
      final res = await picker();
      if (res == null || !mounted) return;
      if (res.path.isNotEmpty) {
        await recordDesktopRecentFile(res.path);
        await _loadRecent();
      }
      if (!mounted) return;
      await Navigator.of(context).push(
        AperturePageRoute<void>(
          builder: (_) => EditorScreen(imageBytes: res.bytes),
        ),
      );
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Desktop open photo failed: $e',
        level: LogLevel.warning,
        error: '$e',
        stack: '$st',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open image: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openRecentPath(String path) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final file = File(path);
      if (!await file.exists()) {
        final prefs = await SharedPreferences.getInstance();
        final updated = _recentPaths.where((p) => p != path).toList();
        await prefs.setStringList(_kRecentFilesKey, updated);
        if (mounted) {
          setState(() => _recentPaths = updated);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('File moved or deleted: ${_basename(path)}')),
          );
        }
        return;
      }
      final bytes = await file.readAsBytes();
      await recordDesktopRecentFile(path);
      await _loadRecent();
      if (!mounted) return;
      await Navigator.of(context).push(
        AperturePageRoute<void>(
          builder: (_) => EditorScreen(imageBytes: bytes),
        ),
      );
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to open recent file $path: $e',
        level: LogLevel.warning,
        error: '$e',
        stack: '$st',
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _openSample() async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      await Navigator.of(context).push(
        AperturePageRoute<void>(
          builder: (_) => const EditorScreen(),
        ),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  void _openLibrary() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const GalleryScreen()),
    );
  }

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final idx = normalized.lastIndexOf('/');
    return idx >= 0 ? normalized.substring(idx + 1) : normalized;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyO, control: true):
            _openPickedImage,
        const SingleActivator(LogicalKeyboardKey.keyO, meta: true):
            _openPickedImage,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: scheme.surface,
          body: SafeArea(
            child: Column(
              children: [
                // Studio top utility bar — hairline divider, zero bloated chrome
                Container(
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: Insets.lg),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    border: Border(
                      bottom: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.7),
                        width: 0.75,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.camera_outlined,
                        size: 20,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: Insets.sm),
                      Flexible(
                        child: Text(
                          'ApertureX',
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (MediaQuery.sizeOf(context).width >= 600) ...[
                        const SizedBox(width: Insets.md),
                        Text(
                          'Darkroom Studio',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const Spacer(),
                      TextButton.icon(
                        key: const Key('desktop-browse-folder-btn'),
                        onPressed: _openLibrary,
                        icon: const Icon(Icons.folder_open_outlined, size: 17),
                        label: const Text('Browse Folder'),
                      ),
                      const SizedBox(width: Insets.xs),
                      IconButton(
                        key: const Key('desktop-plugins-btn'),
                        tooltip: 'Plugin & Control Studio',
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const PluginBuilderScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.extension_outlined, size: 19),
                      ),
                      IconButton(
                        key: const Key('desktop-guide-btn'),
                        tooltip: 'Interactive Guide',
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const AppGuideScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.help_outline, size: 19),
                      ),
                      IconButton(
                        key: const Key('desktop-settings-btn'),
                        tooltip: 'Settings',
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const SettingsScreen(),
                            ),
                          );
                        },
                        icon: const Icon(Icons.tune_outlined, size: 19),
                      ),
                    ],
                  ),
                ),

                // Center calibrated darkroom workspace drop/open stage
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(Insets.xl),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Insets.xxl,
                            vertical: 40,
                          ),
                          decoration: ProSurface.panel(
                            scheme,
                            borderRadius: Radii.mdAll,
                            color: scheme.surfaceContainerLow,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Hero(
                                tag: 'aperture-studio-emblem',
                                child: Container(
                                  width: 64,
                                  height: 64,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: scheme.surfaceContainer,
                                    border: Border.all(
                                      color: scheme.primary.withValues(alpha: 0.55),
                                      width: 1,
                                    ),
                                  ),
                                  child: Icon(
                                    Icons.camera_outlined,
                                    size: 28,
                                    color: scheme.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(height: Insets.lg),
                              Text(
                                'Open a photograph',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: Insets.sm),
                              Text(
                                'Select a single RAW, DNG, JPEG, or HEIC to edit directly on the canvas — no library scan required.',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: Insets.xl),
                              Wrap(
                                spacing: Insets.md,
                                runSpacing: Insets.sm,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.icon(
                                    key: const Key('desktop-open-photo-btn'),
                                    onPressed: _opening ? null : _openPickedImage,
                                    icon: _opening
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.file_open_outlined,
                                            size: 18,
                                          ),
                                    label: const Text('Open Image…'),
                                  ),
                                  OutlinedButton(
                                    key: const Key('desktop-sample-photo-btn'),
                                    onPressed: _opening ? null : _openSample,
                                    child: const Text('Try Sample'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                // Quiet recent-files strip at bottom
                if (_recentPaths.isNotEmpty)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(
                      Insets.lg,
                      Insets.sm,
                      Insets.lg,
                      Insets.md,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      border: Border(
                        top: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.6),
                          width: 0.75,
                        ),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Recent',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: Insets.xs),
                        Wrap(
                          spacing: Insets.sm,
                          runSpacing: Insets.xs,
                          children: [
                            for (final path in _recentPaths)
                              ActionChip(
                                avatar: Icon(
                                  Icons.image_outlined,
                                  size: 15,
                                  color: scheme.primary,
                                ),
                                label: Text(_basename(path)),
                                tooltip: path,
                                onPressed: () => _openRecentPath(path),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
