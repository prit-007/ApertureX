import 'dart:typed_data';

import 'package:aperturex/gallery/gallery_album.dart';
import 'package:aperturex/gallery/gallery_asset.dart';
import 'package:aperturex/gallery/gallery_controller.dart';
import 'package:aperturex/gallery/gallery_source.dart';
import 'package:aperturex/gallery/thumbnail_memory_cache.dart';
import 'package:aperturex/ui/common/filmstrip.dart';
import 'package:aperturex/ui/common/looks_sheet.dart';
import 'package:aperturex/ui/lightroom/looks_presets_panel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeGallerySource implements GallerySource {
  _FakeGallerySource(this.assets);
  final List<GalleryAsset> assets;

  @override
  final ThumbnailMemoryCache thumbnailCache = ThumbnailMemoryCache();

  @override
  Future<GalleryPermission> requestPermission() async =>
      GalleryPermission.granted;

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<List<GalleryAlbum>> listAlbums() async => const [];

  @override
  Future<List<GalleryAsset>> listImages({
    int limit = 500,
    String? albumId,
  }) async =>
      assets.take(limit).toList();

  @override
  Future<Uint8List> loadImage(String id) async => Uint8List(0);
  @override
  Future<Uint8List> loadPreview(String id, {int maxDim = 1600}) async =>
      Uint8List(0);
  @override
  Future<Uint8List> loadThumbnail(String id, {int size = 256}) async =>
      Uint8List(0);
}

void main() {
  testWidgets(
    'LooksPresetsPanel switches between compact horizontal strip and responsive grid on tall/desktop bounds',
    (tester) async {
      // Compact horizontal strip (<300 height, <560 width)
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 390,
                height: 240,
                child: LooksPresetsPanel(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('preset-filmstrip-list')), findsOneWidget);
      expect(find.byKey(const Key('preset-responsive-grid')), findsNothing);

      // Tall & wide desktop/foldable panel: toggles cleanly to responsive grid
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 440,
                height: 540,
                child: LooksPresetsPanel(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('preset-layout-toggle')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('preset-responsive-grid')), findsOneWidget);
    },
  );

  testWidgets(
    'Filmstrip adapts thumbnail dimensions between compact phone and desktop widths',
    (tester) async {
      const assets = [
        GalleryAsset(id: 'a', width: 100, height: 100),
        GalleryAsset(id: 'b', width: 100, height: 100),
      ];

      final container = ProviderContainer(
        overrides: [
          gallerySourceProvider.overrideWithValue(_FakeGallerySource(assets)),
        ],
      );
      addTearDown(container.dispose);
      await container.read(galleryControllerProvider.notifier).load();

      // Compact phone width (360)
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(width: 360, child: Filmstrip()),
            ),
          ),
        ),
      );
      await tester.pump();
      final compactSize = tester.getSize(
        find.byKey(const Key('filmstrip-thumbnail-a')),
      );

      // Desktop width (1280)
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(width: 1280, child: Filmstrip()),
            ),
          ),
        ),
      );
      await tester.pump();
      final desktopSize = tester.getSize(
        find.byKey(const Key('filmstrip-thumbnail-a')),
      );

      expect(desktopSize.width, greaterThan(compactSize.width));
    },
  );

  testWidgets(
    'LooksSheet renders responsive grid on unfolded/desktop width without overflow',
    (tester) async {
      tester.view.physicalSize = const Size(900, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: LooksSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('looks-sheet-catalog-grid')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
