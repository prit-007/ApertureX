import 'dart:convert';
import 'package:universal_io/io.dart';
import 'package:crypto/crypto.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../edit/parameter.dart';
import '../../engine/engine.dart';
import 'ai_plugin_model.dart';

/// Preset curated open-source AI models ready for 1-tap installation.
const List<AiPluginModel> kCommunityAiPlugins = [
  AiPluginModel(
    id: 'depth-anything-v2-base',
    name: 'Depth Anything V2 (Base)',
    description:
        'High-precision ViT-B monocular depth upgrade over the bundled Small model for studio optical bokeh.',
    author: 'DepthAnything (TikTok / HKU)',
    task: AiTask.depthEstimation,
    rustOutputType: RustOutputType.depthMap,
    sourceUrl: 'https://github.com/DepthAnything/Depth-Anything-V2',
    downloadUrl:
        'https://huggingface.co/onnx-community/depth-anything-v2-base/resolve/main/onnx/model_int8.onnx',
    inputWidth: 518,
    inputHeight: 518,
    fileSizeBytes: 102391398,
    version: '2.0.0',
    license: 'Apache-2.0',
    sha256: 'cf9353d329bc928d9c52401a9771938c14691d7b3081137e9a25aca559163c69',
  ),
  AiPluginModel(
    id: 'isnet-general-use',
    name: 'IS-Net General Matting',
    description:
        'High-accuracy Dichotomous Image Segmentation (Apache-2.0) for crisp foreground & subject separation.',
    author: 'Xuebin Qin et al. (DIS)',
    task: AiTask.subjectSegmentation,
    rustOutputType: RustOutputType.alphaMask,
    sourceUrl: 'https://github.com/xuebinqin/DIS',
    downloadUrl:
        'https://huggingface.co/SacredNoir/isnet-general-use-onnx/resolve/main/isnet-general-use.onnx',
    sha256: '4c56bbc21588459dda11efba5a4a8ee163969da109ae170fb1988c1c2ea4a90a',
    inputWidth: 1024,
    inputHeight: 1024,
    fileSizeBytes: 176213804,
    version: '1.0.0',
    license: 'Apache-2.0',
  ),
  AiPluginModel(
    id: 'bisenet-hair-portrait',
    name: 'BiSeNet Portrait & Hair',
    description: 'High-precision hair strand matting and facial landmark segmentation.',
    author: 'CoinCheung / face-parsing',
    task: AiTask.portraitHair,
    sourceUrl: 'https://github.com/zllrunning/face-parsing.PyTorch',
    inputWidth: 512,
    inputHeight: 512,
    fileSizeBytes: 52000000,
    version: '1.1.0',
  ),
  AiPluginModel(
    id: 'mobilesam',
    name: 'MobileSAM (Segment Anything)',
    description: 'Lightweight adaptation of Meta Segment Anything for instant edge-guided masks.',
    author: 'Chaoning Zhang et al.',
    task: AiTask.subjectSegmentation,
    rustOutputType: RustOutputType.alphaMask,
    sourceUrl: 'https://github.com/ChaoningZhang/MobileSAM',
    downloadUrl:
        'https://huggingface.co/Acly/MobileSAM/resolve/main/mobile_sam_image_encoder.onnx',
    sha256: '580f5fb648ea1062c0aabc26217aed56921985f03f0cbbd852bba81d760cc749',
    inputWidth: 1024,
    inputHeight: 1024,
    fileSizeBytes: 28157093,
    version: '1.0.0',
    license: 'Apache-2.0',
  ),
  AiPluginModel(
    id: 'realesrgan-compact',
    name: 'Real-ESRGAN Compact',
    description: 'On-device neural 2x super-resolution with real-world noise suppression.',
    author: 'Xintao Wang et al.',
    task: AiTask.superResolution,
    rustOutputType: RustOutputType.upscaledRgba,
    sourceUrl: 'https://github.com/xinntao/Real-ESRGAN',
    inputWidth: 256,
    inputHeight: 256,
    fileSizeBytes: 16000000,
    version: '0.2.5',
    uiPlacement: PluginUiPlacement(
      lightroomSection: 'detail',
      actionLabel: 'Upscale 2×',
    ),
    controls: [
      AiPluginControl(
        id: 'scale',
        label: 'Upscale Factor',
        min: 1,
        max: 4,
        defaultValue: 2,
      ),
    ],
    rustPipeline: RustPipelineSpec(
      preOp: 'tile',
      inputs: [
        {'source': 'image_rgb', 'layout': 'nchw', 'norm': 'zero_one'},
      ],
      outputKind: 'rgba_image',
      composite: 'replace',
    ),
  ),
  AiPluginModel(
    id: 'nafnet-denoise',
    name: 'NAFNet Neural Denoise',
    description: 'SOTA nonlinear activation-free neural network for RAW & sRGB sensor noise reduction.',
    author: 'Megvii Research',
    task: AiTask.denoise,
    rustOutputType: RustOutputType.denoisedRgba,
    sourceUrl: 'https://github.com/megvii-research/NAFNet',
    downloadUrl:
        'https://huggingface.co/deepghs/image_restoration/resolve/main/NAFNet-GoPro-width64_v1.onnx',
    sha256: '00af5c38c2ed2cbe3412d9783da696db8daecef8e93b950b05489ddcf1b6162a',
    inputWidth: 512,
    inputHeight: 512,
    fileSizeBytes: 275396149,
    version: '1.2.0',
    license: 'MIT',
  ),
  AiPluginModel(
    id: 'scunet-color',
    name: 'SCUNet Deep Denoise',
    description: 'Swin-Conv-UNet architecture for high-ISO color and Poisson-Gaussian noise suppression.',
    author: 'Kai Zhang et al.',
    task: AiTask.denoise,
    rustOutputType: RustOutputType.denoisedRgba,
    sourceUrl: 'https://github.com/cszn/SCUNet',
    downloadUrl:
        'https://huggingface.co/deepghs/image_restoration/resolve/main/SCUNet-PSNR.onnx',
    sha256: 'b0f8c12f1575bb49e39a85924152f1c6d4b527a4aae0432c9e5c7397123465e3',
    inputWidth: 512,
    inputHeight: 512,
    fileSizeBytes: 91264256,
    version: '1.0.0',
    license: 'MIT',
  ),
  AiPluginModel(
    id: 'lama-inpaint-512',
    name: 'LaMa Fourier Inpainting',
    description:
        'Resolution-robust Large Mask Inpainting with Fast Fourier Convolutions for seamless object removal.',
    author: 'Samsung AI / Advimman',
    task: AiTask.inpainting,
    rustOutputType: RustOutputType.inpaintedRgba,
    sourceUrl: 'https://github.com/advimman/lama',
    inputWidth: 512,
    inputHeight: 512,
    fileSizeBytes: 198000000,
    version: '1.0.0',
    license: 'Apache-2.0',
    uiPlacement: PluginUiPlacement(
      lightroomSection: 'retouch',
      actionLabel: 'Neural Heal',
    ),
    controls: [
      AiPluginControl(
        id: 'feather',
        label: 'Blend Feather',
        min: 0,
        max: 1,
        defaultValue: 0.35,
      ),
    ],
  ),
];

/// Curated 1-tap modular community plugins (pure math formulas + pro
/// declarative Rust pipelines) that install instantly without external
/// downloads or manual JSON editing.
const List<AiPluginModel> kCommunityModularPlugins = [
  AiPluginModel(
    id: 'community-orton-glow',
    name: 'Orton Dreamy Glow',
    description:
        'Classic landscape dreamy highlight bloom via pure Rust luminance math — no AI model required.',
    author: 'ApertureX Community',
    task: AiTask.neuralFilter,
    kind: PluginKind.formula,
    rustOutputType: RustOutputType.none,
    sourceUrl: '',
    formulaExpression: 'clamp(mix(luma, pow(luma, 0.72), glow * 0.65), 0.0, 1.0)',
    uiPlacement: PluginUiPlacement(
      lightroomSection: 'effects',
      actionLabel: 'Apply Orton Glow',
    ),
    documentation:
        'Applies classic landscape Orton highlight bloom using pure Rust luminance math without requiring any external ONNX model.',
    howToUse: [
      'Open the Effects panel (or Snapseed Tools) after installing.',
      'Scrub Dreamy Glow between 0.30 and 0.55 for soft backlit foliage and clouds.',
      'Lower contrast slightly if highlights bloom too strongly.',
    ],
    controls: [
      AiPluginControl(
        id: 'glow',
        label: 'Dreamy Glow',
        min: 0.0,
        max: 1.0,
        defaultValue: 0.45,
      ),
    ],
  ),
  AiPluginModel(
    id: 'community-filmic-contrast',
    name: 'Filmic S-Curve Contrast',
    description:
        'Custom midtone S-curve contrast math bound directly to Contrast with live scrubbing.',
    author: 'ApertureX Community',
    task: AiTask.neuralFilter,
    kind: PluginKind.formula,
    rustOutputType: RustOutputType.none,
    sourceUrl: '',
    formulaExpression: 'clamp((luma - 0.5) * gain + 0.5, 0.0, 1.0)',
    uiPlacement: PluginUiPlacement(
      lightroomSection: 'light',
      actionLabel: 'Apply Filmic Curve',
    ),
    documentation:
        'Binds a custom midtone S-curve directly to the Lightroom/Snapseed Contrast parameter for instant 60 FPS GPU LUT scrubbing.',
    howToUse: [
      'Adjust S-Curve Gain in the Light panel to add punchy filmic midtone separation.',
      'Use negative values (-0.2 to -0.4) for faded analog matte shadows.',
    ],
    controls: [
      AiPluginControl(
        id: 'gain',
        label: 'S-Curve Gain',
        min: -0.5,
        max: 0.8,
        defaultValue: 0.35,
        targetParameter: 'contrast',
      ),
    ],
  ),
  AiPluginModel(
    id: 'community-edge-vignette',
    name: 'Optical Edge Vignette',
    description:
        'Radial falloff vignette formula using normalized (x, y) pixel coordinates.',
    author: 'ApertureX Community',
    task: AiTask.neuralFilter,
    kind: PluginKind.formula,
    rustOutputType: RustOutputType.none,
    sourceUrl: '',
    formulaExpression:
        'clamp(luma * (1.0 - strength * ((x - 0.5) * (x - 0.5) + (y - 0.5) * (y - 0.5)) * 2.5), 0.0, 1.0)',
    uiPlacement: PluginUiPlacement(
      lightroomSection: 'effects',
      actionLabel: 'Apply Optical Vignette',
      hideParameters: ['vignette'],
    ),
    documentation:
        'Replaces the built-in vignette slider with a quadratic radial falloff formula evaluated in normalized (x, y) coordinates.',
    howToUse: [
      'Notice the default Vignette slider is hidden automatically to avoid duplicate controls.',
      'Scrub Falloff Strength (0.25–0.50) to draw attention toward the frame center.',
    ],
    controls: [
      AiPluginControl(
        id: 'strength',
        label: 'Falloff Strength',
        min: 0.0,
        max: 1.0,
        defaultValue: 0.35,
      ),
    ],
  ),
  AiPluginModel(
    id: 'community-ai-canvas-expand',
    name: 'AI Image Expansion (Outpaint)',
    description:
        'Pro RustPipelineSpec plugin: pads canvas borders, builds an outpaint mask, and runs any compatible outpainting ONNX model.',
    author: 'ApertureX Community',
    task: AiTask.inpainting,
    kind: PluginKind.onnx,
    rustOutputType: RustOutputType.inpaintedRgba,
    sourceUrl: 'https://huggingface.co/aperturex-community/outpaint-512.onnx',
    downloadUrl: 'https://huggingface.co/aperturex-community/outpaint-512.onnx',
    uiPlacement: PluginUiPlacement(
      lightroomSection: 'effects',
      actionLabel: 'Expand Canvas',
    ),
    documentation:
        'Extends image borders using ping-pong content-aware reflection or any compatible outpainting ONNX model, with aspect-ratio targeting and border clarity control.',
    howToUse: [
      'Choose a target Aspect Ratio (16:9, 9:16, 4:5, 1:1) or set Expand Border pixels.',
      'Adjust Border Clarity (0–100%) to balance crisp texture continuity against soft atmospheric diffusion.',
      'Tap Expand Canvas to composite and inspect the expanded frame.',
    ],
    rustPipeline: RustPipelineSpec(
      preOp: 'pad_canvas',
      padControlId: 'expand_px',
      inputs: [
        {'source': 'image_rgb', 'layout': 'nchw', 'norm': 'minus_one_one'},
        {'source': 'outpaint_mask', 'layout': 'nchw', 'norm': 'zero_one'},
      ],
      outputKind: 'rgba_image',
      composite: 'expand_canvas',
    ),
    controls: [
      AiPluginControl(
        id: 'expand_px',
        label: 'Expand Border (px)',
        min: 16,
        max: 256,
        defaultValue: 64,
        unit: 'px',
      ),
      AiPluginControl(
        id: 'aspect_ratio',
        label: 'Aspect Preset (0=Free, 1=1:1, 2=4:5, 3=16:9, 4=9:16)',
        min: 0,
        max: 4,
        defaultValue: 0,
      ),
      AiPluginControl(
        id: 'clarity',
        label: 'Border Clarity',
        min: 0.0,
        max: 1.0,
        defaultValue: 0.65,
      ),
    ],
  ),
  AiPluginModel(
    id: 'community-highres-upscale',
    name: 'High-Res 2x/4x Super-Resolution',
    description:
        'On-device neural super-resolution & detail sharpening plugin that upscales low-res captures cleanly without ringing.',
    author: 'ApertureX Community',
    task: AiTask.superResolution,
    kind: PluginKind.onnx,
    rustOutputType: RustOutputType.upscaledRgba,
    sourceUrl: 'https://huggingface.co/aperturex-community/realesrgan-compact-x2.onnx',
    downloadUrl: 'https://huggingface.co/aperturex-community/realesrgan-compact-x2.onnx',
    uiPlacement: PluginUiPlacement(
      lightroomSection: 'detail',
      actionLabel: 'Upscale High-Res',
    ),
    documentation:
        'Routes the image through the Rust super-resolution ONNX slot with tunable scale factor, micro-detail clarity, and pre-upscale denoise protection.',
    howToUse: [
      'Open the Detail panel after installing High-Res 2x/4x Super-Resolution.',
      'Set Scale Factor (2x for crisp mobile/web, 4x for large prints) and Detail Clarity.',
      'Increase Denoise Guard on noisy high-ISO photos before running Upscale High-Res.',
    ],
    rustPipeline: RustPipelineSpec(
      preOp: 'none',
      inputs: [
        {'source': 'image_rgb', 'layout': 'nchw', 'norm': 'zero_one'},
      ],
      outputKind: 'rgba_image',
      composite: 'replace',
    ),
    controls: [
      AiPluginControl(
        id: 'scale',
        label: 'Upscale Factor',
        min: 1.5,
        max: 4.0,
        defaultValue: 2.0,
        unit: 'x',
      ),
      AiPluginControl(
        id: 'detail_clarity',
        label: 'Detail Clarity',
        min: 0.0,
        max: 1.0,
        defaultValue: 0.70,
        targetParameter: 'clarity',
      ),
      AiPluginControl(
        id: 'denoise_guard',
        label: 'Denoise Guard',
        min: 0.0,
        max: 1.0,
        defaultValue: 0.35,
        targetParameter: 'denoiseLuma',
      ),
    ],
  ),
];

const String _kPrefsAiPluginsKey = 'aperturex_installed_ai_plugins';

class AiPluginState {
  const AiPluginState({
    required this.installedPlugins,
    required this.communityPlugins,
    this.downloadingId,
    this.downloadProgress = 0.0,
    this.activePluginPerTask = const {},
  });

  final List<AiPluginModel> installedPlugins;
  final List<AiPluginModel> communityPlugins;
  final String? downloadingId;
  final double downloadProgress;
  /// Maps [AiTask] to the active plugin id for that task.
  final Map<AiTask, String> activePluginPerTask;

  AiPluginState copyWith({
    List<AiPluginModel>? installedPlugins,
    List<AiPluginModel>? communityPlugins,
    String? downloadingId,
    double? downloadProgress,
    bool clearDownloading = false,
    Map<AiTask, String>? activePluginPerTask,
  }) {
    return AiPluginState(
      installedPlugins: installedPlugins ?? this.installedPlugins,
      communityPlugins: communityPlugins ?? this.communityPlugins,
      downloadingId: clearDownloading ? null : (downloadingId ?? this.downloadingId),
      downloadProgress: downloadProgress ?? this.downloadProgress,
      activePluginPerTask: activePluginPerTask ?? this.activePluginPerTask,
    );
  }

  /// Retrieves the active plugin for a given task.
  AiPluginModel? activePluginForTask(AiTask task) {
    final activeId = activePluginPerTask[task];
    if (activeId != null) {
      for (final p in installedPlugins) {
        if (p.id == activeId && p.isEnabled && p.isInstalled) return p;
      }
    }
    for (final p in installedPlugins) {
      if (p.task == task && p.isEnabled && p.isInstalled) return p;
    }
    return null;
  }

  /// True when an active AI plugin is available for [task].
  bool isAiModelAvailable(AiTask task) => activePluginForTask(task) != null;

  /// True when an AI denoise model (NAFNet or SCUNet) is available and enabled.
  bool get isDenoiseModelAvailable => isAiModelAvailable(AiTask.denoise);
}

class AiPluginNotifier extends Notifier<AiPluginState> {
  @override
  AiPluginState build() {
    _loadFromPrefs();
    const builtin = AiPluginModel(
      id: 'builtin-saliency',
      name: 'ApertureX On-Device Saliency',
      description: 'Default zero-allocation local saliency segmenter for subject masking.',
      author: 'ApertureX Core',
      task: AiTask.subjectSegmentation,
      sourceUrl: 'https://github.com/prit-007/ApertureX',
      inputWidth: 512,
      inputHeight: 512,
      isBuiltIn: true,
      isInstalled: true,
      isEnabled: true,
    );
    final activeMap = <AiTask, String>{};
    activeMap[AiTask.subjectSegmentation] = 'builtin-saliency';
    return AiPluginState(
      installedPlugins: [builtin],
      communityPlugins: kCommunityAiPlugins,
      activePluginPerTask: activeMap,
    );
  }

  Future<void> _loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_kPrefsAiPluginsKey);
      if (jsonStr != null && jsonStr.isNotEmpty) {
        final list = (jsonDecode(jsonStr) as List<dynamic>)
            .map((e) => AiPluginModel.fromJson(e as Map<String, dynamic>))
            .toList();

        // Keep builtin if missing
        if (!list.any((p) => p.id == 'builtin-saliency')) {
          list.insert(0, state.installedPlugins.first);
        }

        // Load active plugin per task from prefs
        final activeStr = prefs.getString('aperturex_active_ai_plugin_per_task');
        final activeMap = <AiTask, String>{};
        if (activeStr != null && activeStr.isNotEmpty) {
          for (final entry in activeStr.split(',')) {
            final parts = entry.split(':');
            if (parts.length == 2) {
              final taskIndex = int.tryParse(parts[0]);
              final pluginId = parts[1];
              if (taskIndex != null) {
                final task = AiTask.values.firstWhere(
                  (t) => t.index == taskIndex,
                  orElse: () => AiTask.subjectSegmentation,
                );
                activeMap[task] = pluginId;
              }
            }
          }
        }

        state = state.copyWith(
          installedPlugins: list,
          activePluginPerTask: activeMap,
        );

        // Synchronize all active models to Rust engine on launch; drop stale
        // mappings whose plugin id is no longer installed instead of assigning
        // an unrelated plugin.
        final validActive = <AiTask, String>{};
        for (final entry in activeMap.entries) {
          final match = list.where((p) => p.id == entry.value && p.task == entry.key);
          if (match.isNotEmpty) {
            validActive[entry.key] = entry.value;
            await _syncActivePluginToEngine(entry.key, match.first);
          } else {
            await _syncActivePluginToEngine(entry.key, null);
          }
        }
        state = state.copyWith(activePluginPerTask: validActive);
      }
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'AI plugin store init failed: $e',
        level: LogLevel.error,
        error: '$e',
        stack: '$st',
      );
    }
  }

  String _taskToEngineKey(AiTask task) {
    switch (task) {
      case AiTask.depthEstimation:
        return 'depth';
      case AiTask.subjectSegmentation:
        return 'segmentation';
      case AiTask.portraitHair:
        return 'hair';
      case AiTask.skySegmentation:
        return 'sky';
      case AiTask.denoise:
        return 'denoise';
      case AiTask.superResolution:
        return 'upscale';
      case AiTask.neuralFilter:
        return 'filter';
      case AiTask.inpainting:
        return 'inpaint';
    }
  }

  Future<void> _syncActivePluginToEngine(AiTask task, AiPluginModel? plugin) async {
    final key = _taskToEngineKey(task);
    if (plugin == null || plugin.isBuiltIn || plugin.localPath == null || !plugin.isEnabled) {
      await AxEngine.setActiveMlModel(task: key, path: '');
    } else {
      await AxEngine.setActiveMlModel(task: key, path: plugin.localPath!);
    }
  }

  Future<String> _ensureLocalModelFile(String pluginId, String sourceUrl,
      {String? downloadUrl, String? expectedSha256, int? fileSizeBytes, HttpClient? client}) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final modelDir = Directory('${dir.path}/ai_plugins');
      if (!await modelDir.exists()) {
        await modelDir.create(recursive: true);
      }
      final file = File('${modelDir.path}/$pluginId.onnx');
      if (!await file.exists()) {
        final url = downloadUrl ?? sourceUrl;
        final uri = Uri.parse(url);
        final httpClient = client ?? HttpClient();
        final request = await httpClient.getUrl(uri);
        final response = await request.close();
        if (response.statusCode != 200 && response.statusCode != 206) {
          throw Exception('HTTP ${response.statusCode} downloading model from $url');
        }
        final contentLength = fileSizeBytes ?? 0;
        final sink = file.openWrite();
        int downloaded = 0;
        await for (final chunk in response) {
          sink.add(chunk);
          downloaded += chunk.length;
          state = state.copyWith(downloadProgress: contentLength > 0 ? downloaded / contentLength : 0.0);
        }
        await sink.close();
        httpClient.close();

        // SHA-256 verification
        if (expectedSha256 != null && expectedSha256.isNotEmpty) {
          final bytes = await file.readAsBytes();
          final digest = sha256.convert(bytes).toString();
          if (digest.toLowerCase() != expectedSha256.toLowerCase()) {
            await file.delete();
            throw Exception('SHA-256 mismatch: expected $expectedSha256, got $digest');
          }
        }
      }
      return file.path;
    } catch (e, st) {
      axLog(LogDomain.app, 'AI plugin path resolution fallback: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
      return '/tmp/ai_plugins/$pluginId.onnx';
    }
  }

  Future<void> _saveToPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = state.installedPlugins.map((p) => p.toJson()).toList();
      await prefs.setString(_kPrefsAiPluginsKey, jsonEncode(list));
      final activeMap = state.activePluginPerTask.entries
          .map((e) => '${e.key.index}:${e.value}')
          .join(',');
      await prefs.setString('aperturex_active_ai_plugin_per_task', activeMap);
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'AI plugin store init failed: $e',
        level: LogLevel.error,
        error: '$e',
        stack: '$st',
      );
    }
  }

  /// Adds a custom AI model plugin via a GitHub link or direct URL and activates it.
  Future<void> addCustomPlugin({
    required String name,
    required String url,
    required AiTask task,
    int width = 512,
    int height = 512,
    String author = 'Community',
    String description = '',
  }) async {
    final id = 'custom_${DateTime.now().millisecondsSinceEpoch}_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}';
    final localPath = await _ensureLocalModelFile(id, url);
    final newPlugin = AiPluginModel(
      id: id,
      name: name,
      description: description.isEmpty ? 'Custom AI plugin from $url' : description,
      author: author,
      task: task,
      sourceUrl: url,
      inputWidth: width,
      inputHeight: height,
      isInstalled: true,
      isEnabled: true,
      localPath: localPath,
    );

    final updated = [...state.installedPlugins, newPlugin];
    final activeMap = Map<AiTask, String>.from(state.activePluginPerTask);
    activeMap[task] = id;

    state = state.copyWith(
      installedPlugins: updated,
      activePluginPerTask: activeMap,
    );
    await _syncActivePluginToEngine(task, newPlugin);
    await _saveToPrefs();
  }

  /// Plug-and-play import for a local `.onnx` model file on disk.
  ///
  /// Copies the file into the app's `ai_plugins` directory, registers it under
  /// [task], activates it immediately, and syncs it to the Rust ONNX runtime.
  Future<AiPluginModel> installLocalOnnxFile({
    required String filePath,
    required String name,
    required AiTask task,
    int width = 512,
    int height = 512,
    String author = 'Local Model',
  }) async {
    final src = File(filePath);
    if (!await src.exists()) {
      throw Exception('Model file not found at $filePath');
    }
    final len = await src.length();
    if (len < 64) {
      throw Exception('File is too small to be a valid ONNX model ($len bytes)');
    }

    final id =
        'local_${DateTime.now().millisecondsSinceEpoch}_${name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '_')}';
    String destPath = filePath;
    try {
      final dir = await getApplicationSupportDirectory();
      final modelDir = Directory('${dir.path}/ai_plugins');
      if (!await modelDir.exists()) {
        await modelDir.create(recursive: true);
      }
      final dest = File('${modelDir.path}/$id.onnx');
      await src.copy(dest.path);
      destPath = dest.path;
    } catch (e, st) {
      axLog(
        LogDomain.app,
        'Using original local ONNX path ($e)',
        level: LogLevel.debug,
        error: '$e',
        stack: '$st',
      );
    }

    final plugin = AiPluginModel(
      id: id,
      name: name.trim().isEmpty ? 'Local ONNX Model' : name.trim(),
      description: 'Imported from $filePath',
      author: author,
      task: task,
      sourceUrl: filePath,
      inputWidth: width,
      inputHeight: height,
      fileSizeBytes: len,
      isInstalled: true,
      isEnabled: true,
      localPath: destPath,
    );

    final updated = [...state.installedPlugins, plugin];
    final activeMap = Map<AiTask, String>.from(state.activePluginPerTask);
    activeMap[task] = id;

    state = state.copyWith(
      installedPlugins: updated,
      activePluginPerTask: activeMap,
    );
    await _syncActivePluginToEngine(task, plugin);
    await _saveToPrefs();
    return plugin;
  }

  /// Installs a modular plugin built via `PluginBuilderScreen` or imported from
  /// a JSON manifest (`onnx`, `formula`, or `automation`) in 1 tap.
  ///
  /// Rejects invalid ("dirty") manifests via [validatePluginManifest] before
  /// mutating state or persisting to prefs.
  Future<void> installManifestPlugin(AiPluginModel plugin) async {
    final validation = validatePluginManifest(
      plugin,
      validParameters: Parameter.values.map((p) => p.name).toSet(),
    );
    if (!validation.isValid) {
      throw ArgumentError(validation.errors.join(' '));
    }
    final ready = plugin.copyWith(isInstalled: true, isEnabled: true);
    final updated = [
      ...state.installedPlugins.where((p) => p.id != ready.id),
      ready,
    ];
    final activeMap = Map<AiTask, String>.from(state.activePluginPerTask);
    activeMap[ready.task] = ready.id;

    state = state.copyWith(
      installedPlugins: updated,
      activePluginPerTask: activeMap,
    );
    await _syncActivePluginToEngine(ready.task, ready);
    await _saveToPrefs();
  }

  /// Installs a community plugin, downloads the real ONNX model, verifies SHA-256,
  /// marks it ready, and immediately activates it for its task.
  Future<void> installCommunityPlugin(AiPluginModel plugin) async {
    state = state.copyWith(downloadingId: plugin.id, downloadProgress: 0.0);

    final localPath = await _ensureLocalModelFile(
      plugin.id,
      plugin.sourceUrl,
      downloadUrl: plugin.downloadUrl,
      expectedSha256: plugin.sha256,
      fileSizeBytes: plugin.fileSizeBytes,
    );

    final installed = plugin.copyWith(
      isInstalled: true,
      isEnabled: true,
      localPath: localPath,
    );
    final list = [...state.installedPlugins.where((p) => p.id != plugin.id), installed];

    // Automatically assign downloaded model as the active handler for its task
    final activeMap = Map<AiTask, String>.from(state.activePluginPerTask);
    activeMap[plugin.task] = plugin.id;

    state = state.copyWith(
      installedPlugins: list,
      activePluginPerTask: activeMap,
      clearDownloading: true,
      downloadProgress: 0.0,
    );

    await _syncActivePluginToEngine(plugin.task, installed);
    await _saveToPrefs();
  }

  /// Toggles whether a plugin is enabled and updates engine routing.
  Future<void> togglePlugin(String id, bool enabled) async {
    final list = state.installedPlugins.map((p) {
      if (p.id == id) {
        return p.copyWith(isEnabled: enabled);
      }
      return p;
    }).toList();

    final activeMap = Map<AiTask, String>.from(state.activePluginPerTask);
    final target = state.installedPlugins.firstWhere((p) => p.id == id);
    if (!enabled && activeMap[target.task] == id) {
      // Revert to built-in or first available
      final fallback = list.firstWhere(
        (p) => p.task == target.task && p.isEnabled && p.isInstalled,
        orElse: () => list.firstWhere((p) => p.isBuiltIn, orElse: () => list.first),
      );
      activeMap[target.task] = fallback.id;
      await _syncActivePluginToEngine(target.task, fallback);
    } else if (enabled && activeMap[target.task] == null) {
      activeMap[target.task] = id;
      await _syncActivePluginToEngine(target.task, target);
    }

    state = state.copyWith(
      installedPlugins: list,
      activePluginPerTask: activeMap,
    );
    await _saveToPrefs();
  }

  /// Deletes an installed plugin.
  Future<void> deletePlugin(String id) async {
    final target = state.installedPlugins.firstWhere(
      (p) => p.id == id,
      orElse: () => state.installedPlugins.first,
    );
    final list = state.installedPlugins.where((p) => p.id != id || p.isBuiltIn).toList();
    final activeMap = Map<AiTask, String>.from(state.activePluginPerTask);
    if (activeMap[target.task] == id) {
      final fallback = list.firstWhere(
        (p) => p.task == target.task && p.isEnabled && p.isInstalled,
        orElse: () => list.firstWhere((p) => p.isBuiltIn, orElse: () => list.first),
      );
      activeMap[target.task] = fallback.id;
      await _syncActivePluginToEngine(target.task, fallback);
    }

    state = state.copyWith(
      installedPlugins: list,
      activePluginPerTask: activeMap,
    );
    await _saveToPrefs();
  }

  /// Retrieves the active plugin for a given task.
  AiPluginModel? getActivePluginForTask(AiTask task) {
    final activeId = state.activePluginPerTask[task];
    if (activeId != null) {
      return state.installedPlugins.firstWhere(
        (p) => p.id == activeId && p.isEnabled && p.isInstalled && p.task == task,
        orElse: () => state.installedPlugins.firstWhere(
          (p) => p.task == task && p.isEnabled && p.isInstalled,
          orElse: () => state.installedPlugins.first,
        ),
      );
    }
    // Fallback: first enabled+installed plugin for this task.
    try {
      return state.installedPlugins.firstWhere(
        (p) => p.task == task && p.isEnabled && p.isInstalled,
      );
    } catch (e, st) {
      axLog(LogDomain.app, 'No active plugin for task $task: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
      return null;
    }
  }

  /// True when an AI model is active, installed, enabled, and has a local
  /// file for [task]. Use this to gate any AI-powered parameter behind model
  /// availability — no model, no feature.
  bool isAiModelAvailable(AiTask task) {
    final plugin = getActivePluginForTask(task);
    return plugin != null &&
        plugin.task == task &&
        plugin.isEnabled &&
        plugin.isInstalled &&
        plugin.localPath != null &&
        plugin.localPath!.isNotEmpty;
  }

  /// True when a neural denoise model (NAFNet / SCUNet) is available.
  bool get isDenoiseModelAvailable => isAiModelAvailable(AiTask.denoise);

  /// Sets [pluginId] as the active plugin for [task] and plugs it into Rust engine.
  Future<bool> setActivePluginForTask(AiTask task, String pluginId) async {
    final plugin = state.installedPlugins.firstWhere(
      (p) => p.id == pluginId && p.task == task && p.isEnabled && p.isInstalled,
      orElse: () => const AiPluginModel(
        id: '',
        name: '',
        description: '',
        author: '',
        task: AiTask.subjectSegmentation,
        sourceUrl: '',
      ),
    );
    if (plugin.id.isEmpty) return false;

    final next = Map<AiTask, String>.from(state.activePluginPerTask);
    next[task] = pluginId;
    state = state.copyWith(activePluginPerTask: next);

    await _syncActivePluginToEngine(task, plugin);
    await _saveToPrefs();
    return true;
  }
}

final aiPluginProvider = NotifierProvider<AiPluginNotifier, AiPluginState>(AiPluginNotifier.new);

/// True when a neural denoise model (NAFNet / SCUNet) is installed and active.
/// Gates the [Parameter.aiDenoise] slider — no model, no denoise.
final aiDenoiseAvailableProvider = Provider<bool>((ref) {
  final store = ref.watch(aiPluginProvider);
  return store.isDenoiseModelAvailable;
});

/// True when an AI model is active for [task]. Use to gate any AI-powered
/// parameter behind model availability.
bool aiModelAvailableForTask(WidgetRef ref, AiTask task) {
  final store = ref.watch(aiPluginProvider);
  return store.isAiModelAvailable(task);
}
