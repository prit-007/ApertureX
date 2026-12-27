import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import 'parameter.dart';

const String _kPinnedParamsKey = 'aperturex_pinned_params_v1';
const int kMaxPinnedParams = 6;

const List<Parameter> kDefaultPinnedParameters = [
  Parameter.exposure,
  Parameter.contrast,
  Parameter.temperature,
  Parameter.clarity,
  Parameter.vibrance,
];

/// Persisted list of user-pinned favorite [Parameter]s for quick darkroom access.
class PinnedToolsNotifier extends Notifier<List<Parameter>> {
  @override
  List<Parameter> build() {
    _load();
    return kDefaultPinnedParameters;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getStringList(_kPinnedParamsKey);
      if (raw == null || raw.isEmpty) return;
      final parsed = <Parameter>[];
      for (final name in raw) {
        for (final p in Parameter.values) {
          if (p.name == name && !parsed.contains(p)) {
            parsed.add(p);
            break;
          }
        }
      }
      if (parsed.isNotEmpty) {
        state = parsed.take(kMaxPinnedParams).toList();
      }
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to load pinned parameters: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }

  Future<void> _save(List<Parameter> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _kPinnedParamsKey,
        [for (final p in list) p.name],
      );
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to save pinned parameters: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }

  void togglePin(Parameter parameter) {
    final current = List<Parameter>.from(state);
    if (current.contains(parameter)) {
      if (current.length == 1) return; // keep at least 1 pinned tool
      current.remove(parameter);
    } else {
      if (current.length >= kMaxPinnedParams) {
        current.removeAt(0);
      }
      current.add(parameter);
    }
    state = current;
    _save(current);
  }

  void resetDefaults() {
    state = kDefaultPinnedParameters;
    _save(kDefaultPinnedParameters);
  }
}

final pinnedToolsProvider =
    NotifierProvider<PinnedToolsNotifier, List<Parameter>>(
  PinnedToolsNotifier.new,
);
