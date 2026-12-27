import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aperturex/features/ai_plugins/ai_plugin_model.dart';
import 'package:aperturex/features/ai_plugins/ai_plugin_store.dart';
import 'package:aperturex/src/rust/frb_generated.dart';

/// Mocks the blur API so [AiPluginNotifier] can sync plugins to the engine
/// without a native Rust library in unit tests.
class _AiPluginBlurApi extends Fake implements RustLibApi {
  final List<(String, String)> syncCalls = [];

  @override
  Future<bool> crateApiBlurSetActiveMlModel({
    required String task,
    required String path,
  }) async {
    syncCalls.add((task, path));
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _AiPluginBlurApi mockApi;

  setUpAll(() {
    mockApi = _AiPluginBlurApi();
    RustLib.initMock(api: mockApi);
  });

  setUp(() {
    mockApi.syncCalls.clear();
    SharedPreferences.setMockInitialValues({});
  });

  group('AiPluginStore', () {
    test('initializes with default built-in saliency model and community presets', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final state = container.read(aiPluginProvider);

      expect(state.installedPlugins, isNotEmpty);
      expect(state.installedPlugins.first.id, 'builtin-saliency');
      expect(state.installedPlugins.first.isBuiltIn, isTrue);

      expect(state.communityPlugins, isNotEmpty);
      expect(state.communityPlugins.any((p) => p.id == 'depth-anything-v2-small'), isTrue);
      expect(state.communityPlugins.any((p) => p.id == 'isnet-general-use'), isTrue);
    });

    test('adds custom AI plugin via URL and task', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(aiPluginProvider.notifier);

      await notifier.addCustomPlugin(
        name: 'My Custom Hair Matting',
        url: 'https://github.com/custom/model.onnx',
        task: AiTask.portraitHair,
        width: 1024,
        height: 1024,
      );

      final state = container.read(aiPluginProvider);
      expect(state.installedPlugins.length, 2);
      final added = state.installedPlugins.last;
      expect(added.name, 'My Custom Hair Matting');
      expect(added.task, AiTask.portraitHair);
      expect(added.sourceUrl, 'https://github.com/custom/model.onnx');
      expect(added.inputWidth, 1024);
      expect(added.inputHeight, 1024);
      expect(added.isEnabled, isTrue);
    });

    test('toggles and deletes installed custom plugins, protecting built-in', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(aiPluginProvider.notifier);

      await notifier.addCustomPlugin(
        name: 'Delete Me',
        url: 'https://github.com/test/delete.tflite',
        task: AiTask.skySegmentation,
      );

      var state = container.read(aiPluginProvider);
      final addedId = state.installedPlugins.last.id;
      await notifier.togglePlugin(addedId, false);
      state = container.read(aiPluginProvider);
      expect(state.installedPlugins.last.isEnabled, isFalse);

      await notifier.deletePlugin(addedId);
      state = container.read(aiPluginProvider);
      expect(state.installedPlugins.any((p) => p.id == addedId), isFalse);

      // Deleting built-in should be prevented
      await notifier.deletePlugin('builtin-saliency');
      state = container.read(aiPluginProvider);
      expect(state.installedPlugins.any((p) => p.id == 'builtin-saliency'), isTrue);
    });

    test('getActivePluginForTask returns active enabled model', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(aiPluginProvider.notifier);

      final activeSubject = notifier.getActivePluginForTask(AiTask.subjectSegmentation);
      expect(activeSubject, isNotNull);
      expect(activeSubject!.id, 'builtin-saliency');

      final activeDepth = notifier.getActivePluginForTask(AiTask.depthEstimation);
      expect(activeDepth, isNull);
    });

    test('installCommunityPlugin installs, writes local file, and activates for task', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(aiPluginProvider.notifier);

      final depthPlugin = kCommunityAiPlugins.firstWhere((p) => p.id == 'depth-anything-v2-small');
      await notifier.installCommunityPlugin(depthPlugin);

      final state = container.read(aiPluginProvider);
      final installedDepth = state.installedPlugins.firstWhere((p) => p.id == 'depth-anything-v2-small');
      expect(installedDepth.isInstalled, isTrue);
      expect(installedDepth.isEnabled, isTrue);
      expect(installedDepth.localPath, isNotNull);
      expect(state.activePluginPerTask[AiTask.depthEstimation], 'depth-anything-v2-small');

      final active = notifier.getActivePluginForTask(AiTask.depthEstimation);
      expect(active, isNotNull);
      expect(active!.id, 'depth-anything-v2-small');
      expect(active.task, AiTask.depthEstimation);
    });

    test('setActivePluginForTask switches handler and synchronizes active plugin', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(aiPluginProvider.notifier);

      await notifier.addCustomPlugin(
        name: 'Custom Segmenter',
        url: 'https://github.com/custom/seg.onnx',
        task: AiTask.subjectSegmentation,
      );

      final state = container.read(aiPluginProvider);
      final customPlugin = state.installedPlugins.last;
      expect(state.activePluginPerTask[AiTask.subjectSegmentation], customPlugin.id);

      // Switch back to built-in
      final switched = await notifier.setActivePluginForTask(AiTask.subjectSegmentation, 'builtin-saliency');
      expect(switched, isTrue);
      expect(notifier.getActivePluginForTask(AiTask.subjectSegmentation)!.id, 'builtin-saliency');
    });

    test('depth-anything-v2-small plugin has correct download metadata', () {
      final depthPlugin = kCommunityAiPlugins.firstWhere((p) => p.id == 'depth-anything-v2-small');
      expect(depthPlugin.downloadUrl, isNotNull);
      expect(depthPlugin.downloadUrl, contains('.onnx'));
      expect(depthPlugin.sha256, isNotNull);
      expect(depthPlugin.sha256, hasLength(64));
      expect(depthPlugin.fileSizeBytes, 27258801);
    });

    test('AiPluginModel round-trips downloadUrl through toJson/fromJson', () {
      const original = AiPluginModel(
        id: 'test-plugin',
        name: 'Test Plugin',
        description: 'A test',
        author: 'Test Author',
        task: AiTask.depthEstimation,
        sourceUrl: 'https://example.com/repo',
        downloadUrl: 'https://example.com/model.onnx',
        sha256: 'abcd1234',
        fileSizeBytes: 12345,
      );
      final json = original.toJson();
      final restored = AiPluginModel.fromJson(json);
      expect(restored.downloadUrl, 'https://example.com/model.onnx');
      expect(restored.sha256, 'abcd1234');
      expect(restored.fileSizeBytes, 12345);
    });

    test('sha256 digest is 64 hex characters', () {
      final digest = sha256.convert(utf8.encode('hello')).toString();
      expect(digest, hasLength(64));
    });
  });

  group('AI model availability gating', () {
    test('isDenoiseModelAvailable is false when no denoise plugin installed', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final store = container.read(aiPluginProvider);
      expect(store.isDenoiseModelAvailable, isFalse);
    });

    test('isAiModelAvailable is false for depthEstimation initially', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final store = container.read(aiPluginProvider);
      expect(store.isAiModelAvailable(AiTask.depthEstimation), isFalse);
    });

    test('isDenoiseModelAvailable becomes true after installing denoise plugin', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(aiPluginProvider.notifier);

      await notifier.addCustomPlugin(
        name: 'Test Neural Denoise',
        url: 'https://example.com/denoise.onnx',
        task: AiTask.denoise,
      );

      final store = container.read(aiPluginProvider.notifier);
      expect(store.isDenoiseModelAvailable, isTrue);
    });

    test('isDenoiseModelAvailable is false when denoise plugin is disabled', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(aiPluginProvider.notifier);

      await notifier.addCustomPlugin(
        name: 'Disabled Denoise',
        url: 'https://example.com/disabled.onnx',
        task: AiTask.denoise,
      );

      final addedId = notifier.state.installedPlugins.last.id;
      await notifier.togglePlugin(addedId, false);

      final store = container.read(aiPluginProvider.notifier);
      expect(store.isDenoiseModelAvailable, isFalse);
    });

    test('isAiModelAvailable becomes true after installing depth plugin', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(aiPluginProvider.notifier);

      await notifier.addCustomPlugin(
        name: 'Test Depth',
        url: 'https://example.com/depth.onnx',
        task: AiTask.depthEstimation,
      );

      final store = container.read(aiPluginProvider.notifier);
      expect(store.isAiModelAvailable(AiTask.depthEstimation), isTrue);
    });

    test('aiDenoiseAvailableProvider reflects store state', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final available = container.read(aiDenoiseAvailableProvider);
      expect(available, isFalse);
    });

    test('drops stale active plugin IDs on launch and clears engine slot', () async {
      const builtin = AiPluginModel(
        id: 'builtin-saliency',
        name: 'ApertureX On-Device Saliency',
        description: 'Default saliency model.',
        author: 'ApertureX Core',
        task: AiTask.subjectSegmentation,
        sourceUrl: 'https://github.com/prit-007/ApertureX',
        inputWidth: 512,
        inputHeight: 512,
        isBuiltIn: true,
        isInstalled: true,
        isEnabled: true,
      );
      SharedPreferences.setMockInitialValues({
        'aperturex_installed_ai_plugins': jsonEncode([
          builtin.toJson(),
        ]),
        'aperturex_active_ai_plugin_per_task':
            '${AiTask.depthEstimation.index}:missing-depth-plugin',
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(aiPluginProvider);
      await Future<void>.delayed(const Duration(milliseconds: 100));

      final state = container.read(aiPluginProvider);
      expect(state.activePluginPerTask.containsKey(AiTask.depthEstimation), isFalse);
      expect(mockApi.syncCalls, contains(('depth', '')));
    });

    test('installLocalOnnxFile imports, activates, and syncs local .onnx model', () async {
      final tmp = await Directory.systemTemp.createTemp('onnx_local_test_');
      addTearDown(() => tmp.delete(recursive: true));
      final fakeOnnx = File('${tmp.path}/custom_sky.onnx');
      await fakeOnnx.writeAsBytes(List<int>.filled(128, 7));

      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(aiPluginProvider.notifier);

      final installed = await notifier.installLocalOnnxFile(
        filePath: fakeOnnx.path,
        name: 'Custom Sky ONNX',
        task: AiTask.skySegmentation,
        width: 384,
        height: 384,
      );

      expect(installed.task, AiTask.skySegmentation);
      expect(installed.isInstalled, isTrue);
      expect(installed.inputWidth, 384);
      expect(
        container.read(aiPluginProvider).activePluginPerTask[AiTask.skySegmentation],
        installed.id,
      );
      expect(mockApi.syncCalls.any((c) => c.$1 == 'sky' && c.$2.isNotEmpty), isTrue);
    });
  });
}
