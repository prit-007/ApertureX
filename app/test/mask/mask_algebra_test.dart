import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/edit/mask_algebra.dart';

void main() {
  test('maskJoinAdd produces max coverage', () {
    expect(joinAdd([0.2, 0.8], [0.5, 0.3]), [0.5, 0.8]);
  });

  test('maskJoinSubtract produces a * (1 - c)', () {
    final res = joinSubtract([0.2, 0.8], [0.5, 0.3]);
    expect(res[0], closeTo(0.1, 1e-6));
    expect(res[1], closeTo(0.56, 1e-6));
  });

  test('maskJoinIntersect produces a * c', () {
    final res = joinIntersect([0.2, 0.8], [0.5, 0.3]);
    expect(res[0], closeTo(0.1, 1e-6));
    expect(res[1], closeTo(0.24, 1e-6));
  });

  test('MatteKind codes match Rust MatteKind', () {
    expect(MatteKind.sky.code, 0);
    expect(MatteKind.person.code, 1);
    expect(MatteKind.skin.code, 2);
    expect(MatteKind.hair.code, 3);
    expect(MatteKind.teeth.code, 4);
    expect(MatteKind.glasses.code, 5);
    expect(MatteKind.fromCode(3), MatteKind.hair);
    expect(MatteKind.fromCode(99), isNull);
  });

  test('MaskOverlayView has all 6 visualization modes', () {
    expect(MaskOverlayView.values, hasLength(6));
  });
}
