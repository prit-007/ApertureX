import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/edit/tool_definition.dart';

void main() {
  test('applyTo sets the known parameters', () {
    const tool = ToolDefinition(
      name: 'x',
      params: {'contrast': 0.5, 'exposure': 1.0},
    );
    final recipe = tool.applyTo(EditRecipe.neutral);
    expect(recipe.contrast, 0.5);
    expect(recipe.exposure, 1.0);
  });

  test('unknown parameters are ignored and reported', () {
    const tool = ToolDefinition(name: 'x', params: {'nope': 1, 'contrast': 0.2});
    expect(tool.unknownParams(), ['nope']);
    expect(tool.applyTo(EditRecipe.neutral).contrast, 0.2);
  });

  test('encode/decode round-trips the look', () {
    const tool = ToolDefinition(
      name: 'Punch',
      description: 'pop',
      params: {'contrast': 0.3, 'vibrance': 0.3},
    );
    final decoded = ToolDefinition.decode(tool.encode());
    expect(decoded.name, 'Punch');
    expect(decoded.description, 'pop');
    expect(decoded.params, tool.params);
  });

  test('decode rejects non-object JSON', () {
    expect(
      () => ToolDefinition.decode('[1,2,3]'),
      throwsA(isA<FormatException>()),
    );
  });

  test('every built-in look applies with no unknown parameters', () {
    for (final tool in ToolLibrary.builtins) {
      expect(tool.unknownParams(), isEmpty, reason: tool.name);
      // Must not throw and must produce a valid recipe.
      final recipe = tool.applyTo(EditRecipe.neutral);
      expect(recipe.schemaVersion, EditRecipe.currentSchemaVersion);
    }
  });

  test('all built-in presets supply complete 3-way color wheels, 8-band HSL, and depth parameters', () {
    const requiredKeys = [
      'gradeShadowHue', 'gradeShadowSat', 'gradeShadowLum',
      'gradeMidHue', 'gradeMidSat', 'gradeMidLum',
      'gradeHighlightHue', 'gradeHighlightSat', 'gradeHighlightLum',
      'gradeBlending', 'gradeBalance',
      'blurFocalPoint', 'blurFocalRange', 'blurBokehShape', 'blurAmount',
    ];
    for (final tool in ToolLibrary.builtins) {
      for (final key in requiredKeys) {
        expect(
          tool.params.containsKey(key),
          isTrue,
          reason: '${tool.name} is missing parameter $key',
        );
      }
      expect(
        tool.hsl,
        isNotNull,
        reason: '${tool.name} must supply 8-band HSL mix',
      );
      expect(
        tool.hsl!.length,
        24,
        reason: '${tool.name} HSL must contain exactly 24 elements',
      );
    }
  });

  group('Preset strength amount semantics (Issue #169)', () {
    const tool = ToolDefinition(
      name: 'Moody Warmth',
      params: {
        'exposure': 1.0,
        'contrast': 0.4,
        'temperature': 0.6,
      },
      hsl: [0.2, 0.4, -0.6],
    );

    test('amount 0.0 (0%) keeps recipe at neutral baseline', () {
      final recipe = tool.applyTo(EditRecipe.neutral, amount: 0.0);
      expect(recipe.exposure, closeTo(0.0, 1e-4));
      expect(recipe.contrast, closeTo(0.0, 1e-4));
      expect(recipe.temperature, closeTo(0.0, 1e-4));
      expect(recipe.hsl, [0.0, 0.0, -0.0]);
    });

    test('amount 0.5 (50%) applies half-strength adjustments', () {
      final recipe = tool.applyTo(EditRecipe.neutral, amount: 0.5);
      expect(recipe.exposure, closeTo(0.5, 1e-4));
      expect(recipe.contrast, closeTo(0.2, 1e-4));
      expect(recipe.temperature, closeTo(0.3, 1e-4));
      expect(recipe.hsl[0], closeTo(0.1, 1e-4));
      expect(recipe.hsl[1], closeTo(0.2, 1e-4));
      expect(recipe.hsl[2], closeTo(-0.3, 1e-4));
    });

    test('amount 1.0 (100%) applies exact target parameters', () {
      final recipe = tool.applyTo(EditRecipe.neutral, amount: 1.0);
      expect(recipe.exposure, closeTo(1.0, 1e-4));
      expect(recipe.contrast, closeTo(0.4, 1e-4));
      expect(recipe.temperature, closeTo(0.6, 1e-4));
      expect(recipe.hsl, [0.2, 0.4, -0.6]);
    });

    test('amount 2.0 (200%) doubles parameters with proper clamping', () {
      final recipe = tool.applyTo(EditRecipe.neutral, amount: 2.0);
      expect(recipe.exposure, closeTo(2.0, 1e-4));
      expect(recipe.contrast, closeTo(0.8, 1e-4));
      // Temperature max clamp is 1.0
      expect(recipe.temperature, closeTo(1.0, 1e-4));
      expect(recipe.hsl[0], closeTo(0.4, 1e-4));
      expect(recipe.hsl[1], closeTo(0.8, 1e-4));
      expect(recipe.hsl[2], closeTo(-1.0, 1e-4)); // Clamped to -1.0
    });
  });

  test('lens blur presets apply with no unknown parameters', () {
    final blurTools = ToolLibrary.lensBlurLookTools();
    expect(blurTools.length, 5);
    for (final tool in blurTools) {
      expect(tool.unknownParams(), isEmpty, reason: tool.name);
      final recipe = tool.applyTo(EditRecipe.neutral);
      expect(recipe.blurEnabled, isTrue);
      expect(recipe.blurAmount, greaterThan(0.0));
    }
  });

  test('lens blur presets preserve bokeh shape and enabled state when scaled with amount < 1.0', () {
    final anamorphic = ToolLibrary.lensBlurLookTools().firstWhere((t) => t.name == 'Anamorphic 50');
      // At 40% strength, blur should still be enabled and bokehShape must remain 5 (catsEye)
      final recipe40 = anamorphic.applyTo(EditRecipe.neutral, amount: 0.4);
      expect(recipe40.blurEnabled, isTrue);
      expect(recipe40.blurBokehShape, 5);
    expect(recipe40.blurAmount, closeTo(0.75 * 0.4, 1e-4));

    // At 0% strength, amount is zero
    final recipe0 = anamorphic.applyTo(EditRecipe.neutral, amount: 0.0);
    expect(recipe0.blurEnabled, isFalse);
    expect(recipe0.blurAmount, 0.0);
  });
}
