import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe.dart';
import '../../edit/tool_definition.dart';

const String _kUserPresetsKey = 'aperturex_user_presets_v1';

/// Extracts a [ToolDefinition] containing only non-neutral parameters (and any
/// modified 8-band HSL vector) from [recipe].
ToolDefinition toolFromRecipe({
  required String name,
  required EditRecipe recipe,
  String description = 'Custom user preset',
}) {
  final params = <String, double>{};
  for (final p in Parameter.values) {
    final spec = specOf(p);
    final v = valueOf(recipe, p);
    if ((v - spec.neutral).abs() > 1e-6) {
      params[p.name] = v;
    }
  }
  final hasHsl = recipe.hsl.any((v) => v.abs() > 1e-6);
  return ToolDefinition(
    name: name.trim().isEmpty ? 'Custom Look' : name.trim(),
    description: description,
    params: params,
    hsl: hasHsl ? List<double>.from(recipe.hsl) : null,
  );
}

/// Persisted library of photographer-created custom presets ("My Looks").
class UserPresetsNotifier extends Notifier<List<ToolDefinition>> {
  @override
  List<ToolDefinition> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kUserPresetsKey);
      if (raw == null || raw.isEmpty) return;
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => ToolDefinition.fromJson(Map<String, Object?>.from(e as Map)))
          .toList();
      state = list;
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to load user presets: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }

  Future<void> _save(List<ToolDefinition> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kUserPresetsKey,
        jsonEncode([for (final t in list) t.toJson()]),
      );
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to save user presets: $e',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }
  }

  Future<void> savePreset(ToolDefinition preset) async {
    final updated = [
      preset,
      ...state.where((p) => p.name.toLowerCase() != preset.name.toLowerCase()),
    ];
    state = updated;
    await _save(updated);
  }

  Future<void> deletePreset(String name) async {
    final updated = state
        .where((p) => p.name.toLowerCase() != name.toLowerCase())
        .toList();
    state = updated;
    await _save(updated);
  }
}

final userPresetsProvider =
    NotifierProvider<UserPresetsNotifier, List<ToolDefinition>>(
  UserPresetsNotifier.new,
);
