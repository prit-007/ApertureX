import 'dart:io';
import 'dart:typed_data';

import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/features/editor/background_export_worker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ProviderContainer container;
  late Directory tempDir;
  late String queueDir;

  /// A decoder that produces a fixed 4×4 frame without the Rust engine.
  Future<RgbaImage> fakeDecode(Uint8List bytes) async =>
      RgbaImage(rgba: Uint8List(4 * 4 * 4), width: 4, height: 4);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ax_bg_export_test_');
    queueDir = '${tempDir.path}/queue';
    await Directory(queueDir).create(recursive: true);
    container = ProviderContainer(
      overrides: [
        exportExecutorProvider.overrideWithValue(
          (task, cancelToken, onProgress) async {
            onProgress(0.5);
            await Future<void>.delayed(const Duration(milliseconds: 20));
            onProgress(1.0);
            return Uint8List.fromList([1, 2, 3, 4]);
          },
        ),
        exportSourceDecoderProvider.overrideWithValue(fakeDecode),
        backgroundExportDirectoryProvider.overrideWithValue(
          () async => queueDir,
        ),
      ],
    );
  });

  tearDown(() async {
    // The worker deletes the export source as soon as the task finishes, so
    // tearing the sandbox down while a drain is still in flight races the
    // recursive delete (the child file disappears under it). Drain first.
    final worker = container.read(backgroundExportWorkerProvider.notifier);
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (worker.isRunning && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    container.dispose();
    for (var attempt = 0; attempt < 5; attempt++) {
      if (!await tempDir.exists()) break;
      try {
        await tempDir.delete(recursive: true);
        break;
      } on PathNotFoundException {
        break;
      } on FileSystemException {
        // An unawaited manifest write may still be flushing inside queueDir.
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  });

  /// Writes a fake source file for a task and returns its path.
  Future<String> writeSource(String name) async {
    final path = '${tempDir.path}/$name';
    await File(path).writeAsBytes(Uint8List.fromList([1, 2, 3, 4]));
    return path;
  }

  /// Polls until [predicate] holds, or fails the test after [timeout].
  ///
  /// The queue writes its manifest asynchronously, so a fixed sleep is
  /// flaky under load — this waits for the observable state instead.
  Future<void> waitFor(
    bool Function() predicate, {
    Duration timeout = const Duration(seconds: 10),
    String reason = 'condition',
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (!predicate()) {
      if (DateTime.now().isAfter(deadline)) {
        fail('timed out after $timeout waiting for $reason');
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  test('ExportTask data model properties and transitions', () async {
    final task = ExportTask(
      id: 'test_1',
      targetPath: '${tempDir.path}/out.jpg',
      sourcePath: await writeSource('src_1.bin'),
      recipe: EditRecipe.neutral,
      width: 2,
      height: 2,
    );

    expect(task.isTerminal, isFalse);
    expect(task.progress, 0.0);
    expect(task.status, ExportTaskStatus.pending);

    final running = task.copyWith(
      status: ExportTaskStatus.rendering,
      progress: 0.5,
    );
    expect(running.status, ExportTaskStatus.rendering);
    expect(running.progress, 0.5);
    expect(running.isTerminal, isFalse);

    final done = running.copyWith(
      status: ExportTaskStatus.completed,
      progress: 1.0,
      bytesWritten: 1024,
    );
    expect(done.isTerminal, isTrue);
    expect(done.bytesWritten, 1024);
  });

  test('BackgroundExportWorker completes export and writes to file', () async {
    final worker = container.read(backgroundExportWorkerProvider.notifier);
    final targetPath = '${tempDir.path}/out.jpg';

    final taskId = worker.enqueue(
      sourcePath: await writeSource('src_2.bin'),
      width: 4,
      height: 4,
      recipe: EditRecipe.neutral,
      targetPath: targetPath,
    );

    expect(taskId, isNotEmpty);

    // Wait for queue to drain
    while (worker.isRunning) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    final task = container
        .read(backgroundExportWorkerProvider)
        .firstWhere((t) => t.id == taskId);
    expect(task.status, ExportTaskStatus.completed);
    expect(task.progress, 1.0);
    expect(task.bytesWritten, 4);
    expect(File(targetPath).existsSync(), isTrue);
  });

  test('the queue does not hold the decoded frame in memory', () async {
    final worker = container.read(backgroundExportWorkerProvider.notifier);
    final sourcePath = await writeSource('src_mem.bin');

    worker.enqueue(
      sourcePath: sourcePath,
      width: 4,
      height: 4,
      recipe: EditRecipe.neutral,
      targetPath: '${tempDir.path}/mem.jpg',
    );

    final task = container.read(backgroundExportWorkerProvider).first;
    // The task references the source by path only — no RGBA is retained.
    expect(task.sourcePath, sourcePath);
    expect(
      task.toJson().containsKey('rgba'),
      isFalse,
      reason: 'a persisted task must not carry a decoded frame',
    );
  });

  test('the source file is deleted once the task completes', () async {
    final worker = container.read(backgroundExportWorkerProvider.notifier);
    final sourcePath = await writeSource('src_cleanup.bin');

    worker.enqueue(
      sourcePath: sourcePath,
      width: 4,
      height: 4,
      recipe: EditRecipe.neutral,
      targetPath: '${tempDir.path}/cleanup.jpg',
    );

    while (worker.isRunning) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await waitFor(
      () => !File(sourcePath).existsSync(),
      reason: 'the export source to be cleaned up',
    );

    expect(File(sourcePath).existsSync(), isFalse);
  });

  test('the queue is persisted to disk and restored on the next launch',
      () async {
    final worker = container.read(backgroundExportWorkerProvider.notifier);
    final sourcePath = await writeSource('src_persist.bin');

    worker.enqueue(
      sourcePath: sourcePath,
      width: 4,
      height: 4,
      recipe: EditRecipe.neutral,
      targetPath: '${tempDir.path}/persist.jpg',
    );

    final manifest = File('$queueDir/queue.json');
    await waitFor(
      () => manifest.existsSync() && manifest.readAsStringSync().contains(sourcePath),
      reason: 'the queue manifest to mention the queued task',
    );
    expect(manifest.existsSync(), isTrue);
    expect(manifest.readAsStringSync(), contains(sourcePath));

    // A fresh worker (new process) restores the pending task.
    final restored = BackgroundExportQueueStore(queueDir).read();
    final tasks = await restored;
    expect(tasks, isNotEmpty);
    expect(tasks.first.sourcePath, sourcePath);
    expect(tasks.first.recipe.exposure, EditRecipe.neutral.exposure);
  });

  test('a task interrupted mid-flight is restored as pending', () async {
    final store = BackgroundExportQueueStore(queueDir);
    final task = ExportTask(
      id: 'task_interrupted',
      targetPath: '${tempDir.path}/interrupted.jpg',
      sourcePath: await writeSource('src_interrupted.bin'),
      recipe: EditRecipe.neutral,
      width: 4,
      height: 4,
      status: ExportTaskStatus.rendering,
      progress: 0.7,
    );
    await store.write([task]);

    final restored = await store.read();
    expect(restored, hasLength(1));
    expect(restored.first.status, ExportTaskStatus.pending);
    expect(restored.first.progress, 0.0);
  });

  test('a corrupt manifest is ignored instead of crashing the queue',
      () async {
    await File('$queueDir/queue.json').writeAsString('{not json');
    final tasks = await BackgroundExportQueueStore(queueDir).read();
    expect(tasks, isEmpty);
  });

  test('BackgroundExportWorker cancellation', () async {
    // Container with delayed mock executor to allow cancellation
    final delayedContainer = ProviderContainer(
      overrides: [
        exportExecutorProvider.overrideWithValue(
          (task, cancelToken, onProgress) async {
            await Future<void>.delayed(const Duration(milliseconds: 200));
            return Uint8List(10);
          },
        ),
        exportSourceDecoderProvider.overrideWithValue(fakeDecode),
        backgroundExportDirectoryProvider.overrideWithValue(
          () async => queueDir,
        ),
      ],
    );

    final worker = delayedContainer.read(backgroundExportWorkerProvider.notifier);
    final taskId = worker.enqueue(
      sourcePath: await writeSource('src_cancel.bin'),
      width: 4,
      height: 4,
      recipe: EditRecipe.neutral,
      targetPath: '${tempDir.path}/cancel_out.jpg',
    );

    // Immediately cancel
    await worker.cancel(taskId);

    final task = delayedContainer
        .read(backgroundExportWorkerProvider)
        .firstWhere((t) => t.id == taskId);
    expect(task.status, ExportTaskStatus.cancelled);
    expect(task.isTerminal, isTrue);

    worker.clearCompleted();
    expect(delayedContainer.read(backgroundExportWorkerProvider).isEmpty, isTrue);
    delayedContainer.dispose();
  });
}
