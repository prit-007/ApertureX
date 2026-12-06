import 'dart:typed_data';

import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/edit/xmp_writer.dart';
import 'package:aperturex/engine/engine.dart';
import 'package:aperturex/features/editor/background_export_worker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_io/io.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ax_export_fidelity_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('writeXmp encodes recipe adjustments for DNG sidecar/embedding', () {
    final recipe = EditRecipe.neutral.copyWith(exposure: 1.5, contrast: 25);
    final xmp = writeXmp(recipe);
    expect(xmp, contains('Exposure2012'));
    expect(xmp, contains('Exposure2012="1.5"'));
  });

  test('background export worker routes PNG through graded executor', () async {
    final queueDir = '${tempDir.path}/queue';
    await Directory(queueDir).create(recursive: true);
    final srcFile = File('${tempDir.path}/src.bin');
    await srcFile.writeAsBytes(List<int>.filled(4 * 4 * 4, 100));
    final outPath = '${tempDir.path}/out.png';
    final recipe = EditRecipe.neutral.copyWith(exposure: 2.0);
    ExportFormat? seenFormat;
    double? seenExposure;

    final container = ProviderContainer(
      overrides: [
        exportExecutorProvider.overrideWithValue(
          (task, cancelToken, onProgress) async {
            seenFormat = task.format;
            seenExposure = task.recipe.exposure;
            onProgress(1.0);
            return Uint8List.fromList(List<int>.filled(8, 42));
          },
        ),
        exportSourceDecoderProvider.overrideWithValue(
          (bytes) async => RgbaImage(rgba: Uint8List(4 * 4 * 4), width: 4, height: 4),
        ),
        backgroundExportDirectoryProvider.overrideWithValue(
          () async => queueDir,
        ),
      ],
    );
    addTearDown(container.dispose);

    final worker = container.read(backgroundExportWorkerProvider.notifier);
    final id = worker.enqueue(
      sourcePath: srcFile.path,
      width: 4,
      height: 4,
      recipe: recipe,
      targetPath: outPath,
      format: ExportFormat.png,
    );

    while (worker.isRunning) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    final task =
        container.read(backgroundExportWorkerProvider).firstWhere((t) => t.id == id);
    expect(task.status, ExportTaskStatus.completed);
    expect(seenFormat, ExportFormat.png);
    expect(seenExposure, 2.0);
    expect(await File(outPath).readAsBytes(), List<int>.filled(8, 42));
  });
}
