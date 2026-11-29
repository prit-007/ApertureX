import 'package:aperturex/features/editor/editor_shortcuts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('J, P, Z shortcuts are bound to clipping, pick, and 100% zoom', () {
    const jActivator = SingleActivator(LogicalKeyboardKey.keyJ);
    const pActivator = SingleActivator(LogicalKeyboardKey.keyP);
    const zActivator = SingleActivator(LogicalKeyboardKey.keyZ);
    expect(EditorShortcuts.bindings[jActivator]?.action,
        EditorShortcutAction.toggleClipping);
    expect(EditorShortcuts.bindings[pActivator]?.action,
        EditorShortcutAction.pick);
    expect(EditorShortcuts.bindings[zActivator]?.action,
        EditorShortcutAction.toggleZoom100);
  });
}
