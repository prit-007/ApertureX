import 'dart:typed_data';

import 'package:photo_manager/photo_manager.dart';

import 'gallery_album.dart';
import 'gallery_asset.dart';
import 'gallery_source.dart';
import 'thumbnail_memory_cache.dart';

/// Real [GallerySource] backed by `photo_manager` (scoped storage safe).
class PhotoGallerySource implements GallerySource {
  @override
  final ThumbnailMemoryCache thumbnailCache = ThumbnailMemoryCache();

  static const int _maxEntityCacheSize = 1000;
  final Map<String, AssetEntity> _entityCache = {};

  void _cacheEntity(String id, AssetEntity entity) {
    _entityCache.remove(id);
    if (_entityCache.length >= _maxEntityCacheSize) {
      _entityCache.remove(_entityCache.keys.first);
    }
    _entityCache[id] = entity;
  }

  static const PermissionRequestOption _permissionOption =
      PermissionRequestOption(
        androidPermission: AndroidPermission(
          type: RequestType.image,
          mediaLocation: false,
        ),
      );

  /// Requests photo access. Re-calling after a denial re-prompts on Android
  /// (where the OS allows it); when it is permanently denied the app should
  /// send the user to settings instead ([openAppSettings]).
  @override
  Future<GalleryPermission> requestPermission() async {
    // Check live permission state first so Android 11 OEM ROMs (Vivo/MIUI/Realme)
    // do not re-prompt or lag when the user already granted access in Settings.
    var result = await PhotoManager.getPermissionState(
      requestOption: _permissionOption,
    );
    if (!result.isAuth && !result.hasAccess) {
      result = await PhotoManager.requestPermissionExtend(
        requestOption: _permissionOption,
      );
      if (!result.isAuth && !result.hasAccess) {
        // Re-check once after prompt returns in case the ROM reports stale state.
        result = await PhotoManager.getPermissionState(
          requestOption: _permissionOption,
        );
      }
    }
    if (result.isAuth || result.hasAccess) {
      return result.isLimited
          ? GalleryPermission.limited
          : GalleryPermission.granted;
    }
    return GalleryPermission.denied;
  }

  @override
  Future<void> openAppSettings() => PhotoManager.openSetting();

  @override
  Future<List<GalleryAlbum>> listAlbums() async {
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      filterOption: FilterOptionGroup()
        ..addOrderOption(
          const OrderOption(type: OrderOptionType.createDate, asc: false),
        ),
    );
    // Resolve album asset counts concurrently in parallel rather than sequentially
    return await Future.wait(
      paths.map((p) async {
        final count = await p.assetCountAsync;
        return GalleryAlbum(
          id: p.id,
          name: p.name,
          count: count,
        );
      }),
    );
  }

  @override
  Future<List<GalleryAsset>> listImages({
    int limit = 500,
    String? albumId,
  }) async {
    final path = await _pathFor(albumId);
    if (path == null) return const [];
    const pageSize = 500;
    final entities = <AssetEntity>[];
    var page = 0;
    while (entities.length < limit) {
      final remaining = limit - entities.length;
      final size = remaining < pageSize ? remaining : pageSize;
      final chunk = await path.getAssetListPaged(page: page, size: size);
      if (chunk.isEmpty) break;
      entities.addAll(chunk);
      if (chunk.length < size) break;
      page++;
    }
    for (final e in entities) {
      _cacheEntity(e.id, e);
    }
    return [
      for (final e in entities)
        GalleryAsset(
          id: e.id,
          width: e.width,
          height: e.height,
          created: e.createDateTime,
          modified: e.modifiedDateTime,
          title: e.title,
          mimeType: e.mimeType,
          type: e.type.index,
          relativePath: e.relativePath,
          isFavorite: e.isFavorite,
          latitude: e.latitude,
          longitude: e.longitude,
        ),
    ];
  }

  Future<AssetPathEntity?> _pathFor(String? albumId) async {
    final filterOption = FilterOptionGroup()
      ..addOrderOption(
        const OrderOption(type: OrderOptionType.createDate, asc: false),
      );
    if (albumId == null) {
      final recent = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        onlyAll: true,
        filterOption: filterOption,
      );
      if (recent.isNotEmpty && await recent.first.assetCountAsync > 0) {
        return recent.first;
      }
      // Fallback for OEM MediaStore quirks where `onlyAll: true` omits or
      // returns an empty virtual bucket even though image albums exist.
      final allPaths = await PhotoManager.getAssetPathList(
        type: RequestType.image,
        filterOption: filterOption,
      );
      for (final p in allPaths) {
        if (p.isAll && await p.assetCountAsync > 0) return p;
      }
      for (final p in allPaths) {
        if (await p.assetCountAsync > 0) return p;
      }
      return recent.isNotEmpty
          ? recent.first
          : (allPaths.isNotEmpty ? allPaths.first : null);
    }
    final paths = await PhotoManager.getAssetPathList(
      type: RequestType.image,
      filterOption: filterOption,
    );
    for (final p in paths) {
      if (p.id == albumId) return p;
    }
    return null;
  }

  Future<AssetEntity?> _resolveEntity(String id) async {
    final cached = _entityCache.remove(id);
    if (cached != null) {
      _entityCache[id] = cached;
      return cached;
    }
    final fetched = await AssetEntity.fromId(id);
    if (fetched != null) {
      _cacheEntity(id, fetched);
    }
    return fetched;
  }

  @override
  Future<Uint8List> loadImage(String id) async {
    final entity = await _resolveEntity(id);
    return await entity?.originBytes ?? Uint8List(0);
  }

  @override
  Future<Uint8List> loadPreview(String id, {int maxDim = 1600}) async {
    final entity = await _resolveEntity(id);
    if (entity == null) return Uint8List(0);
    // Never touch the full original for preview: the platform media store
    // returns a bounded, already-downscaled JPEG (fast, low-memory).
    return await entity.thumbnailDataWithSize(
          ThumbnailSize(maxDim, maxDim),
          quality: 90,
        ) ??
        Uint8List(0);
  }

  @override
  Future<Uint8List> loadThumbnail(String id, {int size = 200}) async {
    final entity = await _resolveEntity(id);
    return await entity?.thumbnailDataWithSize(ThumbnailSize(size, size)) ??
        Uint8List(0);
  }
}
