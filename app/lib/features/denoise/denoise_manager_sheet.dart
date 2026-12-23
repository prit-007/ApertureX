import 'dart:convert' show jsonDecode, jsonEncode;

import 'package:material_ui/material_ui.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../engine/engine.dart';

/// Phase 26 Denoise Model Manager sheet (manifest contract, licence/speed badges).
class DenoiseManagerSheet extends StatefulWidget {
  const DenoiseManagerSheet({super.key, this.initialModels});

  final List<Map<String, dynamic>>? initialModels;

  @override
  State<DenoiseManagerSheet> createState() => _DenoiseManagerSheetState();
}

class _DenoiseManagerSheetState extends State<DenoiseManagerSheet> {
  List<Map<String, dynamic>> _models = const [];
  String _selectedId = 'builtin-classical';
  String _cacheStatus = '';

  @override
  void initState() {
    super.initState();
    if (widget.initialModels != null) {
      _models = widget.initialModels!;
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    if (!AxEngine.isNativeInitialized) return;
    try {
      final raw = await AxEngine.denoiseModelsList();
      final decoded = jsonDecode(raw);
      final status = await AxEngine.denoiseProductStatus();
      if (decoded is List && mounted) {
        setState(() {
          _models = decoded.whereType<Map<String, dynamic>>().toList();
          _cacheStatus = status;
        });
      }
    } catch (e, st) {
      // Fallback gracefully when native engine is absent in tests.
      axLog(
        LogDomain.engine,
        'denoiseModelsList unavailable',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }

  Future<void> _select(String id) async {
    setState(() => _selectedId = id);
    if (AxEngine.isNativeInitialized) {
      await AxEngine.denoiseModelSelect(jsonEncode({'id': id}));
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
                const Icon(Icons.grain_outlined),
                const SizedBox(width: Insets.sm),
                Expanded(
                  child: Text(
                    'Denoise Model Manager',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            if (_cacheStatus.isNotEmpty) ...[
              const SizedBox(height: Insets.xs),
              Text(_cacheStatus, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: Insets.sm),
            if (_models.isEmpty)
              Text(
                'Built-in classical & BM3D CPU denoisers ready.',
                style: theme.textTheme.bodyMedium,
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: _models.length,
                  itemBuilder: (context, index) {
                    final m = _models[index];
                    final id = (m['id'] ?? '').toString();
                    final name = (m['name'] ?? id).toString();
                    final licence = (m['licence'] ?? 'MIT').toString();
                    final speed = (m['speed'] ?? 'fast').toString();
                    final selected = id == _selectedId;
                    return ListTile(
                      leading: Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                      ),
                      title: Text(name),
                      subtitle: Text('Licence: $licence · Speed: $speed'),
                      onTap: () => _select(id),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
