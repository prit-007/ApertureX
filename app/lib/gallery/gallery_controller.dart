import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import 'gallery_album.dart';
import 'gallery_asset.dart';
import 'gallery_source.dart';

/// Gallery + album + multi-selection state.
class GalleryState {
  const GalleryState({
    this.assets = const [],
    this.albums = const [],
    this.selected = const {},
    this.loading = false,
    this.albumsLoading = false,
    this.selectionMode = false,
    this.selectedAlbumId,
    this.permission,
    this.error,
  });

  final List<GalleryAsset> assets;
  final List<GalleryAlbum> albums;
  final Set<String> selected;
  final bool loading;
  /// True while album metadata is being fetched in the background after the
  /// fast initial photo load (cold-launch optimization).
  final bool albumsLoading;
  final bool selectionMode;

  /// null = the default "Recent / all" stream.
  final String? selectedAlbumId;

  /// Latest photo-permission result (null until first requested).
  final GalleryPermission? permission;
  final String? error;

  int get selectedCount => selected.length;
  bool isSelected(String id) => selected.contains(id);

  /// True once access has been requested and refused.
  bool get permissionDenied => permission == GalleryPermission.denied;

  String get title => selectedAlbumId == null
      ? 'Recent'
      : albums
            .firstWhere(
              (a) => a.id == selectedAlbumId,
              orElse: () => const GalleryAlbum(id: '', name: 'Album', count: 0),
            )
            .name;

  GalleryState copyWith({
    List<GalleryAsset>? assets,
    List<GalleryAlbum>? albums,
    Set<String>? selected,
    bool? loading,
    bool? albumsLoading,
    bool? selectionMode,
    Object? selectedAlbumId = _unset,
    GalleryPermission? permission,
    String? error,
  }) => GalleryState(
    assets: assets ?? this.assets,
    albums: albums ?? this.albums,
    selected: selected ?? this.selected,
    loading: loading ?? this.loading,
    albumsLoading: albumsLoading ?? this.albumsLoading,
    selectionMode: selectionMode ?? this.selectionMode,
    selectedAlbumId: identical(selectedAlbumId, _unset)
        ? this.selectedAlbumId
        : selectedAlbumId as String?,
    permission: permission ?? this.permission,
    error: error,
  );

  static const Object _unset = Object();
}

/// The app overrides this with a `photo_manager`-backed source; tests override
/// it with a [FakeGallerySource].
final gallerySourceProvider = Provider<GallerySource>(
  (ref) => throw UnimplementedError('gallerySourceProvider must be overridden'),
);

class GalleryController extends Notifier<GalleryState> {
  Future<void>? _inFlightLoad;
  int _assetGeneration = 0;
  int _albumGeneration = 0;

  @override
  GalleryState build() => const GalleryState();

  Future<void> load() {
    if (_inFlightLoad != null) return _inFlightLoad!;
    final future = _loadInternal();
    _inFlightLoad = future;
    return future;
  }

  Future<void> _loadInternal() async {
    final assetGen = ++_assetGeneration;
    state = state.copyWith(loading: true, error: null, albumsLoading: true);
    final source = ref.read(gallerySourceProvider);
    try {
      final permission = await source.requestPermission();
      if (!ref.mounted || assetGen != _assetGeneration) return;
      if (!permission.canRead) {
        axLog(LogDomain.permission, 'Photo access denied', level: LogLevel.warning);
        state = state.copyWith(loading: false, albumsLoading: false, permission: permission);
        return;
      }

      // Fast path: load up to 2000 recent images so larger libraries show
      // older photos without requiring pagination UI changes.
      final assets = await source.listImages(
        limit: 2000,
        albumId: state.selectedAlbumId,
      );
      if (!ref.mounted || assetGen != _assetGeneration) return;
      axLog(LogDomain.gallery, 'Loaded ${assets.length} photo(s)');
      state = state.copyWith(
        assets: assets,
        loading: false,
        permission: permission,
      );

      // Background: load album metadata without blocking the first frame.
      unawaited(_loadAlbums(permission));
    } catch (e) {
      if (!ref.mounted || assetGen != _assetGeneration) return;
      axLog(LogDomain.gallery, 'Gallery load failed: $e', level: LogLevel.error);
      state = state.copyWith(loading: false, albumsLoading: false, error: '$e');
    } finally {
      _inFlightLoad = null;
    }
  }

  /// Loads album metadata in the background after the fast initial photo load.
  /// Errors here don't clear already-loaded assets.
  Future<void> _loadAlbums(GalleryPermission permission) async {
    final albumGen = ++_albumGeneration;
    try {
      final source = ref.read(gallerySourceProvider);
      final albums = await source.listAlbums();
      if (!ref.mounted || albumGen != _albumGeneration) return;
      state = state.copyWith(albums: albums, albumsLoading: false);
    } catch (e) {
      if (!ref.mounted || albumGen != _albumGeneration) return;
      axLog(LogDomain.gallery, 'Album load failed: $e', level: LogLevel.error);
      state = state.copyWith(
        albumsLoading: false,
        error: state.error ?? '$e',
      );
    }
  }

  /// Switches to [albumId] (null = Recent) and reloads that album's photos.
  Future<void> selectAlbum(String? albumId) async {
    if (state.selectedAlbumId == albumId) return;
    if (_inFlightLoad != null) {
      await _inFlightLoad;
      if (!ref.mounted) return;
    }
    axLog(LogDomain.gallery, 'Opened album ${albumId ?? 'Recent'}');
    final assetGen = ++_assetGeneration;
    // Keep showing existing assets while loading the new album's photos,
    // so the gallery never appears empty during the transition.
    state = state.copyWith(
      selectedAlbumId: albumId,
      selected: const {},
      selectionMode: false,
      loading: true,
      error: null,
    );
    try {
      final assets = await ref
          .read(gallerySourceProvider)
          .listImages(limit: 2000, albumId: albumId);
      if (!ref.mounted || assetGen != _assetGeneration) return;
      state = state.copyWith(assets: assets, loading: false);
    } catch (e) {
      if (!ref.mounted || assetGen != _assetGeneration) return;
      state = state.copyWith(loading: false, error: '$e');
    }
  }

  /// Re-requests a denied permission (the "prompt again" path).
  Future<void> requestAccessAgain() {
    if (_inFlightLoad != null) return _inFlightLoad!;
    return load();
  }

  /// Opens the OS settings page for a permanently-denied permission.
  Future<void> openSettings() =>
      ref.read(gallerySourceProvider).openAppSettings();

  void startSelection(String id) =>
      state = state.copyWith(selectionMode: true, selected: {id});

  void toggle(String id) {
    final selected = {...state.selected};
    if (!selected.remove(id)) selected.add(id);
    state = state.copyWith(
      selected: selected,
      selectionMode: selected.isNotEmpty,
    );
  }

  void clearSelection() =>
      state = state.copyWith(selected: const {}, selectionMode: false);

  void selectAll() => state = state.copyWith(
    selectionMode: true,
    selected: {for (final asset in state.assets) asset.id},
  );
}

final galleryControllerProvider =
    NotifierProvider<GalleryController, GalleryState>(GalleryController.new);
