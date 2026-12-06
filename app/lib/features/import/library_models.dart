import 'package:flutter/foundation.dart';

import '../../src/rust/api/import.dart' as rust_import;
import '../../src/rust/api/query.dart' as rust_query;

/// Dart summary model for an imported/catalogued photo from Rust.
@immutable
class LibraryPhotoSummary {
  const LibraryPhotoSummary({
    required this.id,
    required this.fileName,
    required this.format,
    required this.width,
    required this.height,
    required this.rating,
    required this.modified,
  });

  factory LibraryPhotoSummary.fromRust(rust_query.PhotoInfo info) =>
      LibraryPhotoSummary(
        id: info.id.toInt(),
        fileName: info.fileName,
        format: info.format,
        width: info.width,
        height: info.height,
        rating: info.rating,
        modified: info.modified,
      );

  final int id;
  final String fileName;
  final String format;
  final int width;
  final int height;
  final int rating;
  final bool modified;
}

/// Dart summary model for `AxEngine.libraryOverview()`.
@immutable
class LibraryOverviewSummary {
  const LibraryOverviewSummary({
    required this.total,
    required this.edited,
    required this.unedited,
    required this.deleted,
    required this.albumCount,
  });

  factory LibraryOverviewSummary.fromRust(rust_query.LibraryOverview o) =>
      LibraryOverviewSummary(
        total: o.all,
        edited: o.edited,
        unedited: o.unedited,
        deleted: o.deleted,
        albumCount: o.albums.length,
      );

  final int total;
  final int edited;
  final int unedited;
  final int deleted;
  final int albumCount;
}

/// Dart summary model for `AxEngine.importPhotos(...)`.
@immutable
class LibraryImportSummary {
  const LibraryImportSummary({
    required this.importedIds,
    required this.duplicates,
    required this.existingIds,
    required this.failedFiles,
  });

  factory LibraryImportSummary.fromRust(rust_import.ImportReport r) =>
      LibraryImportSummary(
        importedIds: r.imported.map((e) => e.toInt()).toList(),
        duplicates: r.duplicates,
        existingIds: r.existing.map((e) => e.toInt()).toList(),
        failedFiles: List<String>.from(r.failed),
      );

  final List<int> importedIds;
  final int duplicates;
  final List<int> existingIds;
  final List<String> failedFiles;

  int get importedCount => importedIds.length;
}
