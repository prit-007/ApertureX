import 'package:aperturex/edit/mask_range.dart';
import 'package:aperturex/ui/mask/range_mask_controls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('LuminanceRangeMask and DepthRangeMask round-trip through JSON', () {
    const luma = LuminanceRangeMask(lo: 0.3, hi: 0.85, feather: 0.12);
    expect(LuminanceRangeMask.fromJson(luma.toJson()), luma);

    const depth = DepthRangeMask(
      min: 0.15,
      max: 0.55,
      feather: 0.06,
      useDepthMap: false,
    );
    expect(DepthRangeMask.fromJson(depth.toJson()), depth);
  });

  testWidgets('RangeMaskControls toggles depth map and renders range slider', (
    tester,
  ) async {
    var useDepth = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => RangeMaskControls(
              isDepth: true,
              lo: 0.2,
              hi: 0.7,
              feather: 0.08,
              useDepthMap: useDepth,
              onRangeChanged: (_, _) {},
              onUseDepthMapChanged: (v) => setState(() => useDepth = v),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('range-mask-slider')), findsOneWidget);
    await tester.tap(find.byKey(const Key('range-mask-depth-toggle')));
    await tester.pumpAndSettle();
    expect(useDepth, isFalse);
  });
}
