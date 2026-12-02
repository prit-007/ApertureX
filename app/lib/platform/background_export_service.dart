import 'package:flutter/services.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';

/// Android foreground-service bridge for the background export queue.
///
/// The service keeps the process alive while a full-resolution export runs,
/// holds a partial wake lock and shows a determinate progress notification.
///
/// Every call is best-effort: on platforms without the service (iOS, desktop,
/// tests) the methods resolve without doing anything, and the export queue
/// still runs — it simply is not protected from the OS suspending the app.
class BackgroundExportService {
  const BackgroundExportService._();

  static const MethodChannel _channel =
      MethodChannel('aperturex/background_export');

  /// Starts (or updates) the foreground service.
  static Future<void> start({
    required String title,
    double? progress,
  }) async {
    await _invoke('start', <String, dynamic>{
      'title': title,
      'progress': progress,
    });
  }

  /// Updates the progress notification of a running service.
  static Future<void> update({
    required String title,
    double? progress,
  }) async {
    await _invoke('update', <String, dynamic>{
      'title': title,
      'progress': progress,
    });
  }

  /// Stops the foreground service (the queue is empty).
  static Future<void> stop() async {
    await _invoke('stop', const <String, dynamic>{});
  }

  static Future<void> _invoke(
    String method,
    Map<String, dynamic> arguments,
  ) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // No service on this platform — the export still runs in-process.
    } catch (e, st) {
      axLog(
        LogDomain.export,
        'Background export service $method failed: $e',
        level: LogLevel.debug,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }
}
