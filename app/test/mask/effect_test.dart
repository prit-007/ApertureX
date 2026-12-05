import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/mask_effect.dart';

void main() {
  test('maskEffect has name, adjust, group, favorite, fields', () {
    const effect = MaskEffect(
      id: 'soften_skin',
      name: 'Soften Skin',
      adjust: {'clarity': -0.4, 'texture': -0.2},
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
    expect(effect.adjust['clarity'], -0.4);
    expect(effect.group, 'Portrait');
    expect(effect.favorite, isTrue);
    expect(effect.fields, ['clarity', 'texture']);
    expect(effect.brush?.autoMask, isTrue);
  });
}
