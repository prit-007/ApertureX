import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../engine/engine.dart';

/// Phase 24 offline GeoNames reverse geocoding & GPX tracklog sheet.
class PlaceSheet extends StatefulWidget {
  const PlaceSheet({super.key});

  @override
  State<PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<PlaceSheet> {
  String _statusText = 'No GeoNames city dump imported yet.';
  String _gpxSummary = '';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    if (!AxEngine.isNativeInitialized) return;
    try {
      final raw = await AxEngine.placeStatus();
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic> && mounted) {
        final count = map['count'] ?? 0;
        setState(() {
          _statusText = 'Indexed places: $count';
        });
      }
    } catch (e, st) {
      // Non-fatal in offline/mock environments.
      axLog(
        LogDomain.app,
        'placeStatus unavailable',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }

  Future<void> _importGeoNamesDump() async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      if (picked.isEmpty || picked.first.path == null) return;
      if (AxEngine.isNativeInitialized) {
        final res = await AxEngine.placeImportDump(
          jsonEncode({'path': picked.first.path!}),
        );
        if (mounted) {
          final parsed = jsonDecode(res);
          final count = parsed is Map ? (parsed['count'] ?? 0) : 0;
          setState(() => _statusText = 'Indexed places: $count');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importGpxTrack() async {
    setState(() => _busy = true);
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      if (picked.isEmpty || picked.first.path == null) return;
      if (AxEngine.isNativeInitialized) {
        final res = await AxEngine.placeParseGpx(
          jsonEncode({'path': picked.first.path!}),
        );
        if (mounted) {
          final parsed = jsonDecode(res);
          final pts = parsed is List ? parsed.length : 0;
          setState(() => _gpxSummary = 'Parsed GPX track ($pts points)');
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(Insets.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.location_on_outlined),
                const SizedBox(width: Insets.sm),
                Expanded(
                  child: Text(
                    'Places & GPX Tracklog',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: Insets.xs),
            Text(_statusText, style: theme.textTheme.bodySmall),
            if (_gpxSummary.isNotEmpty) ...[
              const SizedBox(height: Insets.xs),
              Text(_gpxSummary, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: Insets.md),
            FilledButton.icon(
              key: const Key('place-import-geonames'),
              onPressed: _busy ? null : _importGeoNamesDump,
              icon: const Icon(Icons.map_outlined),
              label: const Text('Import GeoNames cities dump'),
            ),
            const SizedBox(height: Insets.sm),
            OutlinedButton.icon(
              key: const Key('place-import-gpx'),
              onPressed: _busy ? null : _importGpxTrack,
              icon: const Icon(Icons.route_outlined),
              label: const Text('Tag from GPX tracklog'),
            ),
            const SizedBox(height: Insets.sm),
            Text(
              'Place names: GeoNames (geonames.org), CC-BY 4.0 · 100% offline',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
