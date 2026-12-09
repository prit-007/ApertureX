import 'dart:convert';
import 'package:universal_io/io.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../log/activity_log.dart';
import '../log/log_providers.dart';
import 'app_update_model.dart';

/// Fetches the raw JSON body of the GitHub "latest release" endpoint.
///
/// Injected so the update check can be exercised without a live network.
typedef ReleaseJsonFetcher = Future<String> Function();

/// Client for checking GitHub Releases and downloading OTA updates for ApertureX.
class AppUpdater {
  static const String currentVersion = '0.4.0+10';
  static const String githubRepo = 'prit-007/ApertureX';

  /// Dynamically extracts the app version from [PackageInfo] with fallback.
  static Future<String> getAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final build = info.buildNumber.isNotEmpty ? '+${info.buildNumber}' : '';
      final ver = '${info.version}$build';
      return ver.isNotEmpty ? ver : currentVersion;
    } catch (e, st) {
      axLog(LogDomain.app, 'AppUpdater PackageInfo load fallback: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
      return currentVersion;
    }
  }

  /// Compares two semantic version strings (e.g., 'v0.2.0' vs '0.1.0').
  /// Returns true if [remote] is strictly higher than [current].
  static bool isNewerVersion(String remote, String current) {
    try {
      final cleanRemote = remote
          .replaceFirst(RegExp(r'^[vV]'), '')
          .split('+')
          .first
          .split('-')
          .first;
      final cleanCurrent = current
          .replaceFirst(RegExp(r'^[vV]'), '')
          .split('+')
          .first
          .split('-')
          .first;

      final remoteParts = cleanRemote.split('.').map((s) => int.tryParse(s) ?? 0).toList();
      final currentParts = cleanCurrent.split('.').map((s) => int.tryParse(s) ?? 0).toList();

      final maxLen = remoteParts.length > currentParts.length ? remoteParts.length : currentParts.length;

      for (var i = 0; i < maxLen; i++) {
        final r = i < remoteParts.length ? remoteParts[i] : 0;
        final c = i < currentParts.length ? currentParts[i] : 0;

        if (r > c) return true;
        if (r < c) return false;
      }

      return false;
    } catch (e, st) {
      axLog(LogDomain.engine, 'AppUpdater version compare failed', level: LogLevel.warning, error: e.toString(), stack: st.toString());
      return false;
    }
  }

  /// Checks GitHub Releases API for the latest published release.
  ///
  /// Returns [UpdateCheckResult.available] when a newer release exists,
  /// [UpdateCheckResult.upToDate] when the installed build is current, and
  /// [UpdateCheckResult.failed] when the check could not be completed. The
  /// failed state is never collapsed into "up to date" — a network error must
  /// not tell the user they are on the latest build.
  static Future<UpdateCheckResult> checkForUpdate({
    ReleaseJsonFetcher? fetcher,
    HttpClient? client,
    String? repoOverride,
    String? currentVersionOverride,
  }) async {
    final curVer = currentVersionOverride ?? await getAppVersion();
    final repo = repoOverride ?? githubRepo;

    try {
      final body = await (fetcher ?? _githubReleaseFetcher(repo, client))();
      final json = jsonDecode(body) as Map<String, dynamic>;
      final release = AppReleaseInfo.fromJson(json);

      if (isNewerVersion(release.version, curVer)) {
        return UpdateCheckResult.available(release);
      }
      return const UpdateCheckResult.upToDate();
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'GitHub release check failed: $e',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
      return UpdateCheckResult.failed(e.toString());
    }
  }

  /// The default fetcher: GET the GitHub Releases "latest" endpoint.
  static ReleaseJsonFetcher _githubReleaseFetcher(String repo, HttpClient? client) {
    return () async {
      final uri = Uri.parse('https://api.github.com/repos/$repo/releases/latest');
      final httpClient = client ?? HttpClient();
      try {
        final request = await httpClient.getUrl(uri);
        request.headers.set('User-Agent', 'ApertureX-App');
        request.headers.set('Accept', 'application/vnd.github.v3+json');

        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException(
            'GitHub release check returned HTTP ${response.statusCode}',
            uri: uri,
          );
        }
        return await response.transform(utf8.decoder).join();
      } finally {
        if (client == null) {
          httpClient.close();
        }
      }
    };
  }

  /// Streams the APK download to [destinationPath], reporting byte progress.
  static Future<File> downloadApk(
    String url, {
    required String destinationPath,
    void Function(int received, int total)? onProgress,
    HttpClient? client,
  }) async {
    final uri = Uri.parse(url);
    final httpClient = client ?? HttpClient();
    try {
      final request = await httpClient.getUrl(uri);
      request.headers.set('User-Agent', 'ApertureX-App');

      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('Download failed with status: ${response.statusCode}');
      }

      final totalBytes = response.contentLength;
      var receivedBytes = 0;

      final file = File(destinationPath);
      if (await file.exists()) {
        await file.delete();
      }
      await file.create(recursive: true);

      final sink = file.openWrite();
      await response.forEach((chunk) {
        receivedBytes += chunk.length;
        if (onProgress != null) {
          onProgress(receivedBytes, totalBytes);
        }
        sink.add(chunk);
      });
      await sink.close();

      return file;
    } finally {
      if (client == null) {
        httpClient.close();
      }
    }
  }
}
