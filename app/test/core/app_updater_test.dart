import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:aperturex/core/updater/app_update_model.dart';
import 'package:aperturex/core/updater/app_updater.dart';

void main() {
  group('Version Comparison', () {
    test('correctly identifies newer semantic versions', () {
      expect(AppUpdater.isNewerVersion('v0.2.0', '0.1.0'), isTrue);
      expect(AppUpdater.isNewerVersion('0.1.1', '0.1.0'), isTrue);
      expect(AppUpdater.isNewerVersion('1.0.0', '0.9.9'), isTrue);
      expect(AppUpdater.isNewerVersion('v1.0.1+5', '1.0.0'), isTrue);
    });

    test('correctly identifies older or equal versions as not newer', () {
      expect(AppUpdater.isNewerVersion('0.1.0', '0.1.0'), isFalse);
      expect(AppUpdater.isNewerVersion('v0.1.0', '0.1.0'), isFalse);
      expect(AppUpdater.isNewerVersion('0.0.9', '0.1.0'), isFalse);
      expect(AppUpdater.isNewerVersion('v0.0.1', '0.1.0'), isFalse);
    });
  });

  group('Update check outcome', () {
    test('a network failure is reported as failed, not as "up to date"', () async {
      final result = await AppUpdater.checkForUpdate(
        fetcher: () async => throw const SocketException('network unreachable'),
      );

      expect(result.failed, isTrue);
      expect(result.hasUpdate, isFalse);
      expect(result.error, isNotNull);
      expect(result.error, isNotEmpty);
    });

    test('a non-200 response is reported as failed', () async {
      final result = await AppUpdater.checkForUpdate(
        fetcher: () async => throw const HttpException('HTTP 403'),
      );

      expect(result.failed, isTrue);
      expect(result.hasUpdate, isFalse);
    });

    test('an older published release is reported as up to date', () async {
      final result = await AppUpdater.checkForUpdate(
        fetcher: () async => _releaseJson('v0.0.1'),
        currentVersionOverride: '9.9.9',
      );

      expect(result.failed, isFalse);
      expect(result.hasUpdate, isFalse);
    });

    test('a newer published release is reported as available', () async {
      final result = await AppUpdater.checkForUpdate(
        fetcher: () async => _releaseJson('v99.0.0'),
        currentVersionOverride: '0.0.1',
      );

      expect(result.failed, isFalse);
      expect(result.hasUpdate, isTrue);
      expect(result.release?.version, '99.0.0');
    });

    test('the fallback version constant matches the shipped pubspec version', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final match = RegExp(r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+\+\d+)', multiLine: true)
          .firstMatch(pubspec);
      expect(match, isNotNull, reason: 'pubspec.yaml has no version');
      expect(
        AppUpdater.currentVersion,
        match!.group(1),
        reason: 'AppUpdater.currentVersion is stale — a stale fallback makes '
            'the updater offer an already-installed version as an upgrade',
      );
    });
  });

  group('AppReleaseInfo JSON parsing', () {
    test('parses GitHub release response with APK asset', () {
      const jsonStr = '''
      {
        "tag_name": "v0.2.0",
        "name": "ApertureX v0.2.0 - Neural Plugins & Lossless DNG",
        "body": "### Features\\n- Declarative ONNX plugins\\n- Lossless CFA DNG export",
        "html_url": "https://github.com/prit-007/ApertureX/releases/tag/v0.2.0",
        "published_at": "2026-10-17T12:00:00Z",
        "prerelease": false,
        "assets": [
          {
            "name": "aperturex-v0.2.0.apk",
            "size": 42000000,
            "browser_download_url": "https://github.com/prit-007/ApertureX/releases/download/v0.2.0/aperturex-v0.2.0.apk"
          },
          {
            "name": "checksums.txt",
            "size": 512,
            "browser_download_url": "https://github.com/prit-007/ApertureX/releases/download/v0.2.0/checksums.txt"
          }
        ]
      }
      ''';

      final Map<String, dynamic> data = jsonDecode(jsonStr) as Map<String, dynamic>;
      final release = AppReleaseInfo.fromJson(data);

      expect(release.tagName, 'v0.2.0');
      expect(release.version, '0.2.0');
      expect(release.releaseName, 'ApertureX v0.2.0 - Neural Plugins & Lossless DNG');
      expect(release.changelog, contains('Declarative ONNX plugins'));
      expect(release.apkDownloadUrl, 'https://github.com/prit-007/ApertureX/releases/download/v0.2.0/aperturex-v0.2.0.apk');
      expect(release.apkSizeBytes, 42000000);
      expect(release.isPrerelease, isFalse);
    });
  });
}

String _releaseJson(String tag) => jsonEncode({
      'tag_name': tag,
      'name': 'ApertureX $tag',
      'body': 'notes',
      'html_url': 'https://example.invalid/$tag',
      'published_at': '2026-10-17T12:00:00Z',
      'prerelease': false,
      'assets': <Map<String, dynamic>>[],
    });

