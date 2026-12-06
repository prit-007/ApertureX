import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../viewport/compare_hold.dart';
import 'recipe_controller.dart';
import 'snapshots_provider.dart';

/// Whether the editor shows the captured "before" settings (Phase 13
/// before/after view).
///
/// The "before" state is captured per photo: the first press stores the
/// current recipe, later presses toggle between the captured settings and the
/// live edit.
class BeforeAfterView extends Notifier<bool> {
  @override
  bool build() => false;

  /// Toggles the before/after view.
  void toggle() {
    if (state) {
      _showAfter();
    } else {
      _showBefore();
    }
  }

  void _showBefore() {
    final controller = ref.read(recipeControllerProvider.notifier);
    var before = ref.read(recipeControllerProvider).beforeRecipe;
    if (before == null) {
      controller.captureBefore();
      before = ref.read(recipeControllerProvider).beforeRecipe;
    }
    if (before == null) return;
    // The compare machinery renders the captured recipe next to the live edit.
    ref.read(snapshotCompareRecipeProvider.notifier).setRecipe(before);
    if (!ref.read(snapshotCompareEnabledProvider)) {
      ref.read(snapshotCompareEnabledProvider.notifier).toggle();
    }
    ref.read(compareHoldProvider.notifier).set(true);
    state = true;
  }

  void _showAfter() {
    if (ref.read(snapshotCompareEnabledProvider)) {
      ref.read(snapshotCompareEnabledProvider.notifier).toggle();
    }
    ref.read(snapshotCompareRecipeProvider.notifier).setRecipe(null);
    ref.read(compareHoldProvider.notifier).set(false);
    state = false;
  }
}

final beforeAfterViewProvider =
    NotifierProvider<BeforeAfterView, bool>(BeforeAfterView.new);
