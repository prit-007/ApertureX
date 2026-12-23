import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:universal_io/io.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../color/advanced_spec.dart';
import '../../color/blur_spec.dart';
import '../../color/grade_spec.dart';
import '../../color/optics_spec.dart';
import '../../color/spatial_spec.dart';
import '../../edit/adjustment_layer.dart';
import '../../edit/geometry_spec.dart';
import '../../edit/recipe.dart';
import '../../edit/xmp_writer.dart';
import '../../engine/engine.dart';
import '../../platform/background_export_service.dart';
import 'export_progress.dart';

/// Supported formats for the background export worker.
enum ExportFormat { jpeg, png, dng, tiff16, heic }

/// Lifecycle states for an individual export task.
enum ExportTaskStatus {
  pending,
  decoding,
  rendering,
  saving,
  completed,
  failed,
  cancelled,
}

/// Representation of a single queued or executing background export.
///
/// The task references its source **by path**, never by pixel buffer: a
/// 24 MP photo is ~96 MB of RGBA, so keeping one buffer per queued task
/// turned a five-photo batch into a 480 MB allocation. The source bytes live
/// on disk until the task runs, and the RGBA is materialised for the duration
/// of the export only.
class ExportTask {
  ExportTask({
    required this.id,
    required this.targetPath,
    required this.sourcePath,
    required this.recipe,
    required this.width,
    required this.height,
    this.format = ExportFormat.jpeg,
    this.quality = 90,
    this.maxDim,
    this.status = ExportTaskStatus.pending,
    this.progress = 0.0,
    this.errorMessage,
    this.cancelToken = 0,
    this.bytesWritten = 0,
    this.layers = const <AdjustmentLayer>[],
    this.lutAtlas,
    this.lutSize = 0,
  });

  final String id;
  final String targetPath;

  /// File on disk holding the source image bytes for this task.
  final String sourcePath;

  final EditRecipe recipe;
  final int width;
  final int height;
  final ExportFormat format;
  final int quality;
  final int? maxDim;
  final ExportTaskStatus status;
  final double progress;
  final String? errorMessage;
  final int cancelToken;
  final int bytesWritten;
  final List<AdjustmentLayer> layers;
  final Uint8List? lutAtlas;
  final int lutSize;

  bool get isTerminal =>
      status == ExportTaskStatus.completed ||
      status == ExportTaskStatus.failed ||
      status == ExportTaskStatus.cancelled;

  ExportTask copyWith({
    ExportTaskStatus? status,
    double? progress,
    String? errorMessage,
    int? cancelToken,
    int? bytesWritten,
  }) {
    return ExportTask(
      id: id,
      targetPath: targetPath,
      sourcePath: sourcePath,
      recipe: recipe,
      width: width,
      height: height,
      format: format,
      quality: quality,
      maxDim: maxDim,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      errorMessage: errorMessage ?? this.errorMessage,
      cancelToken: cancelToken ?? this.cancelToken,
      bytesWritten: bytesWritten ?? this.bytesWritten,
      layers: layers,
      lutAtlas: lutAtlas,
      lutSize: lutSize,
    );
  }

  /// The JSON form persisted to the on-disk queue manifest.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'targetPath': targetPath,
        'sourcePath': sourcePath,
        'recipe': recipe.toJson(),
        'width': width,
        'height': height,
        'format': format.name,
        'quality': quality,
        'maxDim': maxDim,
        'status': status.name,
        'progress': progress,
        'errorMessage': errorMessage,
        'bytesWritten': bytesWritten,
        'layers': [for (final layer in layers) layer.toJson()],
        'lutAtlasBase64': lutAtlas == null ? null : base64Encode(lutAtlas!),
        'lutSize': lutSize,
      };

  /// Rebuilds a task from its persisted form.
  ///
  /// A task that was mid-flight when the process died is restored as
  /// `pending` so it is retried rather than left stuck in `rendering`.
  static ExportTask? fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    final targetPath = json['targetPath'] as String?;
    final sourcePath = json['sourcePath'] as String?;
    final recipeJson = json['recipe'];
    if (id == null || targetPath == null || sourcePath == null) return null;
    if (recipeJson is! Map) return null;

    EditRecipe recipe;
    try {
      recipe = EditRecipe.fromJson(Map<String, Object?>.from(recipeJson));
    } catch (e, st) {
      axLog(
        LogDomain.export,
        'Background export task $id has an unreadable recipe: $e',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
      return null;
    }

    final layers = <AdjustmentLayer>[];
    final rawLayers = json['layers'];
    if (rawLayers is List) {
      for (final raw in rawLayers) {
        if (raw is Map) {
          try {
            layers.add(
              AdjustmentLayer.fromJson(Map<String, Object?>.from(raw)),
            );
          } catch (e, st) {
            // A malformed layer is dropped rather than failing the whole queue.
            axLog(
              LogDomain.export,
              'dropped malformed adjustment layer in export queue',
              level: LogLevel.warning,
              error: e.toString(),
              stack: st.toString(),
            );
          }
        }
      }
    }

    final lutBase64 = json['lutAtlasBase64'] as String?;
    Uint8List? lutAtlas;
    if (lutBase64 != null && lutBase64.isNotEmpty) {
      try {
        lutAtlas = base64Decode(lutBase64);
      } catch (e, st) {
        axLog(
          LogDomain.export,
          'failed to decode lutAtlasBase64 in export queue',
          level: LogLevel.warning,
          error: e.toString(),
          stack: st.toString(),
        );
        lutAtlas = null;
      }
    }

    final statusName = json['status'] as String?;
    var status = ExportTaskStatus.pending;
    for (final candidate in ExportTaskStatus.values) {
      if (candidate.name == statusName) status = candidate;
    }
    // A task that was mid-flight when the process died is restored as
    // `pending` so it is retried rather than left stuck in `rendering`.
    var restoredProgress = (json['progress'] as num?)?.toDouble() ?? 0.0;
    if (status != ExportTaskStatus.completed &&
        status != ExportTaskStatus.failed &&
        status != ExportTaskStatus.cancelled) {
      status = ExportTaskStatus.pending;
      restoredProgress = 0.0;
    }

    final formatName = json['format'] as String?;
    var format = ExportFormat.jpeg;
    for (final candidate in ExportFormat.values) {
      if (candidate.name == formatName) format = candidate;
    }

    return ExportTask(
      id: id,
      targetPath: targetPath,
      sourcePath: sourcePath,
      recipe: recipe,
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      format: format,
      quality: (json['quality'] as num?)?.toInt() ?? 90,
      maxDim: (json['maxDim'] as num?)?.toInt(),
      status: status,
      progress: restoredProgress,
      errorMessage: json['errorMessage'] as String?,
      bytesWritten: (json['bytesWritten'] as num?)?.toInt() ?? 0,
      layers: layers,
      lutAtlas: lutAtlas,
      lutSize: (json['lutSize'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Hook allowing tests to inject custom export execution logic.
typedef ExportExecutor = Future<Uint8List?> Function(
  ExportTask task,
  int cancelToken,
  void Function(double fraction) onProgress,
);

final exportExecutorProvider = Provider<ExportExecutor?>((ref) => null);

/// Decodes the source bytes of a queued export.
///
/// Overridable so the queue can be exercised without the Rust engine.
typedef ExportSourceDecoder = Future<RgbaImage> Function(Uint8List bytes);

final exportSourceDecoderProvider = Provider<ExportSourceDecoder>(
  (ref) => AxEngine.decodeImageRgba,
);

/// Resolves the directory that holds the queue manifest and the task sources.
///
/// Overridable so tests can point the queue at a temporary directory.
typedef BackgroundExportDirectoryResolver = Future<String> Function();

final backgroundExportDirectoryProvider =
    Provider<BackgroundExportDirectoryResolver>((ref) => _defaultDirectory);

Future<String> _defaultDirectory() async {
  final base = await getApplicationSupportDirectory();
  final dir = Directory('${base.path}/background_exports');
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir.path;
}

/// On-disk manifest of the queued background exports.
///
/// The manifest is what makes "background" true: a queued export survives the
/// editor screen closing, the app being backgrounded and the process being
/// killed. On the next launch the pending tasks are restored and resumed.
class BackgroundExportQueueStore {
  const BackgroundExportQueueStore(this.directory);

  /// Directory holding the manifest and the per-task source files.
  final String directory;

  static const String manifestName = 'queue.json';

  String get manifestPath => '$directory/$manifestName';

  /// Writes the manifest atomically (temp file + rename).
  Future<void> write(List<ExportTask> tasks) async {
    final dir = Directory(directory);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final payload = <String, dynamic>{
      'version': 1,
      'tasks': [for (final task in tasks) task.toJson()],
    };
    final tmp = File('$manifestPath.tmp');
    await tmp.writeAsString(jsonEncode(payload), flush: true);
    await tmp.rename(manifestPath);
  }

  /// Reads the persisted tasks, ignoring an unreadable or corrupt manifest.
  Future<List<ExportTask>> read() async {
    final file = File(manifestPath);
    if (!await file.exists()) return const <ExportTask>[];
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return const <ExportTask>[];
      final rawTasks = decoded['tasks'];
      if (rawTasks is! List) return const <ExportTask>[];
      final tasks = <ExportTask>[];
      for (final raw in rawTasks) {
        if (raw is Map) {
          final task = ExportTask.fromJson(Map<String, dynamic>.from(raw));
          if (task != null) tasks.add(task);
        }
      }
      return tasks;
    } catch (e, st) {
      axLog(
        LogDomain.export,
        'Background export manifest unreadable: $e',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
      return const <ExportTask>[];
    }
  }

  /// Removes the manifest and the source files it referenced.
  Future<void> clear() async {
    final file = File(manifestPath);
    if (await file.exists()) {
      try {
        await file.delete();
      } catch (e, st) {
        axLog(
          LogDomain.export,
          'Background export manifest delete failed: $e',
          level: LogLevel.debug,
          error: e.toString(),
          stack: st.toString(),
        );
      }
    }
  }
}

/// Riverpod provider for the singleton [BackgroundExportWorker].
final backgroundExportWorkerProvider =
    NotifierProvider<BackgroundExportWorker, List<ExportTask>>(
  BackgroundExportWorker.new,
);

/// Background export worker that keeps long-running exports alive even if the
/// editor screen unmounts or the process is killed.
///
/// - **Memory**: the source image lives on disk; the RGBA buffer only exists
///   while a task is actually running.
/// - **Durability**: the queue is persisted to disk and restored on launch.
/// - **Process survival**: on Android a foreground service holds a wake lock
///   and shows a determinate progress notification while the queue drains.
class BackgroundExportWorker extends Notifier<List<ExportTask>> {
  final _updateController = StreamController<ExportTask>.broadcast();
  bool _isProcessing = false;
  int _sequence = 0;
  BackgroundExportQueueStore? _store;
  bool _restored = false;

  Stream<ExportTask> get onTaskUpdate => _updateController.stream;

  @override
  List<ExportTask> build() {
    ref.onDispose(() {
      _updateController.close();
    });
    // Restore persisted tasks and resume them.
    Future<void>.microtask(_restore);
    return const [];
  }

  /// Whether the worker is currently executing a job.
  bool get isRunning => _isProcessing;

  /// Overall progress across all queued and running tasks in 0..1.
  double get overallProgress {
    if (state.isEmpty) return 0.0;
    final totalProgress = state.fold<double>(0.0, (sum, t) => sum + t.progress);
    return totalProgress / state.length;
  }

  /// The directory holding the queue manifest and the task source files.
  Future<String> _resolveDirectory() async {
    final existing = _store;
    if (existing != null) return existing.directory;
    final dir = await ref.read(backgroundExportDirectoryProvider)();
    _store = BackgroundExportQueueStore(dir);
    return dir;
  }

  /// Restores the persisted queue and resumes the pending tasks.
  Future<void> _restore() async {
    if (_restored) return;
    _restored = true;
    try {
      final dir = await _resolveDirectory();
      final store = BackgroundExportQueueStore(dir);
      final tasks = await store.read();
      if (tasks.isEmpty) return;
      final resumable = tasks
          .where((t) => t.status == ExportTaskStatus.pending)
          .toList(growable: false);
      if (resumable.isEmpty) return;
      state = resumable;
      for (final task in resumable) {
        _updateController.add(task);
      }
      axLog(
        LogDomain.export,
        'Resumed ${resumable.length} background export task(s)',
      );
      _drainQueue();
    } catch (e, st) {
      axLog(
        LogDomain.export,
        'Background export restore failed: $e',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }

  /// Persists the current queue to disk.
  Future<void> _persist() async {
    try {
      final dir = await _resolveDirectory();
      await BackgroundExportQueueStore(dir).write(state);
    } catch (e, st) {
      axLog(
        LogDomain.export,
        'Background export persist failed: $e',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }

  /// Enqueues a new background export task and kicks off the background processor.
  ///
  /// [sourcePath] points at a file holding the source image bytes; the worker
  /// reads and decodes it when the task runs, so the queue never holds a
  /// decoded frame in memory.
  String enqueue({
    required String sourcePath,
    required int width,
    required int height,
    required EditRecipe recipe,
    required String targetPath,
    ExportFormat format = ExportFormat.jpeg,
    int quality = 90,
    int? maxDim,
    List<AdjustmentLayer> layers = const <AdjustmentLayer>[],
    Uint8List? lutAtlas,
    int lutSize = 0,
  }) {
    final id = 'task_${DateTime.now().millisecondsSinceEpoch}_${_sequence++}';
    final task = ExportTask(
      id: id,
      sourcePath: sourcePath,
      width: width,
      height: height,
      recipe: recipe,
      targetPath: targetPath,
      format: format,
      quality: quality,
      maxDim: maxDim,
      layers: layers,
      lutAtlas: lutAtlas,
      lutSize: lutSize,
    );

    state = [...state, task];
    _updateController.add(task);
    unawaited(_persist());
    _drainQueue();
    return id;
  }

  /// Cancels an in-flight or pending export task.
  Future<void> cancel(String taskId) async {
    final index = state.indexWhere((t) => t.id == taskId);
    if (index == -1) return;
    final task = state[index];

    if (task.cancelToken > 0) {
      try {
        await AxEngine.exportCancelSet(task.cancelToken);
      } catch (e, st) {
        axLog(LogDomain.export, 'exportCancelSet error on task ${task.id}: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
      }
    }

    final updated = task.copyWith(status: ExportTaskStatus.cancelled);
    final next = [...state];
    next[index] = updated;
    state = next;
    _updateController.add(updated);
    unawaited(_persist());
  }

  /// Clears finished (completed/failed/cancelled) tasks from memory.
  void clearCompleted() {
    state = state.where((t) => !t.isTerminal).toList();
    unawaited(_persist());
  }

  void _updateTask(
    String id, {
    ExportTaskStatus? status,
    double? progress,
    String? errorMessage,
    int? cancelToken,
    int? bytesWritten,
  }) {
    if (!ref.mounted) return;
    final index = state.indexWhere((t) => t.id == id);
    if (index == -1) return;
    final task = state[index];
    final updated = task.copyWith(
      status: status,
      progress: progress,
      errorMessage: errorMessage,
      cancelToken: cancelToken,
      bytesWritten: bytesWritten,
    );
    final next = [...state];
    next[index] = updated;
    state = next;
    _updateController.add(updated);
    unawaited(_persist());
    unawaited(_syncService());
  }

  /// Keeps the Android foreground service in step with the queue.
  Future<void> _syncService() async {
    // The container may be disposed while a drain is still in flight.
    if (!ref.mounted) return;
    final active = state.where((t) => !t.isTerminal).length;
    if (active == 0) {
      await BackgroundExportService.stop();
      return;
    }
    await BackgroundExportService.start(
      title: 'Exporting $active photo${active == 1 ? '' : 's'}',
      progress: overallProgress,
    );
  }

  Future<void> _drainQueue() async {
    if (_isProcessing) return;
    _isProcessing = true;

    try {
      while (true) {
        if (!ref.mounted) return;
        final pending = state.cast<ExportTask?>().firstWhere(
          (t) => t?.status == ExportTaskStatus.pending,
          orElse: () => null,
        );
        if (pending == null) break;

        await _processTask(pending);
      }
    } finally {
      _isProcessing = false;
      await _syncService();
    }
  }

  Future<void> _processTask(ExportTask task) async {
    _updateTask(task.id, status: ExportTaskStatus.decoding, progress: 0.1);

    int cancelToken = 0;
    ExportProgressPoller? poller;
    File? tempFile;
    Uint8List? rgba;
    var sourceWidth = task.width;
    var sourceHeight = task.height;

    try {
      // Read the source from disk. The bytes are never held by the queue.
      final sourceFile = File(task.sourcePath);
      final sourceBytes = await sourceFile.readAsBytes();
      final decoded = await ref.read(exportSourceDecoderProvider)(sourceBytes);
      rgba = decoded.rgba;
      sourceWidth = decoded.width;
      sourceHeight = decoded.height;

      final customExecutor = ref.read(exportExecutorProvider);
      if (task.format == ExportFormat.jpeg && customExecutor == null) {
        try {
          cancelToken = await AxEngine.exportCancelNew();
        } catch (e, st) {
          axLog(LogDomain.export, 'exportCancelNew error: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
        }
        _updateTask(
          task.id,
          status: ExportTaskStatus.rendering,
          cancelToken: cancelToken,
          progress: 0.2,
        );

        if (cancelToken > 0) {
          poller = ExportProgressPoller(
            token: cancelToken,
            read: AxEngine.exportProgressFraction,
            onValue: (fraction) {
              _updateTask(
                task.id,
                progress: 0.2 + (fraction.clamp(0.0, 1.0) * 0.65),
              );
            },
          )..start();
        }
      } else {
        _updateTask(task.id, status: ExportTaskStatus.rendering, progress: 0.3);
      }

      Uint8List? exportedBytes;

      if (customExecutor != null) {
        exportedBytes = await customExecutor(
          task,
          cancelToken,
          (fraction) {
            _updateTask(
              task.id,
              progress: 0.2 + (fraction.clamp(0.0, 1.0) * 0.65),
            );
          },
        );
      } else {
        switch (task.format) {
          case ExportFormat.jpeg:
            exportedBytes = await AxEngine.exportJpegFull(
              rgba: rgba,
              width: sourceWidth,
              height: sourceHeight,
              spec: GradeSpec.fromRecipe(task.recipe),
              spatial: SpatialSpec.fromRecipe(task.recipe),
              optics: OpticsSpec.fromRecipe(task.recipe),
              geometry: GeometrySpec.fromRecipe(task.recipe),
              blur: LensBlurSpec.fromRecipe(task.recipe),
              advanced: AdvancedSpec.fromRecipe(task.recipe),
              quality: task.quality,
              maxDim: task.maxDim,
              cancelToken: cancelToken,
              layers: task.layers.isNotEmpty ? task.layers : task.recipe.layers,
              maskGroups: task.recipe.maskGroups,
              retouchPatches: task.recipe.retouchPatches,
              lutAtlas: task.lutAtlas,
              lutSize: task.lutSize,
            );
            break;
          case ExportFormat.png:
          case ExportFormat.tiff16:
          case ExportFormat.heic:
            exportedBytes = await AxEngine.exportEncoded(
              rgba: rgba,
              width: sourceWidth,
              height: sourceHeight,
              spec: GradeSpec.fromRecipe(task.recipe),
              format: task.format.name,
              spatial: SpatialSpec.fromRecipe(task.recipe),
              optics: OpticsSpec.fromRecipe(task.recipe),
              geometry: GeometrySpec.fromRecipe(task.recipe),
              blur: LensBlurSpec.fromRecipe(task.recipe),
              advanced: AdvancedSpec.fromRecipe(task.recipe),
              quality: task.quality,
              maxDim: task.maxDim,
              cancelToken: cancelToken,
              layers: task.layers.isNotEmpty ? task.layers : task.recipe.layers,
              maskGroups: task.recipe.maskGroups,
              retouchPatches: task.recipe.retouchPatches,
              lutAtlas: task.lutAtlas,
              lutSize: task.lutSize,
            );
            break;
          case ExportFormat.dng:
            final origBytes = await File(task.sourcePath).readAsBytes();
            exportedBytes = await AxEngine.exportDng(
              rawBytes: origBytes,
              xmp: writeXmp(task.recipe),
            );
            break;
        }
      }

      poller?.stop();

      // Check if cancelled during rendering
      final current = state.firstWhere((t) => t.id == task.id);
      if (current.status == ExportTaskStatus.cancelled || exportedBytes == null) {
        _updateTask(task.id, status: ExportTaskStatus.cancelled);
        return;
      }

      _updateTask(task.id, status: ExportTaskStatus.saving, progress: 0.9);

      // Atomic write directly to destination
      final targetFile = File(task.targetPath);
      await targetFile.parent.create(recursive: true);

      tempFile = File('${task.targetPath}.tmp_${task.id}');
      await tempFile.writeAsBytes(exportedBytes, flush: true);
      await tempFile.rename(task.targetPath);

      _updateTask(
        task.id,
        status: ExportTaskStatus.completed,
        progress: 1.0,
        bytesWritten: exportedBytes.length,
      );
    } catch (e) {
      poller?.stop();
      if (tempFile != null && await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (e, st) {
          axLog(LogDomain.export, 'Temp export file delete failure: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
        }
      }
      if (!ref.mounted) return;
      final current = state.cast<ExportTask?>().firstWhere(
        (t) => t?.id == task.id,
        orElse: () => null,
      );
      if (current?.status == ExportTaskStatus.cancelled) {
        return;
      }
      _updateTask(
        task.id,
        status: ExportTaskStatus.failed,
        errorMessage: e.toString(),
      );
    } finally {
      // The decoded frame is released as soon as the task is done with it.
      rgba = null;
      final sourceFile = File(task.sourcePath);
      if (await sourceFile.exists()) {
        try {
          await sourceFile.delete();
        } catch (e, st) {
          axLog(LogDomain.export, 'Export source cleanup failed: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
        }
      }
      if (cancelToken > 0) {
        try {
          await AxEngine.exportCancelDrop(cancelToken);
        } catch (e, st) {
          axLog(LogDomain.export, 'exportCancelDrop error: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
        }
      }
    }
  }
}
