import 'package:aperturex/settings/app_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sidebarSideProvider and layoutDensityProvider update cleanly', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(container.read(sidebarSideProvider), SidebarSide.auto);
    expect(container.read(layoutDensityProvider), LayoutDensity.comfortable);

    container.read(sidebarSideProvider.notifier).set(SidebarSide.left);
    container.read(layoutDensityProvider.notifier).set(LayoutDensity.compact);

    expect(container.read(sidebarSideProvider), SidebarSide.left);
    expect(container.read(layoutDensityProvider), LayoutDensity.compact);
  });
}
