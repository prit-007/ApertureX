import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:aperturex/edit/active_image.dart';
import 'package:aperturex/edit/adjustment_layer.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/settings/ai_consent.dart';
import 'package:aperturex/ui/common/mask_controls.dart';

void main() {
  testWidgets(
      'Lighting Split button runs segmentation once and creates Subject + Background pair',
      (tester) async {
    var segmentCalls = 0;
    final alphas = Float32List.fromList(List<double>.filled(256 * 256, 0.8));

    final container = ProviderContainer(
      overrides: [
        activeImageBytesProvider.overrideWith(_FixedActiveImageBytes.new),
        aiConsentProvider.overrideWith(_AlwaysGrantedAiConsent.new),
        subjectSegmenterProvider.overrideWithValue(
          (bytes, {int targetWidth = 256, int targetHeight = 256}) async {
            segmentCalls++;
            return alphas;
          },
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: MaskControls(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final splitBtn = find.byKey(const Key('mask-add-lighting-split'));
    expect(splitBtn, findsOneWidget);
    await tester.ensureVisible(splitBtn);
    await tester.tap(splitBtn);
    await tester.pumpAndSettle();

    expect(segmentCalls, 1);
    final layers = container.read(recipeControllerProvider).recipe.layers;
    expect(layers.length, 2);

    expect(layers[0].maskKind, MaskKind.bitmap);
    expect(layers[0].inverted, isFalse);
    expect(layers[0].exposure, closeTo(0.30, 1e-6));
    expect(layers[0].shadows, closeTo(0.15, 1e-6));
    expect(layers[0].aiIntent, 'subject');

    expect(layers[1].maskKind, MaskKind.bitmap);
    expect(layers[1].inverted, isTrue);
    expect(layers[1].exposure, closeTo(-0.35, 1e-6));
    expect(layers[1].temperature, closeTo(-8.0, 1e-6));
    expect(layers[1].aiIntent, 'background');
  });
}

class _FixedActiveImageBytes extends ActiveImageBytesNotifier {
  @override
  Uint8List? build() => Uint8List.fromList([1, 2, 3, 4]);
}

class _AlwaysGrantedAiConsent extends AiConsentNotifier {
  @override
  AiConsentStatus build() => AiConsentStatus.granted;
}
