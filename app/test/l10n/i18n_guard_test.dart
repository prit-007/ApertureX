import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The 5 tool panels migrated to AppStrings in #164, plus the retouch toolbar
/// (Heal/Clone mode labels). The guard test verifies none of them regress to
/// bare Text('...') literals.
const _panelFiles = {
  'lib/ui/common/mask_controls.dart',
  'lib/ui/common/geometry_controls.dart',
  'lib/ui/common/retouch_controls.dart',
  'lib/ui/common/retouch_toolbar.dart',
  'lib/ui/common/blur_controls.dart',
  'lib/ui/common/optics_controls.dart',
};

/// The main gallery, export, print and settings surfaces. These are the
/// screens a user lands on first, so the advertised six-language support has
/// to hold there — a half-translated gallery is worse than an honestly
/// untranslated one.
const _screenFiles = {
  'lib/gallery/gallery_screen.dart',
  'lib/features/editor/export_screen.dart',
  'lib/features/editor/export_options_sheet.dart',
  'lib/settings/settings_screen.dart',
  'lib/features/print/print_screen.dart',
};

/// Strings that are deliberately not translated: format names, colour space
/// names, and bare numeric values have no meaning outside English.
const _allowedLiterals = {
  'JPEG',
  'PNG',
  'sRGB',
  '256 MB',
  '1024 MB',
  '2048 px',
  '1080 px',
  '720 px',
};

/// Regex matches simple `Text('...')` literals on a single line — the pattern
/// migrated in #164. Multi-line, dynamic (interpolated), or dynamic Text( calls
/// are not flagged.
final _bareTextRegex = RegExp(r"Text\('\s*[^$#]");

/// The same, but spanning newlines so a multi-line `Text(\n  '…',\n)` is
/// caught too. The literal itself must not contain an apostrophe or an
/// interpolation, otherwise it is a dynamic string rather than a static one.
final _staticLiteralRegex = RegExp(
  r"(?<![A-Za-z0-9_$])Text\s*\(\s*'([^$#']*)'",
);

List<String> _bareLiterals(String contents) {
  final found = <String>[];
  for (final m in _staticLiteralRegex.allMatches(contents)) {
    final literal = m.group(1)!;
    if (literal.trim().isEmpty) continue;
    if (_allowedLiterals.contains(literal)) continue;
    found.add(literal);
  }
  return found;
}

void main() {
  group('i18n guard', () {
    test('no bare Text literals outside AppStrings in #164 panel files', () {
      final violations = <String>[];

      for (final relPath in _panelFiles) {
        final file = File(relPath);
        if (!file.existsSync()) continue;
        final contents = file.readAsStringSync();
        final matches = _bareTextRegex.allMatches(contents);
        for (final m in matches) {
          // Skip if the Text argument already goes through AppStrings
          if (contents.substring(m.start, m.end).contains('AppStrings')) continue;
          violations.add('$relPath:${m.start}: ${m.group(0)}');
        }
      }

      expect(
        violations,
        isEmpty,
        reason: '''
Found bare Text('...') literals in #164 panel files that bypass AppStrings i18n.
Migrate each to AppStrings.of(context).xxx.

Violations:
${violations.join('\n')}
''',
      );
    });

    test(
      'no bare Text literals in the main gallery, export, print and settings screens',
      () {
        final violations = <String>[];

        for (final relPath in _screenFiles) {
          final file = File(relPath);
          if (!file.existsSync()) continue;
          final contents = file.readAsStringSync();
          for (final literal in _bareLiterals(contents)) {
            violations.add('$relPath: "$literal"');
          }
        }

        expect(
          violations,
          isEmpty,
          reason: '''
Found bare Text('...') literals in the main screens that bypass AppStrings.
The About screen advertises six-language support; these screens are where a
user lands first, so they have to be translated too.

Violations:
${violations.join('\n')}
''',
        );
      },
    );

    test('every AppStrings getter has all six locales', () {
      final file = File('lib/l10n/app_strings.dart');
      final contents = file.readAsStringSync();

      final getters = RegExp(
        r'String get (\w+) => _t\(\{(.*?)\n\s*\}, ',
        dotAll: true,
      ).allMatches(contents);

      final incomplete = <String>[];
      for (final m in getters) {
        final name = m.group(1)!;
        final body = m.group(2)!;
        for (final lang in ['es', 'de', 'fr', 'ja', 'zh']) {
          if (!body.contains("'$lang':")) {
            incomplete.add('$name ($lang)');
          }
        }
      }

      expect(
        incomplete,
        isEmpty,
        reason: '''
These AppStrings getters are missing a translation, so they silently fall back
to English in that locale.

Missing:
${incomplete.join('\n')}
''',
      );
    });

    test('every AppStrings formatter has all six locales', () {
      final file = File('lib/l10n/app_strings.dart');
      final contents = file.readAsStringSync();

      final formatters = RegExp(
        r'String (\w+)\([^)]*\) => _fmt\(\{(.*?)\n\s*\}, ',
        dotAll: true,
      ).allMatches(contents);

      final incomplete = <String>[];
      for (final m in formatters) {
        final name = m.group(1)!;
        final body = m.group(2)!;
        for (final lang in ['es', 'de', 'fr', 'ja', 'zh']) {
          if (!body.contains("'$lang':")) {
            incomplete.add('$name ($lang)');
          }
        }
      }

      expect(
        incomplete,
        isEmpty,
        reason: '''
These AppStrings formatters are missing a translation, so they silently fall
back to English in that locale.

Missing:
${incomplete.join('\n')}
''',
      );
    });

    test('the About screen claim matches what is actually translated', () {
      final about = File('lib/settings/about_screen.dart');
      expect(about.existsSync(), isTrue);

      final contents = about.readAsStringSync();
      expect(
        contents.contains('6-language i18n'),
        isFalse,
        reason: '''
The About screen advertises "6-language i18n", but only a subset of the UI is
translated. Either finish the migration or describe the scope accurately —
an overclaim here is the same kind of dishonesty as a mislabelled export
format.
''',
      );
    });
  });
}
