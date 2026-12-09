import 'dart:convert' show utf8;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:universal_io/io.dart';

import '../../color/imported_lut.dart';
import '../../color/lut_atlas.dart';
import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../engine/engine.dart';
import '../../src/rust/api/advanced.dart' as rust_advanced;

/// Loaded camera profile state (from `.dcp` or `.cube`).
@immutable
class ImportedCameraProfile {
  const ImportedCameraProfile({
    required this.name,
    required this.kind,
    this.lutSize,
    this.colorMatrix,
  });

  final String name;
  final String kind; // 'dcp' | 'cube'
  final int? lutSize;
  final List<double>? colorMatrix;
}

class ImportedCameraProfileNotifier extends Notifier<ImportedCameraProfile?> {
  @override
  ImportedCameraProfile? build() => null;

  void setProfile(ImportedCameraProfile? profile) => state = profile;
  void clear() => state = null;
}

final importedCameraProfileProvider =
    NotifierProvider<ImportedCameraProfileNotifier, ImportedCameraProfile?>(
      ImportedCameraProfileNotifier.new,
    );

typedef PickProfileResult = ({String name, Uint8List bytes});
typedef PickProfileFn = Future<PickProfileResult?> Function();
typedef ParseCubeFn = Future<rust_advanced.ParsedCubeLut> Function(String text);
typedef ParseDcpFn =
    Future<rust_advanced.ParsedDcpProfile> Function(Uint8List bytes);

/// Modal/sheet for importing `.dcp` camera profiles or `.cube` 3D LUT profiles.
class CameraProfileImportSheet extends ConsumerStatefulWidget {
  const CameraProfileImportSheet({
    super.key,
    this.pickFile,
    this.parseCube,
    this.parseDcp,
  });

  final PickProfileFn? pickFile;
  final ParseCubeFn? parseCube;
  final ParseDcpFn? parseDcp;

  @override
  ConsumerState<CameraProfileImportSheet> createState() =>
      _CameraProfileImportSheetState();
}

class _CameraProfileImportSheetState
    extends ConsumerState<CameraProfileImportSheet> {
  bool _busy = false;
  String? _error;

  Future<PickProfileResult?> _defaultPickFile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['dcp', 'cube'],
    );
    if (files.isEmpty) return null;
    final file = files.single;
    final bytes =
        file.path != null ? await File(file.path!).readAsBytes() : null;
    if (bytes == null) return null;
    return (name: file.name, bytes: bytes);
  }

  Future<void> _importProfile() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picked = await (widget.pickFile ?? _defaultPickFile)();
      if (picked == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final lower = picked.name.toLowerCase();
      if (lower.endsWith('.cube')) {
        final text = utf8.decode(picked.bytes);
        final parsed = await (widget.parseCube ?? AxEngine.parseCubeLut)(text);
        final n = parsed.size;
        final rgba = Uint8List(n * n * n * 4);
        for (var i = 0; i < n * n * n; i++) {
          final src = i * 3;
          final dst = i * 4;
          if (src + 2 < parsed.rgbTriples.length) {
            rgba[dst] = (parsed.rgbTriples[src] * 255).round().clamp(0, 255);
            rgba[dst + 1] =
                (parsed.rgbTriples[src + 1] * 255).round().clamp(0, 255);
            rgba[dst + 2] =
                (parsed.rgbTriples[src + 2] * 255).round().clamp(0, 255);
          }
          rgba[dst + 3] = 255;
        }
        ref
            .read(importedLutProvider.notifier)
            .apply(LutAtlas(size: n, rgba: rgba));
        ref
            .read(importedCameraProfileProvider.notifier)
            .setProfile(
              ImportedCameraProfile(
                name: picked.name,
                kind: 'cube',
                lutSize: n,
              ),
            );
      } else if (lower.endsWith('.dcp')) {
        final parsed = await (widget.parseDcp ?? AxEngine.parseDcpProfile)(
          picked.bytes,
        );
        ref
            .read(importedCameraProfileProvider.notifier)
            .setProfile(
              ImportedCameraProfile(
                name: parsed.name,
                kind: 'dcp',
                colorMatrix: parsed.colorMatrix,
              ),
            );
      } else {
        throw const FormatException('Unsupported file extension (expected .dcp or .cube)');
      }
      if (mounted) setState(() => _busy = false);
    } catch (e, st) {
      axLog(
        LogDomain.editor,
        'Camera profile import failed: $e',
        level: LogLevel.warning,
        error: '$e',
        stack: '$st',
      );
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = ref.watch(importedCameraProfileProvider);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Camera Profile (.dcp / .cube)',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          if (active != null)
            ListTile(
              key: const Key('camera-profile-active'),
              contentPadding: EdgeInsets.zero,
              title: Text(active.name),
              subtitle: Text(
                active.kind == 'cube'
                    ? '3D LUT (${active.lutSize}x${active.lutSize}x${active.lutSize})'
                    : 'DCP Color Matrix',
              ),
              trailing: IconButton(
                key: const Key('camera-profile-clear'),
                icon: const Icon(Icons.close),
                onPressed: () {
                  ref.read(importedCameraProfileProvider.notifier).clear();
                  ref.read(importedLutProvider.notifier).clear();
                },
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _error!,
                key: const Key('camera-profile-error'),
                style: TextStyle(color: scheme.error),
              ),
            ),
          FilledButton.icon(
            key: const Key('camera-profile-import-btn'),
            onPressed: _busy ? null : _importProfile,
            icon: const Icon(Icons.file_open_outlined),
            label: Text(_busy ? 'Importing...' : 'Import .dcp or .cube'),
          ),
        ],
      ),
    );
  }
}
