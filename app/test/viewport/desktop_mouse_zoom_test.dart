import 'package:aperturex/features/editor/editor_shortcuts.dart';
import 'package:aperturex/viewport/image_canvas.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('computeScrollZoomScale zooms in on scroll up and clamps bounds', () {
    final zoomedIn = computeScrollZoomScale(currentScale: 1.0, scrollDeltaY: -120);
    expect(zoomedIn, greaterThan(1.0));
    final zoomedOut = computeScrollZoomScale(currentScale: 1.0, scrollDeltaY: 120);
    expect(zoomedOut, 1.0);
    final maxClamped = computeScrollZoomScale(currentScale: 8.0, scrollDeltaY: -120);
    expect(maxClamped, 8.0);
  });

  test('zoom100Provider toggles between fit (false) and 100% (true)', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(zoom100Provider), isFalse);
    container.read(zoom100Provider.notifier).toggle();
    expect(container.read(zoom100Provider), isTrue);
  });
}
