import 'package:aperturex/features/editor/editor_shortcuts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('J shortcut is bound to toggleClipping', () {
    const jActivator = SingleActivator(LogicalKeyboardKey.keyJ);
    final intent = EditorShortcuts.bindings[jActivator];
    expect(intent, isNotNull);
    expect(intent!.action, EditorShortcutAction.toggleClipping);
  });
}
