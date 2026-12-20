import 'dart:typed_data';

import 'package:aperturex/gallery/gallery_asset.dart';
import 'package:aperturex/gallery/gallery_controller.dart';
import 'package:aperturex/gallery/gallery_screen.dart';
import 'package:aperturex/gallery/gallery_source.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final sampleAsset = GalleryAsset(
    id: 'photo-1',
    width: 1200,
    height: 1600,
    created: DateTime(2025, 1, 1),
    title: 'IMG_001.jpg',
  );
  // Minimal 1x1 transparent PNG so Image.memory renders cleanly.
  final png1x1 = Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);

  test('GalleryController updates permission to granted after retry', () async {
    final source = FakeGallerySource(
      assets: [sampleAsset],
      thumbnails: {'photo-1': png1x1},
      permissionSequence: [GalleryPermission.denied, GalleryPermission.granted],
    );
    final container = ProviderContainer(
      overrides: [gallerySourceProvider.overrideWithValue(source)],
    );
    addTearDown(container.dispose);

    final controller = container.read(galleryControllerProvider.notifier);

    await controller.load();
    var state = container.read(galleryControllerProvider);
    expect(state.permission, GalleryPermission.denied);
    expect(state.permissionDenied, isTrue);
    expect(state.assets, isEmpty);

    await controller.requestAccessAgain();
    state = container.read(galleryControllerProvider);
    expect(state.permission, GalleryPermission.granted);
    expect(state.permissionDenied, isFalse);
    expect(state.assets, hasLength(1));
  });

  testWidgets(
    'GalleryScreen reloads on AppLifecycleState.resumed when permission was denied',
    (tester) async {
      final source = FakeGallerySource(
        assets: [sampleAsset],
        thumbnails: {'photo-1': png1x1},
        permissionSequence: [
          GalleryPermission.denied,
          GalleryPermission.granted,
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [gallerySourceProvider.overrideWithValue(source)],
          child: const MaterialApp(
            home: GalleryScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ApertureX needs your photos'), findsOneWidget);

      // Simulate returning from Android Settings after granting permission.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('ApertureX needs your photos'), findsNothing);
    },
  );
}
