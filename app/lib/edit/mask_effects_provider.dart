import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import '../engine/engine.dart';
import 'mask_effect.dart';

/// The mask effects saved in the engine session (Phase 12).
///
/// Every mutation goes through the engine's `mask.*Effect` commands, so the
/// Rust session stays the single source of truth for the saved presets.
class MaskEffectsNotifier extends Notifier<List<MaskEffect>> {
  @override
  List<MaskEffect> build() => const <MaskEffect>[];

  /// Reloads the saved effects from the engine.
  Future<void> refresh() async {
    if (!AxEngine.isNativeInitialized) return;
    try {
      final raw = await AxEngine.engineExecute('mask.effects');
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      state = decoded
          .whereType<Map>()
          .map(
            (e) => MaskEffect.fromJson(Map<String, Object?>.from(e)),
          )
          .where((e) => e.name.isNotEmpty)
          .toList();
    } catch (e, st) {
      axLog(
        LogDomain.editor,
        'Mask effects refresh failed: $e',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }

  /// Saves [effect] in the engine session.
  Future<bool> save(MaskEffect effect) async {
    if (!AxEngine.isNativeInitialized) return false;
    try {
      await AxEngine.engineExecute(
        'mask.saveEffect',
        paramsJson: jsonEncode(effect.toJson()),
      );
      await refresh();
      return true;
    } catch (e, st) {
      axLog(
        LogDomain.editor,
        'Mask effect save failed: $e',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
      return false;
    }
  }

  /// Deletes the effect named [name].
  Future<void> delete(String name) async {
    if (!AxEngine.isNativeInitialized) return;
    await AxEngine.engineExecute(
      'mask.deleteEffect',
      paramsJson: jsonEncode(<String, Object?>{'name': name}),
    );
    await refresh();
  }

  /// Marks or unmarks the effect named [name] as a favourite.
  Future<void> setFavorite(String name, bool favorite) async {
    if (!AxEngine.isNativeInitialized) return;
    await AxEngine.engineExecute(
      'mask.favoriteEffect',
      paramsJson: jsonEncode(<String, Object?>{
        'name': name,
        'favorite': favorite,
      }),
    );
    await refresh();
  }

  /// Renames the effect [from] to [to].
  Future<void> rename(String from, String to) async {
    if (!AxEngine.isNativeInitialized) return;
    await AxEngine.engineExecute(
      'mask.renameEffect',
      paramsJson: jsonEncode(<String, Object?>{'from': from, 'to': to}),
    );
    await refresh();
  }

  /// Duplicates the effect named [name] (the engine appends " Copy").
  Future<void> duplicate(String name) async {
    if (!AxEngine.isNativeInitialized) return;
    await AxEngine.engineExecute(
      'mask.duplicateEffect',
      paramsJson: jsonEncode(<String, Object?>{'name': name}),
    );
    await refresh();
  }

  /// Exports the effect named [name] as `.lceffect` JSON.
  Future<String?> export(String name) async {
    if (!AxEngine.isNativeInitialized) return null;
    try {
      final raw = await AxEngine.engineExecute(
        'mask.effect.export',
        paramsJson: jsonEncode(<String, Object?>{'name': name}),
      );
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['json'] is String) {
        return decoded['json'] as String;
      }
      return null;
    } catch (e, st) {
      axLog(
        LogDomain.editor,
        'Mask effect export failed: $e',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
      return null;
    }
  }

  /// Imports an effect from `.lceffect` JSON.
  Future<bool> import(String lceffectJson) async {
    if (!AxEngine.isNativeInitialized) return false;
    try {
      await AxEngine.engineExecute(
        'mask.effect.import',
        paramsJson: jsonEncode(<String, Object?>{'json': lceffectJson}),
      );
      await refresh();
      return true;
    } catch (e, st) {
      axLog(
        LogDomain.editor,
        'Mask effect import failed: $e',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
      return false;
    }
  }
}

final maskEffectsProvider =
    NotifierProvider<MaskEffectsNotifier, List<MaskEffect>>(
  MaskEffectsNotifier.new,
);
