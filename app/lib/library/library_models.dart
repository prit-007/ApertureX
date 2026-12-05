class PhotoInfo {
  const PhotoInfo({
    required this.id,
    required this.fileName,
    required this.format,
    required this.raw,
    required this.width,
    required this.height,
    this.captured = '',
    this.rating = 0,
    this.flag = 0,
    this.title = '',
    this.camera = '',
    this.lens = '',
    this.aspect = 1.0,
    this.imported = '',
    this.modified = false,
  });

  final int id;
  final String fileName;
  final String format;
  final bool raw;
  final int width;
  final int height;
  final String captured;
  final int rating;
  final int flag;
  final String title;
  final String camera;
  final String lens;
  final double aspect;
  final String imported;
  final bool modified;
}

class Facet {
  const Facet({required this.name, required this.count});
  final String name;
  final int count;
}

class AlbumInfo {
  const AlbumInfo({required this.id, required this.name, required this.count});
  final int id;
  final String name;
  final int count;
}

class LibraryOverview {
  const LibraryOverview({
    required this.all,
    required this.edited,
    required this.unedited,
    required this.recentlyAdded,
    required this.deleted,
    this.albums = const [],
    this.cameras = const [],
    this.keywords = const [],
    this.people = const [],
    this.places = const [],
  });

  final int all;
  final int edited;
  final int unedited;
  final int recentlyAdded;
  final int deleted;
  final List<AlbumInfo> albums;
  final List<Facet> cameras;
  final List<Facet> keywords;
  final List<Facet> people;
  final List<Facet> places;
}

class ImportReport {
  const ImportReport({
    required this.imported,
    required this.duplicates,
    required this.existing,
    required this.failed,
  });

  final List<int> imported;
  final int duplicates;
  final List<int> existing;
  final List<String> failed;
}
