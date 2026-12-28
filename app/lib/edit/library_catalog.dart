import 'dart:async';
import 'dart:convert';
import 'package:universal_io/io.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import '../engine/engine.dart';
import 'recipe.dart';
import 'recipe_store.dart';
import 'drift_catalog_store.dart';

/// Catalog entry id for the **original** photo [assetId]. Virtual copies use
/// their own generated id; keying the live [RecipeStore] by entry id is what
/// lets one photo carry many independent edits (#73).
String originalEntryId(String assetId) => 'orig:$assetId';

/// Inverse of [originalEntryId] (raw ids without a prefix pass through).
String sourceAssetIdFor(String entryId) =>
    entryId.startsWith('orig:') ? entryId.substring(5) : entryId;

/// Which a catalog entry represents.
enum CatalogEntryKind {
  /// The photo itself (its develop state + optional metadata).
  original,

  /// A zero-byte copy: same pixels, independent recipe (#73).
  virtualCopy,
}

/// Lightroom/Bridge pro color label classification (#12).
enum ColorLabel {
  red,
  yellow,
  green,
  blue,
  purple;

  static ColorLabel? tryParse(String? value) {
    if (value == null) return null;
    return ColorLabel.values.cast<ColorLabel?>().firstWhere(
      (c) => c?.name == value,
      orElse: () => null,
    );
  }

  String get displayName => switch (this) {
    ColorLabel.red => 'Red',
    ColorLabel.yellow => 'Yellow',
    ColorLabel.green => 'Green',
    ColorLabel.blue => 'Blue',
    ColorLabel.purple => 'Purple',
  };

  int get colorValue => switch (this) {
    ColorLabel.red => 0xFFEF4444,
    ColorLabel.yellow => 0xFFF59E0B,
    ColorLabel.green => 0xFF10B981,
    ColorLabel.blue => 0xFF3B82F6,
    ColorLabel.purple => 0xFF8B5CF6,
  };
}

/// One row of `library.json`: enough to rebuild the gallery and every
/// recipe after a relaunch without touching a single image byte.
class CatalogEntry {
  const CatalogEntry({
    required this.entryId,
    required this.sourceAssetId,
    required this.kind,
    required this.recipe,
    required this.created,
    this.label,
    this.rating = 0,
    this.flag = false,
    this.colorLabel,
    this.keywords = const [],
    this.stackId,
    this.isStackRepresentative = false,
    this.stackMembers = const [],
  });

  /// The original-photo entry for [entryId] (see [originalEntryId]).
  factory CatalogEntry.original({
    required String entryId,
    required EditRecipe recipe,
  }) => CatalogEntry(
    entryId: entryId,
    sourceAssetId: sourceAssetIdFor(entryId),
    kind: CatalogEntryKind.original,
    recipe: recipe,
    created: DateTime.now(),
  );

  factory CatalogEntry.fromJson(String entryId, Map<String, Object?> json) {
    final kindName = json['kind'];
    final kind = CatalogEntryKind.values.cast<CatalogEntryKind?>().firstWhere(
      (k) => k!.name == kindName,
      orElse: () => null,
    );
    if (kind == null) {
      throw FormatException('unknown entry kind: $kindName');
    }
    final recipeJson = json['recipe'];
    final rawKeywords = json['keywords'];
    final keywords = rawKeywords is List
        ? rawKeywords.whereType<String>().toList()
        : const <String>[];

    return CatalogEntry(
      entryId: entryId,
      sourceAssetId:
          (json['sourceAssetId'] as String?) ?? sourceAssetIdFor(entryId),
      kind: kind,
      label: json['label'] as String?,
      recipe: recipeJson is Map
          ? EditRecipe.fromJson(recipeJson.cast<String, Object?>())
          : EditRecipe.neutral,
      rating: (json['rating'] as num?)?.toInt() ?? 0,
      flag: json['flag'] as bool? ?? false,
      colorLabel: ColorLabel.tryParse(json['colorLabel'] as String?),
      keywords: keywords,
      stackId: json['stackId'] as String?,
      isStackRepresentative: json['isStackRepresentative'] as bool? ?? false,
      stackMembers: (json['stackMembers'] as List?)?.whereType<String>().toList() ?? const [],
      created: DateTime.tryParse(json['created'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  final String entryId;
  final String sourceAssetId;
  final CatalogEntryKind kind;
  final String? label;
  final EditRecipe recipe;
  final int rating;
  final bool flag;
  final ColorLabel? colorLabel;
  final List<String> keywords;
  final String? stackId;
  final bool isStackRepresentative;
  final List<String> stackMembers;
  final DateTime created;

  /// True once the entry carries anything a neutral-recipe original would
  /// lose: dropping it on a neutral recipe must keep metadata alive.
  bool get hasMetadata =>
      (label?.isNotEmpty ?? false) ||
      rating != 0 ||
      flag ||
      colorLabel != null ||
      keywords.isNotEmpty ||
      stackId != null;

  CatalogEntry copyWith({
    EditRecipe? recipe,
    String? label,
    int? rating,
    bool? flag,
    ColorLabel? colorLabel,
    bool clearColorLabel = false,
    List<String>? keywords,
    String? stackId,
    bool clearStack = false,
    bool? isStackRepresentative,
    List<String>? stackMembers,
  }) => CatalogEntry(
    entryId: entryId,
    sourceAssetId: sourceAssetId,
    kind: kind,
    label: label ?? this.label,
    recipe: recipe ?? this.recipe,
    rating: rating ?? this.rating,
    flag: flag ?? this.flag,
    colorLabel: clearColorLabel ? null : (colorLabel ?? this.colorLabel),
    keywords: keywords ?? this.keywords,
    stackId: clearStack ? null : (stackId ?? this.stackId),
    isStackRepresentative: isStackRepresentative ?? this.isStackRepresentative,
    stackMembers: stackMembers ?? this.stackMembers,
    created: created,
  );

  Map<String, Object?> toJson() => {
    'entryId': entryId,
    'sourceAssetId': sourceAssetId,
    'kind': kind.name,
    if (label != null) 'label': label,
    'recipe': recipe.toJson(),
    'rating': rating,
    'flag': flag,
    if (colorLabel != null) 'colorLabel': colorLabel!.name,
    if (keywords.isNotEmpty) 'keywords': keywords,
    if (stackId != null) 'stackId': stackId,
    'isStackRepresentative': isStackRepresentative,
    if (stackMembers.isNotEmpty) 'stackMembers': stackMembers,
    'created': created.toIso8601String(),
  };
}

/// The persistence seam behind [LibraryCatalog] (#73 guardrail): the UI and
/// editor only ever see the catalog interface, so swapping this JSON
/// implementation for SQLite/ObjectBox/Isar needs zero call-site changes.
abstract class LibraryCatalogStore {
  Future<Map<String, CatalogEntry>> load();

  Future<void> save(Map<String, CatalogEntry> entries);
}

/// JSON file implementation: versioned envelope, **atomic** publish (write
/// to `library.json.tmp`, then rename — a crash never leaves a torn file).
class JsonLibraryCatalogStore implements LibraryCatalogStore {
  JsonLibraryCatalogStore({required this.file});

  /// Resolves the backing file lazily (path_provider is async).
  final Future<File> Function() file;

  @override
  Future<Map<String, CatalogEntry>> load() async {
    final file = await this.file();
    if (!await file.exists()) return const {};
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return const {};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('library.json is not a JSON object');
    }
    final entriesRaw = decoded['entries'];
    if (entriesRaw is! Map) return const {};
    final out = <String, CatalogEntry>{};
    entriesRaw.forEach((key, value) {
      if (key is! String || value is! Map) return;
      try {
        out[key] = CatalogEntry.fromJson(
          key,
          value.cast<String, Object?>(),
        );
      } on FormatException {
        // One bad row must not cost the whole library; skip it.
      }
    });
    return out;
  }

  @override
  Future<void> save(Map<String, CatalogEntry> entries) async {
    final file = await this.file();
    await file.parent.create(recursive: true);
    final encoded = jsonEncode({
      'version': 1,
      'entries': {
        for (final entry in entries.values) entry.entryId: entry.toJson(),
      },
    });
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(encoded, flush: true);
    await tmp.rename(file.path);
  }
}

/// Production store: SQLite catalog store backed by Drift (#84).
final libraryCatalogStoreProvider = Provider<LibraryCatalogStore>(
  (ref) => ref.watch(driftLibraryCatalogStoreProvider),
);

/// Debounce between a catalog mutation and its disk write: edits arrive in
/// bursts (slider ticks), each flush is one atomic rename.
const Duration kCatalogSaveDebounce = Duration(milliseconds: 300);

/// True under `flutter test` harnesses (set by the Flutter tool). Debounced
/// auto-writes are suppressed there: widget tests trip the test binding's
/// no-pending-timers invariant the moment the test body returns, and no test
/// observes disk state unless it awaits [LibraryCatalog.flush].
final bool kSuppressDebouncedSave = Platform.environment.containsKey(
  'FLUTTER_TEST',
);

/// The in-memory catalog (`entryId → entry`) plus its write-through to disk.
///
/// Lifecycle rules:
/// * [hydrate] loads once per session and merges **over** unsaved in-memory
///   work (memory wins), then restores every non-neutral recipe into the
///   live [RecipeStore] under its entry id.
/// * [RecipeStore] pushes recipe changes back through [syncRecipes], so the
///   catalog is a persisted mirror, never a second source of truth.
/// * Virtual copy entries are never dropped by a neutral recipe — only
///   [deleteVirtualCopy] removes them.
class LibraryCatalog extends Notifier<Map<String, CatalogEntry>> {
  @override
  Map<String, CatalogEntry> build() {
    ref.onDispose(() => _saveTimer?.cancel());
    return const {};
  }

  LibraryCatalogStore get _store => ref.read(libraryCatalogStoreProvider);

  Timer? _saveTimer;
  Future<void> _writeChain = Future<void>.value();
  bool _hydrated = false;
  bool _hydrating = false;
  int _vcSequence = 0;

  /// Loads `library.json` once (idempotent) and restores recipes. Errors are
  /// swallowed: a missing/corrupt catalog degrades to "fresh library", it
  /// must never block or crash startup.
  Future<void> hydrate() async {
    if (_hydrated) return;
    _hydrated = true;
    Map<String, CatalogEntry> loaded;
    try {
      loaded = await _store.load();
    } catch (e, st) {
      axLog(LogDomain.gallery, 'Catalog store load fallback: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
      loaded = const {};
    }
    _hydrating = true;
    try {
      // Memory wins: an edit made before hydration finishes survives.
      state = {...loaded, ...state};
      final store = ref.read(recipeStoreProvider.notifier);
      for (final entry in state.values) {
        if (entry.recipe == EditRecipe.neutral) continue;
        store.put(entry.entryId, entry.recipe);
      }
    } finally {
      _hydrating = false;
    }
  }

  /// Write-through from [RecipeStore]: originals are created/updated/dropped
  /// (neutral + no metadata = absence), virtual copies only ever change
  /// recipe. Batched so a multi-photo paste is one state change + one write.
  void syncRecipes(Map<String, EditRecipe> updates) {
    if (_hydrating || updates.isEmpty) return;
    Map<String, CatalogEntry>? next;
    Map<String, CatalogEntry> mutable() => next ??= {...state};

    updates.forEach((entryId, recipe) {
      final existing = state[entryId];
      if (entryId.startsWith('vc:') && existing == null) {
        return; // recipes may not conjure copies; only createVirtualCopy can
      }
      if (existing != null &&
          existing.kind == CatalogEntryKind.virtualCopy) {
        if (existing.recipe != recipe) {
          mutable()[entryId] = existing.copyWith(recipe: recipe);
        }
        return;
      }
      if (recipe == EditRecipe.neutral) {
        if (existing == null) return;
        if (existing.hasMetadata) {
          mutable()[entryId] = existing.copyWith(recipe: recipe);
        } else {
          mutable().remove(entryId);
        }
        return;
      }
      if (existing != null && existing.recipe == recipe) return;
      mutable()[entryId] = existing?.copyWith(recipe: recipe) ??
          CatalogEntry.original(entryId: entryId, recipe: recipe);
    });

    if (next != null) {
      state = next!;
      _markDirty();
    }
  }

  /// Single-entry convenience over [syncRecipes].
  void syncRecipe(String entryId, EditRecipe recipe) =>
      syncRecipes({entryId: recipe});

  /// Creates a zero-byte copy of [sourceAssetId] seeded with [recipe]
  /// (normally a snapshot of the original) and makes it live in the store.
  CatalogEntry createVirtualCopy({
    required String sourceAssetId,
    required EditRecipe recipe,
  }) {
    final existing = state.values.where(
      (e) =>
          e.kind == CatalogEntryKind.virtualCopy &&
          e.sourceAssetId == sourceAssetId,
    );
    final ordinal = existing.length + 1;
    final entry = CatalogEntry(
      entryId:
          'vc:${DateTime.now().microsecondsSinceEpoch}-${_vcSequence++}',
      sourceAssetId: sourceAssetId,
      kind: CatalogEntryKind.virtualCopy,
      label: 'Virtual copy $ordinal',
      recipe: recipe,
      created: DateTime.now(),
    );
    // Entry first: the RecipeStore push below round-trips into it.
    state = {...state, entry.entryId: entry};
    _markDirty();
    // A neutral recipe is stored as *absence* in RecipeStore — pushing it
    // would round-trip back here and delete the fresh copy. The catalog entry
    // alone carries the neutral copy until the first real edit.
    if (recipe != EditRecipe.neutral) {
      ref.read(recipeStoreProvider.notifier).put(entry.entryId, recipe);
    }
    return entry;
  }

  /// Deletes a virtual copy — the **only** way an entry leaves the catalog
  /// involuntarily; originals are never touched here.
  void deleteVirtualCopy(String entryId) {
    final entry = state[entryId];
    if (entry == null || entry.kind != CatalogEntryKind.virtualCopy) return;
    state = {...state}..remove(entryId);
    _markDirty();
    ref.read(recipeStoreProvider.notifier).remove(entryId);
  }

  void rename(String entryId, String label) {
    final entry = state[entryId];
    if (entry == null || entry.label == label) return;
    state = {...state, entryId: entry.copyWith(label: label)};
    _markDirty();
  }

  /// Sets an entry's star rating (Lightroom semantics: each entry — original
  /// or virtual copy — rates independently). Rating a not-yet-known original
  /// creates its neutral metadata entry; clearing the last metadata on a
  /// neutral original drops the entry again.
  void setRating(String entryId, int rating) {
    final entry = state[entryId];
    if (entry == null) {
      if (entryId.startsWith('vc:') || rating == 0) return;
      _putMetadataEntry(
        entryId,
        CatalogEntry.original(entryId: entryId, recipe: EditRecipe.neutral)
            .copyWith(rating: rating),
      );
      return;
    }
    if (entry.rating == rating) return;
    _putMetadataEntry(entryId, entry.copyWith(rating: rating));
  }

  /// Sets (or clears) an entry's reject flag — same metadata lifecycle as
  /// [setRating].
  void setFlag(String entryId, bool flag) {
    final entry = state[entryId];
    if (entry == null) {
      if (entryId.startsWith('vc:') || !flag) return;
      _putMetadataEntry(
        entryId,
        CatalogEntry.original(entryId: entryId, recipe: EditRecipe.neutral)
            .copyWith(flag: true),
      );
      return;
    }
    if (entry.flag == flag) return;
    _putMetadataEntry(entryId, entry.copyWith(flag: flag));
  }

  /// Sets or clears an entry's color label (red, yellow, green, blue, purple).
  void setColorLabel(String entryId, ColorLabel? colorLabel) {
    final entry = state[entryId];
    if (entry == null) {
      if (entryId.startsWith('vc:') || colorLabel == null) return;
      _putMetadataEntry(
        entryId,
        CatalogEntry.original(entryId: entryId, recipe: EditRecipe.neutral)
            .copyWith(colorLabel: colorLabel),
      );
      _mirrorLabelToEngine(entryId, colorLabel);
      return;
    }
    if (entry.colorLabel == colorLabel) return;
    _putMetadataEntry(
      entryId,
      entry.copyWith(
        colorLabel: colorLabel,
        clearColorLabel: colorLabel == null,
      ),
    );
    _mirrorLabelToEngine(entryId, colorLabel);
  }

  void _mirrorLabelToEngine(String entryId, ColorLabel? colorLabel) {
    if (!AxEngine.isNativeInitialized) return;
    final photoId = int.tryParse(sourceAssetIdFor(entryId));
    if (photoId == null) return;
    AxEngine.catalogSetLabel(
      jsonEncode({'photo_id': photoId, 'label': colorLabel?.name}),
    ).catchError((Object e, StackTrace st) {
      axLog(
        LogDomain.gallery,
        'Engine catalogSetLabel sync fallback: $e',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
      return '{}';
    });
  }

  /// Phase 27 step 6: projects catalog entries from Rust `api/catalog.rs`
  /// when the native engine is active, falling back cleanly to `library.json`.
  Future<void> syncFromEngine({
    Future<String> Function(String queryJson)? queryOverride,
  }) async {
    final queryFn = queryOverride ??
        (AxEngine.isNativeInitialized
            ? AxEngine.catalogQuery
            : null);
    if (queryFn == null) return;
    try {
      final raw = await queryFn('{}');
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final next = <String, CatalogEntry>{...state};
      for (final item in decoded.whereType<Map<String, dynamic>>()) {
        final id = (item['id'] ?? '').toString();
        if (id.isEmpty) continue;
        final key = originalEntryId(id);
        next.putIfAbsent(
          key,
          () => CatalogEntry.original(
            entryId: key,
            recipe: EditRecipe.neutral,
          ),
        );
      }
      state = next;
    } catch (e, st) {
      axLog(
        LogDomain.gallery,
        'Engine catalog projection fallback: $e',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }

  /// Sets an entry's keyword tags.
  void setKeywords(String entryId, List<String> keywords) {
    final cleanKeywords = keywords
        .map((k) => k.trim())
        .where((k) => k.isNotEmpty)
        .toSet()
        .toList();
    final entry = state[entryId];
    if (entry == null) {
      if (entryId.startsWith('vc:') || cleanKeywords.isEmpty) return;
      _putMetadataEntry(
        entryId,
        CatalogEntry.original(entryId: entryId, recipe: EditRecipe.neutral)
            .copyWith(keywords: cleanKeywords),
      );
      return;
    }
    _putMetadataEntry(entryId, entry.copyWith(keywords: cleanKeywords));
  }

  /// Appends a keyword tag to an entry.
  void addKeyword(String entryId, String keyword) {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return;
    final entry = state[entryId];
    final current = entry?.keywords ?? const <String>[];
    if (current.contains(trimmed)) return;
    setKeywords(entryId, [...current, trimmed]);
  }

  /// Removes a keyword tag from an entry.
  void removeKeyword(String entryId, String keyword) {
    final entry = state[entryId];
    if (entry == null || !entry.keywords.contains(keyword)) return;
    setKeywords(
      entryId,
      entry.keywords.where((k) => k != keyword).toList(),
    );
  }

  /// Commits a metadata/rating/flag change: a neutral original that ends up
  /// with no metadata and no recipe would be invisible anyway, so it leaves
  /// the catalog (freeing it from every future flush).
  void _putMetadataEntry(String entryId, CatalogEntry entry) {
    if (entry.kind == CatalogEntryKind.original &&
        entry.recipe == EditRecipe.neutral &&
        !entry.hasMetadata) {
      state = {...state}..remove(entryId);
    } else {
      state = {...state, entryId: entry};
    }
    _markDirty();
  }

  /// Clears every recipe (originals drop unless they carry metadata; copies
  /// stay as neutral copies) — the catalog half of `RecipeStore.clear`.
  void resetRecipes() {
    Map<String, CatalogEntry>? next;
    state.forEach((entryId, entry) {
      if (entry.recipe == EditRecipe.neutral) return;
      next ??= {...state};
      if (entry.kind == CatalogEntryKind.original && !entry.hasMetadata) {
        next!.remove(entryId);
      } else {
        next![entryId] = entry.copyWith(recipe: EditRecipe.neutral);
      }
    });
    if (next != null) {
      state = next!;
      _markDirty();
    }
  }

  /// Virtual copies grouped by source photo, oldest first — one pass per
  /// rebuild for the gallery grid (#73).
  Map<String, List<CatalogEntry>> virtualCopiesBySource() {
    final out = <String, List<CatalogEntry>>{};
    for (final entry in state.values) {
      if (entry.kind != CatalogEntryKind.virtualCopy) continue;
      (out[entry.sourceAssetId] ??= []).add(entry);
    }
    for (final copies in out.values) {
      copies.sort((a, b) => a.created.compareTo(b.created));
    }
    return out;
  }

  /// Creates a photo stack from multiple entry IDs, marking [representativeEntryId]
  /// as the representative head.
  void createStack(List<String> entryIds, {required String representativeEntryId}) {
    if (entryIds.length < 2) return;
    final stackId = 'stack_${DateTime.now().millisecondsSinceEpoch}';
    final next = {...state};
    for (final id in entryIds) {
      final existing = next[id] ?? CatalogEntry.original(entryId: id, recipe: EditRecipe.neutral);
      final isRep = id == representativeEntryId;
      next[id] = existing.copyWith(
        stackId: stackId,
        isStackRepresentative: isRep,
        stackMembers: isRep ? entryIds : const [],
      );
    }
    state = next;
    _markDirty();
    if (AxEngine.isNativeInitialized) {
      final ids = entryIds
          .map(int.tryParse)
          .whereType<int>()
          .toList(growable: false);
      if (ids.length >= 2) {
        AxEngine.catalogStack(
          jsonEncode({
            'stack_id': stackId,
            'photo_ids': ids,
            'representative_id': int.tryParse(representativeEntryId) ?? ids.first,
          }),
        ).catchError((Object e, StackTrace st) {
          axLog(
            LogDomain.app,
            'Engine catalogStack sync fallback: $e',
            level: LogLevel.warning,
            stack: st.toString(),
          );
          return '{}';
        });
      }
    }
  }

  /// Removes an entry or unbinds a photo stack.
  void unstack(String stackId) {
    final next = {...state};
    var changed = false;
    next.forEach((id, entry) {
      if (entry.stackId == stackId) {
        next[id] = entry.copyWith(clearStack: true);
        changed = true;
      }
    });
    if (changed) {
      state = next;
      _markDirty();
      if (AxEngine.isNativeInitialized) {
        AxEngine.catalogUnstack(
          jsonEncode({'stack_id': stackId}),
        ).catchError((Object e, StackTrace st) {
          axLog(
            LogDomain.app,
            'Engine catalogUnstack sync fallback: $e',
            level: LogLevel.warning,
            stack: st.toString(),
          );
          return '{}';
        });
      }
    }
  }

  /// Exports the entire catalog as a JSON backup string (#DAM).
  String exportLibraryBackup() {
    final map = <String, Object?>{
      'version': 1,
      'exported': DateTime.now().toIso8601String(),
      'entries': {
        for (final entry in state.values)
          entry.entryId: entry.toJson(),
      },
    };
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  /// Imports a catalog backup, merging entries into the current library.
  void importLibraryBackup(String jsonStr) {
    final parsed = jsonDecode(jsonStr);
    if (parsed is! Map) return;
    final entriesMap = parsed['entries'];
    if (entriesMap is! Map) return;
    final next = {...state};
    for (final e in entriesMap.entries) {
      if (e.value is Map) {
        try {
          final entry = CatalogEntry.fromJson(
            e.key.toString(),
            (e.value as Map).cast<String, Object?>(),
          );
          next[entry.entryId] = entry;
        } catch (e, st) {
          axLog(LogDomain.gallery, 'Catalog restore item decode fallback: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
        }
      }
    }
    state = next;
    _markDirty();
  }

  void _markDirty() {
    // Under `flutter test` the debounce timer is never scheduled: widget tests
    // verify invariants (no pending timers) the moment the test body returns,
    // and nothing there observes disk writes. Tests that assert persistence
    // call [flush] explicitly instead.
    if (kSuppressDebouncedSave) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(kCatalogSaveDebounce, () {
      _saveTimer = null;
      unawaited(_save());
    });
  }

  /// Serializes writes so a flush can never race the debounce timer onto the
  /// same temp file.
  Future<void> _save() {
    _writeChain = _writeChain.then((_) async {
      try {
        await _store.save(state);
      } catch (e, st) {
        axLog(LogDomain.gallery, 'Catalog store write failure: $e', level: LogLevel.warning, error: e.toString(), stack: st.toString());
        // Best-effort persistence: a failed write keeps the in-memory
        // library working; the next mutation retries.
      }
    });
    return _writeChain;
  }

  /// Awaits any pending debounced write (tests and app lifecycle).
  Future<void> flush() {
    _saveTimer?.cancel();
    _saveTimer = null;
    return _save();
  }
}

final libraryCatalogProvider =
    NotifierProvider<LibraryCatalog, Map<String, CatalogEntry>>(
  LibraryCatalog.new,
);
