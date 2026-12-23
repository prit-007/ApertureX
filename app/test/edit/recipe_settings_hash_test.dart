import 'package:aperturex/edit/recipe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('settingsHash is deterministic for the same recipe', () {
    const a = EditRecipe.neutral;
    const b = EditRecipe.neutral;
    expect(a.settingsHash, b.settingsHash);
  });

  test('settingsHash changes when a develop control changes', () {
    const base = EditRecipe.neutral;
    final edited = base.copyWith(exposure: 1.0);
    expect(edited.settingsHash, isNot(base.settingsHash));
  });

  test('settingsHash changes when any listed control changes', () {
    const base = EditRecipe.neutral;
    final variants = <String, EditRecipe>{
      'contrast': base.copyWith(contrast: 25),
      'highlights': base.copyWith(highlights: 20),
      'shadows': base.copyWith(shadows: -20),
      'temperature': base.copyWith(temperature: 2000),
      'clarity': base.copyWith(clarity: 30),
      'rotation': base.copyWith(rotation: 3),
      'flipH': base.copyWith(flipH: true),
      'vignetteMidpoint': base.copyWith(vignetteMidpoint: 0.7),
      'grainSize': base.copyWith(grainSize: 0.6),
      'gradeGlobalSat': base.copyWith(gradeGlobalSat: 0.4),
      'shaderLabPreset': base.copyWith(shaderLabPreset: 2),
      'blurAmount': base.copyWith(blurAmount: 0.5),
      'denoiseLuma': base.copyWith(denoiseLuma: 0.3),
    };
    for (final entry in variants.entries) {
      expect(
        entry.value.settingsHash,
        isNot(base.settingsHash),
        reason: 'changing ${entry.key} must invalidate the settings hash',
      );
    }
  });

  test('settingsHash is unchanged for identical recipes', () {
    const base = EditRecipe.neutral;
    const again = EditRecipe.neutral;
    expect(again.settingsHash, base.settingsHash);
  });
}
