import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import '../edit/parameter.dart';

const String _kWorkspaceUiKey = 'aperturex_workspace_ui_v1';

const Set<String> _kEssentialParamNames = {
  'exposure',
  'contrast',
  'highlights',
  'shadows',
  'temperature',
  'vibrance',
};

/// User-controlled visibility settings for every built-in [Parameter] and
/// installed plugin control. Persisted on-device.
class WorkspaceUiState {
  const WorkspaceUiState({
    this.hiddenParameters = const {},
    this.hiddenPluginControls = const {},
  });

  final Set<String> hiddenParameters;
  final Set<String> hiddenPluginControls;

  static String pluginControlKey(String pluginId, String controlId) =>
      '$pluginId::$controlId';

  bool isParameterVisible(Parameter p) => !hiddenParameters.contains(p.name);

  bool isPluginControlVisible(String pluginId, String controlId) =>
      !hiddenPluginControls.contains(pluginControlKey(pluginId, controlId));

  WorkspaceUiState copyWith({
    Set<String>? hiddenParameters,
    Set<String>? hiddenPluginControls,
  }) => WorkspaceUiState(
    hiddenParameters: hiddenParameters ?? this.hiddenParameters,
    hiddenPluginControls: hiddenPluginControls ?? this.hiddenPluginControls,
  );
}

class WorkspaceUiSettingsNotifier extends Notifier<WorkspaceUiState> {
  @override
  WorkspaceUiState build() {
    _load();
    return const WorkspaceUiState();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kWorkspaceUiKey);
      if (raw == null || raw.isEmpty) return;
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final hp = (map['hiddenParameters'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toSet();
      final hpc = (map['hiddenPluginControls'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toSet();
      state = WorkspaceUiState(
        hiddenParameters: hp,
        hiddenPluginControls: hpc,
      );
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to load workspace UI settings: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }

  Future<void> _save(WorkspaceUiState s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kWorkspaceUiKey,
        jsonEncode({
          'hiddenParameters': s.hiddenParameters.toList(),
          'hiddenPluginControls': s.hiddenPluginControls.toList(),
        }),
      );
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to save workspace UI settings: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }

  void toggleParameter(Parameter p) {
    final next = Set<String>.from(state.hiddenParameters);
    if (!next.remove(p.name)) {
      next.add(p.name);
    }
    final updated = state.copyWith(hiddenParameters: next);
    state = updated;
    _save(updated);
  }

  void togglePluginControl(String pluginId, String controlId) {
    final key = WorkspaceUiState.pluginControlKey(pluginId, controlId);
    final next = Set<String>.from(state.hiddenPluginControls);
    if (!next.remove(key)) {
      next.add(key);
    }
    final updated = state.copyWith(hiddenPluginControls: next);
    state = updated;
    _save(updated);
  }

  void applyMinimalPreset() {
    final hidden = {
      for (final p in Parameter.values)
        if (!_kEssentialParamNames.contains(p.name)) p.name,
    };
    final updated = state.copyWith(hiddenParameters: hidden);
    state = updated;
    _save(updated);
  }

  void applyFullProPreset() {
    const updated = WorkspaceUiState();
    state = updated;
    _save(updated);
  }
}

final workspaceUiSettingsProvider =
    NotifierProvider<WorkspaceUiSettingsNotifier, WorkspaceUiState>(
  WorkspaceUiSettingsNotifier.new,
);
