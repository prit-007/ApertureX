import 'dart:convert' show jsonDecode;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../engine/engine.dart';

/// A clustered/named person from the on-device Phase 21 people catalogue.
class PersonRecord {
  const PersonRecord({
    required this.id,
    required this.name,
    required this.memberCount,
  });

  factory PersonRecord.fromJson(Map<String, dynamic> json) {
    return PersonRecord(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final String name;
  final int memberCount;
}

/// Backend seam for People catalogue operations (defaults to `AxEngine`).
class PeopleBackend {
  const PeopleBackend({
    required this.listPeople,
    required this.createPerson,
  });

  final Future<List<PersonRecord>> Function() listPeople;
  final Future<PersonRecord?> Function(String name) createPerson;
}

final peopleBackendProvider = Provider<PeopleBackend>((ref) {
  return PeopleBackend(
    listPeople: () async {
      if (!AxEngine.isNativeInitialized) return const [];
      final raw = await AxEngine.peopleListJson();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(PersonRecord.fromJson)
          .toList();
    },
    createPerson: (name) async {
      if (!AxEngine.isNativeInitialized) return null;
      final raw = await AxEngine.peopleCreatePersonJson(name: name);
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return PersonRecord.fromJson(decoded);
      }
      return null;
    },
  );
});

class PeopleState {
  const PeopleState({
    this.optInEnabled = false,
    this.people = const [],
    this.loading = false,
    this.error,
  });

  final bool optInEnabled;
  final List<PersonRecord> people;
  final bool loading;
  final String? error;

  PeopleState copyWith({
    bool? optInEnabled,
    List<PersonRecord>? people,
    bool? loading,
    String? error,
  }) {
    return PeopleState(
      optInEnabled: optInEnabled ?? this.optInEnabled,
      people: people ?? this.people,
      loading: loading ?? this.loading,
      error: error,
    );
  }
}

final peopleProvider = NotifierProvider<PeopleNotifier, PeopleState>(
  PeopleNotifier.new,
);

class PeopleNotifier extends Notifier<PeopleState> {
  @override
  PeopleState build() => const PeopleState();

  Future<void> setOptIn(bool enabled) async {
    state = state.copyWith(optInEnabled: enabled, error: null);
    if (enabled) {
      await refresh();
    }
  }

  Future<void> refresh() async {
    state = state.copyWith(loading: true, error: null);
    try {
      final list = await ref.read(peopleBackendProvider).listPeople();
      state = state.copyWith(people: list, loading: false);
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to load people list: $e',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  Future<void> createPerson(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    state = state.copyWith(loading: true, error: null);
    try {
      await ref.read(peopleBackendProvider).createPerson(trimmed);
      final list = await ref.read(peopleBackendProvider).listPeople();
      state = state.copyWith(people: list, loading: false);
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Failed to create person: $e',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
      state = state.copyWith(loading: false, error: e.toString());
    }
  }

  void clearIndex() {
    state = const PeopleState(optInEnabled: false, people: []);
  }
}
