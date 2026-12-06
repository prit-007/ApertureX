import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/mask_effect.dart';

void main() {
  test('maskEffect has name, adjust, group, favorite, fields', () {
    const effect = MaskEffect(
      name: 'Soften Skin',
      adjust: MaskEffectAdjust(clarity: -0.4, texture: -0.2),
      group: 'Portrait',
      favorite: true,
      fields: ['clarity', 'texture'],
      withAmount: false,
      brush: BrushSettings(
        size: 0.08,
        feather: 60,
        flow: 75,
        density: 100,
        autoMask: true,
      ),
    );
    expect(effect.name, 'Soften Skin');
    expect(effect.adjust.clarity, -0.4);
    expect(effect.adjust.texture, -0.2);
    expect(effect.group, 'Portrait');
    expect(effect.favorite, isTrue);
    expect(effect.fields, ['clarity', 'texture']);
    expect(effect.brush?.autoMask, isTrue);
  });

  test('a mask effect round-trips through the engine lceffect JSON', () {
    const effect = MaskEffect(
      name: 'Soften Skin',
      adjust: MaskEffectAdjust(clarity: -0.4, amount: 0.8),
      group: 'Portrait',
      favorite: true,
      fields: ['clarity'],
      withAmount: true,
      brush: BrushSettings(size: 0.08, autoMask: true),
    );

    final decoded = MaskEffect.fromJson(effect.toJson());

    expect(decoded.name, effect.name);
    expect(decoded.adjust.clarity, -0.4);
    expect(decoded.adjust.amount, 0.8);
    expect(decoded.group, 'Portrait');
    expect(decoded.favorite, isTrue);
    expect(decoded.fields, ['clarity']);
    expect(decoded.withAmount, isTrue);
    expect(decoded.brush?.autoMask, isTrue);
  });

  test('applyTo only writes the fields the effect declares', () {
    const effect = MaskEffect(
      name: 'Clarity only',
      adjust: MaskEffectAdjust(clarity: -0.4, saturation: 0.5),
      fields: ['clarity'],
    );

    final applied = effect.applyTo(<String, double>{
      'clarity': 0.2,
      'saturation': 0.1,
    });

    expect(applied['clarity'], -0.4);
    expect(applied['saturation'], 0.1);
  });
}
