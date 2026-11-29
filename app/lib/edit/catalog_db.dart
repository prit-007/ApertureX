import 'package:universal_io/io.dart';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

part 'catalog_db.g.dart';

/// SQLite table storing catalog metadata and serialized recipe JSON (#84).
@DataClassName('CatalogEntryRow')
class CatalogEntries extends Table {
  TextColumn get entryId => text()();
  TextColumn get sourceAssetId => text()();
  IntColumn get kind => integer()();
  TextColumn get label => text().nullable()();
  IntColumn get rating => integer().withDefault(const Constant(0))();
  BoolColumn get flag => boolean().withDefault(const Constant(false))();
  DateTimeColumn get created => dateTime()();
  TextColumn get recipeJson => text()();

  @override
  Set<Column> get primaryKey => {entryId};
}

/// SQLite table indexing explicit-save edit preview renders (#85).
@DataClassName('EditPreviewRow')
class EditPreviews extends Table {
  TextColumn get entryId => text()();
  TextColumn get path => text()();
  IntColumn get width => integer()();
  IntColumn get height => integer()();
  TextColumn get recipeHash => text()();
  DateTimeColumn get created => dateTime()();

  @override
  Set<Column> get primaryKey => {entryId};
}

@DriftDatabase(tables: [CatalogEntries, EditPreviews])
class CatalogDb extends _$CatalogDb {
  CatalogDb([QueryExecutor? e]) : super(e ?? _openConnection()) {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  }

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _createIndexes();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await _createIndexes();
          }
        },
      );

  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_catalog_entries_source_asset '
      'ON catalog_entries(source_asset_id);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_catalog_entries_kind_created '
      'ON catalog_entries(kind, created DESC);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_catalog_entries_rating_flag '
      'ON catalog_entries(rating DESC, flag DESC);',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_edit_previews_hash '
      'ON edit_previews(recipe_hash);',
    );
  }

  /// Removes stale preview rows whose catalog entry no longer exists.
  Future<int> pruneOrphanedPreviews() {
    return customUpdate(
      'DELETE FROM edit_previews '
      'WHERE entry_id NOT IN (SELECT entry_id FROM catalog_entries);',
      updates: {editPreviews},
    );
  }

  static LazyDatabase _openConnection() {
    return LazyDatabase(() async {
      final dbFolder = await getApplicationDocumentsDirectory();
      final file = File('${dbFolder.path}/catalog.sqlite');
      return NativeDatabase.createInBackground(
        file,
        setup: (rawDb) {
          rawDb.execute('PRAGMA journal_mode = WAL;');
          rawDb.execute('PRAGMA synchronous = NORMAL;');
          rawDb.execute('PRAGMA foreign_keys = ON;');
          rawDb.execute('PRAGMA busy_timeout = 5000;');
          rawDb.execute('PRAGMA temp_store = MEMORY;');
          rawDb.execute('PRAGMA cache_size = -16000;');
          rawDb.execute('PRAGMA mmap_size = 67108864;');
        },
      );
    });
  }
}
