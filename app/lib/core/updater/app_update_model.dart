/// Status of the OTA update pipeline.
enum UpdateStatus {
  idle,
  checking,
  upToDate,
  updateAvailable,
  downloading,
  downloaded,
  error,
}

/// Outcome of an update check.
///
/// The three states are deliberately distinct: a failed check must never be
/// reported as "you are up to date", otherwise a user on a plane (or behind a
/// firewall) is told there is no update when the check never actually ran.
class UpdateCheckResult {
  const UpdateCheckResult.upToDate()
      : release = null,
        error = null;

  const UpdateCheckResult.available(AppReleaseInfo this.release) : error = null;

  const UpdateCheckResult.failed(String this.error) : release = null;

  /// The newer release, when one exists.
  final AppReleaseInfo? release;

  /// Why the check failed, when it did.
  final String? error;

  /// Whether a newer release is available.
  bool get hasUpdate => release != null;

  /// Whether the check itself failed (network, HTTP status, malformed body).
  bool get failed => error != null;
}

/// Release metadata retrieved from GitHub Releases API.
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tagName,
    required this.version,
    required this.releaseName,
    required this.changelog,
    required this.htmlUrl,
    required this.apkDownloadUrl,
    required this.apkSizeBytes,
    required this.publishedAt,
    required this.isPrerelease,
  });

  factory AppReleaseInfo.fromJson(Map<String, dynamic> json) {
    final tagName = json['tag_name'] as String? ?? '';
    final version = tagName.startsWith('v') ? tagName.substring(1) : tagName;
    final releaseName = json['name'] as String? ?? tagName;
    final changelog = json['body'] as String? ?? '';
    final htmlUrl = json['html_url'] as String? ?? '';
    final isPrerelease = json['prerelease'] as bool? ?? false;
    final publishedStr = json['published_at'] as String?;
    final publishedAt = publishedStr != null
        ? DateTime.tryParse(publishedStr) ?? DateTime.now()
        : DateTime.now();

    String? apkUrl;
    int? apkSize;

    final assets = json['assets'] as List<dynamic>?;
    if (assets != null) {
      for (final asset in assets) {
        if (asset is Map<String, dynamic>) {
          final name = (asset['name'] as String? ?? '').toLowerCase();
          if (name.endsWith('.apk')) {
            apkUrl = asset['browser_download_url'] as String?;
            apkSize = asset['size'] as int?;
            break;
          }
        }
      }
    }

    return AppReleaseInfo(
      tagName: tagName,
      version: version,
      releaseName: releaseName,
      changelog: changelog,
      htmlUrl: htmlUrl,
      apkDownloadUrl: apkUrl,
      apkSizeBytes: apkSize,
      publishedAt: publishedAt,
      isPrerelease: isPrerelease,
    );
  }
  final String tagName;
  final String version;
  final String releaseName;
  final String changelog;
  final String htmlUrl;
  final String? apkDownloadUrl;
  final int? apkSizeBytes;
  final DateTime publishedAt;
  final bool isPrerelease;
}
