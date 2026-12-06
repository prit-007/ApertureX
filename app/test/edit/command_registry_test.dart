import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/adjustment_layer.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/retouch_patch.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/edit/recipe_controller.dart';

void main() {
  test('recipeControllerUpdateRoutesThroughEngineExecute', () {
    final recorded = <(String, Map<String, dynamic>)>[];
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(recipeControllerProvider.notifier);
    controller.commandSink = (cmd, paramsJson) {
      recorded.add((cmd, jsonDecode(paramsJson) as Map<String, dynamic>));
    };

    controller.update(Parameter.exposure, 1.25);

    expect(recorded, isNotEmpty);
    expect(recorded.last.$1, 'develop.set');
    expect(recorded.last.$2['control'], 'exposure');
    expect(recorded.last.$2['value'], 1.25);
  });

  test('bwMixAndRedEyeSpotsRouteThroughTheCommandSink', () {
    final recorded = <(String, Map<String, dynamic>)>[];
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(recipeControllerProvider.notifier);
    controller.commandSink = (cmd, paramsJson) {
      recorded.add((cmd, jsonDecode(paramsJson) as Map<String, dynamic>));
    };

    controller.setBwMix(const <double>[0.5, -0.5]);
    expect(recorded.last.$1, 'develop.bwMix');
    expect(recorded.last.$2['bwMix'], hasLength(8));
    expect((recorded.last.$2['bwMix'] as List)[1], -0.5);
    expect(container.read(recipeControllerProvider).recipe.bwMix[0], 0.5);

    controller.setRedEyeSpots(const <RedEyeSpot>[RedEyeSpot(x: 0.25, y: 0.75)]);
    expect(recorded.last.$1, 'develop.redeye.set');
    expect(recorded.last.$2['spots'], hasLength(1));
    expect(container.read(recipeControllerProvider).recipe.redeyeSpots, hasLength(1));
  });

  test('structured edits are mirrored into the engine state', () {
    final recorded = <(String, Map<String, dynamic>)>[];
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(recipeControllerProvider.notifier);
    controller.commandSink = (cmd, paramsJson) {
      recorded.add((cmd, jsonDecode(paramsJson) as Map<String, dynamic>));
    };

    controller.addLayer(const AdjustmentLayer(maskKind: MaskKind.sky));
    expect(recorded.last.$1, 'develop.setState');
    expect(recorded.last.$2['section'], 'layers');
    expect(recorded.last.$2['value'], hasLength(1));

    controller.addRetouchPatch(
      const RetouchPatch(targetX: 0.5, targetY: 0.5, sourceX: 0.4, sourceY: 0.4),
    );
    expect(recorded.last.$2['section'], 'retouchPatches');
    expect(recorded.last.$2['value'], hasLength(1));

    controller.setGradeGlobal(blending: 0.8);
    expect(recorded.last.$2['section'], 'grading');
    expect((recorded.last.$2['value'] as Map)['blending'], 0.8);

    controller.applyCrop(crop: const <double>[0.1, 0.1, 0.9, 0.9]);
    expect(recorded.last.$2['section'], 'geometry');
    expect((recorded.last.$2['value'] as Map)['crop'], <double>[0.1, 0.1, 0.9, 0.9]);
  });

  test('recipeControllerUndoRedoRespectsEditFloor', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final controller = container.read(recipeControllerProvider.notifier);

    // Pre-open history step 1
    controller.update(Parameter.exposure, 0.5);
    controller.commit(label: 'Pre-open');

    // Photo opened in editor -> sets edit floor at current index (1)
    controller.setHistoryFloor();

    // Editor edits
    controller.update(Parameter.contrast, 0.3);
    controller.commit(label: 'Contrast');
    expect(container.read(recipeControllerProvider).index, 2);

    // Undo goes back to floor (1), and a second undo stops at floor (1)
    controller.undo();
    expect(container.read(recipeControllerProvider).index, 1);
    controller.undo();
    expect(container.read(recipeControllerProvider).index, 1);
  });
}
