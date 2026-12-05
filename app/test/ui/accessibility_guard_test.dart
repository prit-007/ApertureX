import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Icon-only buttons are the most common accessibility failure in a photo
/// editor: the visible label is a glyph, so a screen reader announces
/// "button" with no name and the user has no idea what it does.
///
/// Flutter's own `IconButton` does not synthesise a label. The fix is either
/// a `tooltip:` (which doubles as the long-press hint) or an explicit
/// `Semantics(label: ...)` wrapper.
final _iconButtonRegex = RegExp(r'\bIconButton\s*\(');

/// Extracts the balanced parenthesised body that starts at [openIndex].
String _balancedBody(String source, int openIndex) {
  var depth = 0;
  for (var i = openIndex; i < source.length; i++) {
    final c = source[i];
    if (c == '(') {
      depth++;
    } else if (c == ')') {
      depth--;
      if (depth == 0) return source.substring(openIndex, i + 1);
    }
  }
  return source.substring(openIndex);
}

List<File> _dartFilesIn(String directory) {
  final dir = Directory(directory);
  if (!dir.existsSync()) return const [];
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();
}

void main() {
  group('accessibility guard', () {
    test('every IconButton has a tooltip or an explicit semantic label', () {
      final violations = <String>[];

      for (final file in _dartFilesIn('lib')) {
        final contents = file.readAsStringSync();
        for (final match in _iconButtonRegex.allMatches(contents)) {
          final body = _balancedBody(contents, match.end - 1);
          final hasTooltip = RegExp(r'tooltip\s*:').hasMatch(body);
          final hasSemantics = RegExp(r'\bSemantics\s*\(').hasMatch(body);
          if (hasTooltip || hasSemantics) continue;

          final line = contents.substring(0, match.start).split('\n').length;
          violations.add('${file.path}:$line');
        }
      }

      expect(
        violations,
        isEmpty,
        reason: '''
Found IconButtons with neither a tooltip nor a Semantics label. Screen readers
announce them as an unnamed button. Add `tooltip: '…'` (preferred, it also
shows a long-press hint) or wrap the button in `Semantics(label: '…')`.

Violations:
${violations.join('\n')}
''',
      );
    });

    test('every IconButton tooltip is a non-empty literal', () {
      final violations = <String>[];

      for (final file in _dartFilesIn('lib')) {
        final contents = file.readAsStringSync();
        for (final match in _iconButtonRegex.allMatches(contents)) {
          final body = _balancedBody(contents, match.end - 1);
          final tooltipMatch = RegExp(
            r'tooltip\s*:\s*(.*?)(?:,|\n\s*\})',
            dotAll: true,
          ).firstMatch(body);
          if (tooltipMatch == null) continue;

          final value = tooltipMatch.group(1)!.trim();
          final isEmptyLiteral = value.isEmpty || value == "''" || value == '""';
          if (!isEmptyLiteral) continue;

          final line = contents.substring(0, match.start).split('\n').length;
          violations.add('${file.path}:$line');
        }
      }

      expect(
        violations,
        isEmpty,
        reason: '''
Found IconButtons with an empty tooltip, which is the same as no label at all.

Violations:
${violations.join('\n')}
''',
      );
    });
  });
}
