import 'dart:typed_data';

import 'package:aperturex/edit/active_image.dart';
import 'package:aperturex/edit/adjustment_layer.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/features/denoise/denoise_manager_sheet.dart';
import 'package:aperturex/features/import/import_sheet.dart';
import 'package:aperturex/features/places/place_sheet.dart';
import 'package:aperturex/l10n/app_strings.dart';
import 'package:aperturex/settings/ai_consent.dart';
import 'package:aperturex/settings/settings_screen.dart';
import 'package:aperturex/ui/common/camera_profile_import_sheet.dart';
import 'package:aperturex/ui/common/optics_controls.dart';
import 'package:aperturex/ui/common/settings_sheet.dart';
import 'package:aperturex/ui/mask/ai_mask_actions.dart';
import 'package:aperturex/ui/mask/mask_inline_card.dart';
import 'package:aperturex/ui/mask/range_mask_controls.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/rust_engine.dart';

void main() {
  group('Phase 14-24 UI wiring', () {
    testWidgets('SettingsSheet exposes CameraProfileImportSheet action', (
      tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: Scaffold(body: SettingsSheet())),
        ),
      );

      final action = find.byKey(const Key('settings-import-camera-profile'));
      await tester.scrollUntilVisible(action, 200);
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      expect(action, findsOneWidget);

      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.byType(CameraProfileImportSheet), findsOneWidget);
    });

    testWidgets('MaskInlineCard renders RangeMaskControls for depthRange layer', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final layer = AdjustmentLayer.depthRange(depthMin: 0.2, depthMax: 0.6);
      container.read(recipeControllerProvider.notifier).addLayer(layer);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: MaskInlineCard(
                  i: 0,
                  layer: layer,
                  notifier: container.read(recipeControllerProvider.notifier),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(RangeMaskControls), findsOneWidget);
      final controls = tester.widget<RangeMaskControls>(
        find.byType(RangeMaskControls),
      );
      expect(controls.lo, closeTo(0.2, 0.01));
      expect(controls.hi, closeTo(0.6, 0.01));
      expect(find.byKey(const Key('range-mask-min-core')), findsOneWidget);
      expect(find.byKey(const Key('range-mask-max-core')), findsOneWidget);
    });

    testWidgets('SettingsScreen exposes Preview Cache clear action', (
      tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: SettingsScreen()),
        ),
      );

      final clearBtn = find.byKey(const Key('settings-clear-preview-cache'));
      await tester.scrollUntilVisible(clearBtn, 200);
      expect(clearBtn, findsOneWidget);
    });

    test('AppStrings defines gallery import, build previews, people, and cache keys', () {
      const strings = AppStrings(Locale('en'));
      expect(strings.galleryImportPhotos, isNotEmpty);
      expect(strings.galleryBuildPreviews, isNotEmpty);
      expect(strings.galleryPeopleAndFaces, isNotEmpty);
      expect(strings.galleryCatalogUndo, isNotEmpty);
      expect(strings.galleryCatalogRedo, isNotEmpty);
      expect(strings.settingsClearPreviewCache, isNotEmpty);
      expect(strings.settingsPreviewCacheTitle, isNotEmpty);
      expect(ImportSheet, isNotNull);
    });

    testWidgets('addAiObjectMask invokes objectSegmenterProvider and applies bounds', (
      tester,
    ) async {
      var called = false;
      final container = ProviderContainer(
        overrides: [
          objectSegmenterProvider.overrideWithValue((bytes, {double x = 0.5, double y = 0.5, String? text}) async {
            called = true;
            return const [0.1, 0.2, 0.8, 0.9];
          }),
        ],
      );
      addTearDown(container.dispose);
      container.read(activeImageBytesProvider.notifier).setBytes(Uint8List.fromList([1, 2, 3]));
      container.read(aiConsentProvider.notifier).grantConsent();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => ElevatedButton(
                  onPressed: () => addAiObjectMask(context, ref),
                  child: const Text('Segment'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Segment'));
      await tester.pumpAndSettle();

      expect(called, isTrue);
      final layers = container.read(recipeControllerProvider).recipe.layers;
      expect(layers, hasLength(1));
      expect(layers.first.maskKind, MaskKind.object);
      expect(layers.first.maskParams.sublist(0, 4), [0.1, 0.2, 0.8, 0.9]);
    });

    testWidgets('OpticsControls exposes Match lens profile action and applies LensDatabase profile', (
      tester,
    ) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: OpticsControls()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final matchBtn = find.byKey(const Key('optics-match-lens-profile'));
      expect(matchBtn, findsOneWidget);

      await tester.tap(matchBtn);
      await tester.pumpAndSettle();

      // Pick the first LensDatabase profile in the picker dialog/sheet
      await tester.tap(find.text('Sony FE 24-70mm F2.8 GM II'));
      await tester.pumpAndSettle();

      final recipe = container.read(recipeControllerProvider).recipe;
      expect(recipe.profileCorrections, isTrue);
      expect(recipe.profileDistortion, closeTo(0.32, 0.001));
      expect(recipe.profileVignetting, closeTo(0.45, 0.001));
    });

    testWidgets('PlaceSheet renders GeoNames import, GPX action, and CC-BY attribution', (
      tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(home: Scaffold(body: PlaceSheet())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('place-import-geonames')), findsOneWidget);
      expect(find.byKey(const Key('place-import-gpx')), findsOneWidget);
      expect(find.textContaining('GeoNames (geonames.org), CC-BY 4.0'), findsOneWidget);
    });

    testWidgets('DenoiseManagerSheet displays models with licence and speed badges', (
      tester,
    ) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: DenoiseManagerSheet(
                initialModels: [
                  {
                    'id': 'bm3d-cpu',
                    'name': 'BM3D Bayer Denoiser',
                    'licence': 'GPL-3.0',
                    'speed': 'medium',
                  },
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('BM3D Bayer Denoiser'), findsOneWidget);
      expect(find.textContaining('GPL-3.0'), findsOneWidget);
      expect(find.textContaining('medium'), findsOneWidget);
    });

    test(
      'Phase 30 blendDoubleExposure and heifProbe bridge works',
      () async {
        await initRustEngine();
        final base = Uint8List.fromList([0, 0, 0, 255]);
        final overlay = Uint8List.fromList([200, 100, 50, 255]);
        final out = await AxEngine.blendDoubleExposure(
          base: base,
          overlay: overlay,
          width: 1,
          height: 1,
          opacity: 0.5,
          mode: 0,
        );
        expect(out[0], closeTo(100, 2));
        expect(
          () => AxEngine.heifProbe(Uint8List.fromList([1, 2, 3, 4])),
          throwsA(anything),
        );
      },
      skip: rustEngineSkipReason,
    );
  });
}
