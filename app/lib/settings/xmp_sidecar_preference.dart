import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import 'shared_preferences_provider.dart';

/// Whether exports automatically write an `.xmp` sidecar next to the exported
/// photo (Phase 13, #77). The preference is persisted on-device and mirrored
/// into the Rust session so the engine can honour it too.
class XmpSidecarPreference extends Notifier<bool> {
  static const String key = 'xmp_sidecar_auto_write';
  bool _userSet = false;

  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    if (prefs != null) {
      return prefs.getBool(key) ?? true;
    }
    _restore();
    return true;
  }

  void setEnabled(bool val) {
    _userSet = true;
    state = val;
    _persist(val);
  }

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_userSet) return;
      state = prefs.getBool(key) ?? true;
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'XmpSidecarPreference restore fallback: $e',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }

  Future<void> _persist(bool val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, val);
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'XmpSidecarPreference persist failed: $e',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }
}

final xmpSidecarPreferenceProvider =
    NotifierProvider<XmpSidecarPreference, bool>(XmpSidecarPreference.new);
