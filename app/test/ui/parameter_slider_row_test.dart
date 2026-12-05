import 'package:aperturex/ui/common/parameter_slider_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

/// The custom-painted track merges its semantics into the gesture node, so the
/// slider is located by flag rather than by element ancestry.
/// The custom-painted tracks merge their semantics into the gesture node, so
/// the slider is located by flag rather than by element ancestry.
SemanticsFinder _sliderFinder() => find.semantics.byPredicate(
      (node) => node.getSemanticsData().flagsCollection.isSlider,
      describeMatch: (plurality) => 'a semantics node with the slider flag',
    );

SemanticsNode? _sliderNode(WidgetTester tester) {
  final matches = _sliderFinder().evaluate();
  return matches.isEmpty ? null : matches.single;
}

void main() {
  testWidgets('ParameterSliderRow renders label, slider, and formatted value', (tester) async {
    double currentValue = 0.5;
    var resetCalled = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: ParameterSliderRow(
                label: 'Clarity',
                value: currentValue,
                defaultValue: 0.0,
                min: -1.0,
                max: 1.0,
                sliderKey: const Key('test-slider'),
                onChanged: (val) => currentValue = val,
                onReset: () => resetCalled = true,
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Clarity'), findsOneWidget);
    expect(find.byKey(const Key('test-slider')), findsOneWidget);
    expect(find.text('+0.50'), findsOneWidget);

    // Double-tap label triggers reset
    await tester.tap(find.text('Clarity'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Clarity'));
    await tester.pumpAndSettle();

    expect(resetCalled, isTrue);
  });

  testWidgets('ParameterSliderRow fits 320dp viewport without overflow', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: ParameterSliderRow(
              label: 'Very Long Label Name',
              value: 0.75,
              defaultValue: 0.0,
              min: 0.0,
              max: 1.0,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('the scrub track exposes a labelled slider', (tester) async {
    final handle = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: ParameterSliderRow(
                label: 'Clarity',
                value: 0.5,
                defaultValue: 0.0,
                min: -1.0,
                max: 1.0,
                sliderKey: const Key('test-slider'),
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    final node = _sliderNode(tester);
    expect(node, isNotNull);
    final data = node!.getSemanticsData();
    expect(data.hasAction(SemanticsAction.increase), isTrue);
    expect(data.hasAction(SemanticsAction.decrease), isTrue);
    expect(data.label, contains('Clarity'));
    expect(data.value, '+0.50');

    handle.dispose();
  });

  testWidgets('the increase action nudges the scrub track up', (tester) async {
    final handle = tester.ensureSemantics();
    var current = 0.5;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: ParameterSliderRow(
                label: 'Clarity',
                value: current,
                defaultValue: 0.0,
                min: -1.0,
                max: 1.0,
                sliderKey: const Key('test-slider'),
                onChanged: (val) => current = val,
              ),
            ),
          ),
        ),
      ),
    );

    tester.semantics.performAction(
      _sliderFinder(),
      SemanticsAction.increase,
    );
    await tester.pumpAndSettle();

    expect(current, greaterThan(0.5));

    handle.dispose();
  });
}
