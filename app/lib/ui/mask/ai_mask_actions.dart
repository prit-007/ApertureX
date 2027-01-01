import 'dart:convert' show jsonEncode;
import 'dart:typed_data';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../edit/active_image.dart';
import '../../edit/adjustment_layer.dart';
import '../../edit/brush_mask_params.dart';
import '../../edit/node_editor.dart';
import '../../edit/recipe_controller.dart';
import '../../engine/engine.dart';
import '../../features/ai_plugins/ai_plugin_model.dart';
import '../../features/ai_plugins/ai_plugin_store.dart';
import '../../features/people/people_sheet.dart';
import '../../gallery/gallery_controller.dart' show gallerySourceProvider;
import '../../l10n/app_strings.dart';
import '../../settings/ai_consent.dart';
import '../../viewport/canvas_transform.dart';
import '../common/app_sheet.dart';
import '../common/mask_controls.dart';

Future<void> addAiSubjectMask(
  BuildContext context,
  WidgetRef ref, {
  bool inverted = false,
}) async {
  final bytes = ref.read(activeImageBytesProvider);
  if (bytes == null) {
    addMask(
      context,
      ref,
      MaskKind.subject,
      inverted: inverted,
      exposure: inverted ? -0.4 : 0.5,
    );
    return;
  }

  // 1. Consent check
  final consent =
      await ref.read(aiConsentProvider.notifier).requestConsentDialog(context);
  if (!consent) {
    if (context.mounted) {
      addMask(
        context,
        ref,
        MaskKind.subject,
        inverted: inverted,
        exposure: inverted ? -0.4 : 0.5,
      );
    }
    return;
  }

  // 2. Segmenter with progress & cancellation handling
  ref.read(aiMaskInferringProvider.notifier).setInferring(true);
  final activeSeg =
      ref.read(aiPluginProvider.notifier).getActivePluginForTask(AiTask.subjectSegmentation);
  final segSuffix = (activeSeg != null && !activeSeg.isBuiltIn) ? ' via ${activeSeg.name}' : '';
  ref.read(aiMaskStatusMessageProvider.notifier).setMessage(inverted
      ? 'Segmenting background on-device$segSuffix… Please wait a moment'
      : 'Finding subject on-device$segSuffix… Please wait a moment');
  try {
    final segmenter = ref.read(subjectSegmenterProvider);
    final alphas =
        await segmenter(bytes, targetWidth: 256, targetHeight: 256);
    if (alphas != null && alphas.isNotEmpty) {
      final notifier = ref.read(recipeControllerProvider.notifier);
      final layers = ref.read(recipeControllerProvider).recipe.layers;
      final idx = layers.length;
      notifier.addLayer(
        AdjustmentLayer.bitmap(
          width: 256,
          height: 256,
          alphas: alphas,
          inverted: inverted,
          exposure: inverted ? -0.4 : 0.5,
          aiIntent: inverted ? 'background' : 'subject',
        ),
      );
      ref.read(nodeEditorProvider.notifier).enable();
      ref.read(nodeEditorProvider.notifier).select(idx);
      HapticFeedback.selectionClick();
      return;
    }
  } catch (e, st) {
    axLog(LogDomain.editor, 'AI segmentation failed: $e', level: LogLevel.warning, error: e.toString(), stack: st.toString());
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppStrings.of(context).maskAISegmentationFailed),
        ),
      );
    }
  } finally {
    ref.read(aiMaskInferringProvider.notifier).setInferring(false);
    ref.read(aiMaskStatusMessageProvider.notifier).setMessage(null);
  }

  // 3. Fallback path
  if (context.mounted) {
    addMask(
      context,
      ref,
      MaskKind.subject,
      inverted: inverted,
      exposure: inverted ? -0.4 : 0.5,
    );
  }
}

/// 1-Tap Subject / Background Lighting Split: runs subject segmentation once
/// and creates paired Subject (+0.30 EV, +0.15 Shadows) and Background (-0.35 EV,
/// -8 Temp) adjustment layers.
Future<void> addAiLightingSplit(
  BuildContext context,
  WidgetRef ref,
) async {
  void addFallbackPair() {
    final notifier = ref.read(recipeControllerProvider.notifier);
    final idx = ref.read(recipeControllerProvider).recipe.layers.length;
    notifier.addLayer(
      const AdjustmentLayer(
        maskKind: MaskKind.subject,
        maskParams: [0.5, 0.45, 0.28, 0.35, 0.2],
        exposure: 0.30,
        shadows: 0.15,
        aiIntent: 'subject',
      ),
    );
    notifier.addLayer(
      const AdjustmentLayer(
        maskKind: MaskKind.subject,
        maskParams: [0.5, 0.45, 0.28, 0.35, 0.2],
        inverted: true,
        exposure: -0.35,
        temperature: -8.0,
        aiIntent: 'background',
      ),
    );
    ref.read(nodeEditorProvider.notifier).enable();
    ref.read(nodeEditorProvider.notifier).select(idx);
    HapticFeedback.selectionClick();
  }

  final bytes = ref.read(activeImageBytesProvider);
  if (bytes == null) {
    addFallbackPair();
    return;
  }

  final consent =
      await ref.read(aiConsentProvider.notifier).requestConsentDialog(context);
  if (!consent) {
    if (context.mounted) addFallbackPair();
    return;
  }

  ref.read(aiMaskInferringProvider.notifier).setInferring(true);
  ref.read(aiMaskStatusMessageProvider.notifier).setMessage(
      'Splitting subject & background lighting on-device…');
  try {
    final segmenter = ref.read(subjectSegmenterProvider);
    final alphas = await segmenter(bytes, targetWidth: 256, targetHeight: 256);
    if (alphas != null && alphas.isNotEmpty) {
      final notifier = ref.read(recipeControllerProvider.notifier);
      final idx = ref.read(recipeControllerProvider).recipe.layers.length;
      notifier.addLayer(
        AdjustmentLayer.bitmap(
          width: 256,
          height: 256,
          alphas: alphas,
          inverted: false,
          exposure: 0.30,
          shadows: 0.15,
          aiIntent: 'subject',
        ),
      );
      notifier.addLayer(
        AdjustmentLayer.bitmap(
          width: 256,
          height: 256,
          alphas: alphas,
          inverted: true,
          exposure: -0.35,
          temperature: -8.0,
          aiIntent: 'background',
        ),
      );
      ref.read(nodeEditorProvider.notifier).enable();
      ref.read(nodeEditorProvider.notifier).select(idx);
      HapticFeedback.selectionClick();
      return;
    }
  } catch (e, st) {
    axLog(
      LogDomain.editor,
      'AI lighting split failed: $e',
      level: LogLevel.warning,
      error: e.toString(),
      stack: st.toString(),
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppStrings.of(context).maskAISegmentationFailed),
        ),
      );
    }
  } finally {
    ref.read(aiMaskInferringProvider.notifier).setInferring(false);
    ref.read(aiMaskStatusMessageProvider.notifier).setMessage(null);
  }

  if (context.mounted) addFallbackPair();
}

Future<void> addAiFaceMask(
  BuildContext context,
  WidgetRef ref,
) async {
  final bytes = ref.read(activeImageBytesProvider);
  if (bytes == null) {
    addMask(
      context,
      ref,
      MaskKind.radial,
      exposure: 0.35,
    );
    return;
  }

  // 1. Consent check
  final consent =
      await ref.read(aiConsentProvider.notifier).requestConsentDialog(context);
  if (!consent) {
    if (context.mounted) {
      addMask(
        context,
        ref,
        MaskKind.radial,
        exposure: 0.35,
      );
    }
    return;
  }

  // 2. Face detection with progress
  ref.read(aiMaskInferringProvider.notifier).setInferring(true);
  ref.read(aiMaskStatusMessageProvider.notifier).setMessage(
      'Detecting portrait face on-device… Please wait a moment');
  try {
    final detector = ref.read(faceDetectorProvider);
    final face = await detector(bytes);
    if (face != null) {
      final notifier = ref.read(recipeControllerProvider.notifier);
      final layers = ref.read(recipeControllerProvider).recipe.layers;
      final idx = layers.length;
      notifier.addLayer(
        AdjustmentLayer(
          maskKind: MaskKind.radial,
          maskParams: [
            face.cx.clamp(0.05, 0.95),
            face.cy.clamp(0.05, 0.95),
            (face.rx * 1.15).clamp(0.04, 0.45),
            (face.ry * 1.25).clamp(0.05, 0.50),
            0.35,
          ],
          exposure: 0.35,
          aiIntent: 'face',
        ),
      );
      ref.read(nodeEditorProvider.notifier).enable();
      ref.read(nodeEditorProvider.notifier).select(idx);
      HapticFeedback.selectionClick();
      return;
    }
  } catch (e, st) {
    axLog(LogDomain.editor, 'Face detection failed: $e', level: LogLevel.warning, error: e.toString(), stack: st.toString());
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppStrings.of(context).maskFaceDetectionFailed),
        ),
      );
    }
  } finally {
    ref.read(aiMaskInferringProvider.notifier).setInferring(false);
    ref.read(aiMaskStatusMessageProvider.notifier).setMessage(null);
  }

  // 3. Fallback path
  if (context.mounted) {
    addMask(
      context,
      ref,
      MaskKind.radial,
      exposure: 0.35,
    );
  }
}

Future<void> addAiSkinMask(
  BuildContext context,
  WidgetRef ref,
) async {
  final bytes = ref.read(activeImageBytesProvider);
  if (bytes == null) {
    addMask(context, ref, MaskKind.personSkin, exposure: 0.2);
    return;
  }

  final consent =
      await ref.read(aiConsentProvider.notifier).requestConsentDialog(context);
  if (!consent) {
    if (context.mounted) {
      addMask(context, ref, MaskKind.personSkin, exposure: 0.2);
    }
    return;
  }

  ref.read(aiMaskInferringProvider.notifier).setInferring(true);
  ref.read(aiMaskStatusMessageProvider.notifier).setMessage(
      'Detecting portrait skin on-device… Please wait a moment');
  try {
    final detector = ref.read(faceDetectorProvider);
    final face = await detector(bytes);
    final notifier = ref.read(recipeControllerProvider.notifier);
    final layers = ref.read(recipeControllerProvider).recipe.layers;
    final idx = layers.length;
    final cx = face?.cx.clamp(0.05, 0.95) ?? 0.5;
    final cy = face?.cy.clamp(0.05, 0.95) ?? 0.4;
    final rx = ((face?.rx ?? 0.15) * 1.15).clamp(0.04, 0.45);
    final ry = ((face?.ry ?? 0.2) * 1.25).clamp(0.05, 0.50);
    notifier.addLayer(
      AdjustmentLayer(
        maskKind: MaskKind.personSkin,
        maskParams: [cx, cy, rx, ry, 0.35],
        exposure: 0.2,
        aiIntent: 'skin',
      ),
    );
    ref.read(nodeEditorProvider.notifier).enable();
    ref.read(nodeEditorProvider.notifier).select(idx);
    HapticFeedback.selectionClick();
    return;
  } catch (e, st) {
    axLog(LogDomain.editor, 'Skin detection failed: $e', level: LogLevel.warning, error: e.toString(), stack: st.toString());
    if (context.mounted) {
      addMask(context, ref, MaskKind.personSkin, exposure: 0.2);
    }
  } finally {
    ref.read(aiMaskInferringProvider.notifier).setInferring(false);
    ref.read(aiMaskStatusMessageProvider.notifier).setMessage(null);
  }
}

Future<void> addAiHairMask(
  BuildContext context,
  WidgetRef ref,
) async {
  final bytes = ref.read(activeImageBytesProvider);
  if (bytes == null) {
    addMask(context, ref, MaskKind.personHair, exposure: -0.15);
    return;
  }

  final consent =
      await ref.read(aiConsentProvider.notifier).requestConsentDialog(context);
  if (!consent) {
    if (context.mounted) {
      addMask(context, ref, MaskKind.personHair, exposure: -0.15);
    }
    return;
  }

  ref.read(aiMaskInferringProvider.notifier).setInferring(true);
  ref.read(aiMaskStatusMessageProvider.notifier).setMessage(
      'Detecting portrait hair on-device… Please wait a moment');
  try {
    final detector = ref.read(faceDetectorProvider);
    final face = await detector(bytes);
    final notifier = ref.read(recipeControllerProvider.notifier);
    final layers = ref.read(recipeControllerProvider).recipe.layers;
    final idx = layers.length;
    final cx = face?.cx.clamp(0.05, 0.95) ?? 0.5;
    final cy = ((face?.cy ?? 0.4) - (face?.ry ?? 0.2) * 0.4).clamp(0.05, 0.95);
    final rx = ((face?.rx ?? 0.15) * 1.1).clamp(0.04, 0.45);
    final ry = ((face?.ry ?? 0.2) * 0.6).clamp(0.04, 0.45);
    notifier.addLayer(
      AdjustmentLayer(
        maskKind: MaskKind.personHair,
        maskParams: [cx, cy, rx, ry, 0.2],
        exposure: -0.15,
        aiIntent: 'hair',
      ),
    );
    ref.read(nodeEditorProvider.notifier).enable();
    ref.read(nodeEditorProvider.notifier).select(idx);
    HapticFeedback.selectionClick();
    return;
  } catch (e, st) {
    axLog(LogDomain.editor, 'Hair detection failed: $e', level: LogLevel.warning, error: e.toString(), stack: st.toString());
    if (context.mounted) {
      addMask(context, ref, MaskKind.personHair, exposure: -0.15);
    }
  } finally {
    ref.read(aiMaskInferringProvider.notifier).setInferring(false);
    ref.read(aiMaskStatusMessageProvider.notifier).setMessage(null);
  }
}

typedef ObjectSegmenterFn = Future<List<double>?> Function(
  Uint8List bytes, {
  double x,
  double y,
  String? text,
});

/// Provider seam for Phase 20 promptable object segmentation via Rust `segment_*`.
final objectSegmenterProvider = Provider<ObjectSegmenterFn>((ref) {
  return (bytes, {double x = 0.5, double y = 0.5, String? text}) async {
    if (!AxEngine.isNativeInitialized) return null;
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final w = decoded.width;
    final h = decoded.height;
    final rgba = decoded.getBytes(order: img.ChannelOrder.rgba);
    final handle = await AxEngine.segmentOpen(rgba: rgba, width: w, height: h);
    try {
      const outW = 64;
      const outH = 64;
      final promptJson = jsonEncode({
        if (text != null && text.isNotEmpty) 'text': text,
        'clicks': [
          {'x': x.clamp(0.0, 1.0), 'y': y.clamp(0.0, 1.0), 'label': 1},
        ],
      });
      final plane = await AxEngine.segmentPrompt(
        handle: handle,
        promptJson: promptJson,
        outW: outW,
        outH: outH,
      );
      var minX = outW;
      var minY = outH;
      var maxX = -1;
      var maxY = -1;
      for (var py = 0; py < outH; py++) {
        for (var px = 0; px < outW; px++) {
          if (plane[py * outW + px] >= 0.5) {
            if (px < minX) minX = px;
            if (px > maxX) maxX = px;
            if (py < minY) minY = py;
            if (py > maxY) maxY = py;
          }
        }
      }
      if (maxX < minX || maxY < minY) return null;
      return [
        (minX / outW).clamp(0.0, 1.0),
        (minY / outH).clamp(0.0, 1.0),
        ((maxX + 1) / outW).clamp(0.0, 1.0),
        ((maxY + 1) / outH).clamp(0.0, 1.0),
      ];
    } finally {
      await AxEngine.segmentReset(handle);
    }
  };
});

Future<void> addAiObjectMask(
  BuildContext context,
  WidgetRef ref, {
  double x = 0.5,
  double y = 0.5,
  String? text,
}) async {
  final notifier = ref.read(recipeControllerProvider.notifier);
  final layers = ref.read(recipeControllerProvider).recipe.layers;
  final idx = layers.length;
  var bounds = const [0.25, 0.25, 0.75, 0.75];

  final bytes = ref.read(activeImageBytesProvider);
  if (bytes != null) {
    final consent = await ref
        .read(aiConsentProvider.notifier)
        .requestConsentDialog(context);
    if (consent) {
      ref.read(aiMaskInferringProvider.notifier).setInferring(true);
      try {
        final detected = await ref.read(objectSegmenterProvider)(
          bytes,
          x: x,
          y: y,
          text: text,
        );
        if (detected != null && detected.length >= 4) {
          bounds = detected.sublist(0, 4);
        }
      } catch (e, st) {
        axLog(
          LogDomain.editor,
          'Object segmentation fallback: $e',
          level: LogLevel.debug,
          error: e.toString(),
          stack: st.toString(),
        );
      } finally {
        ref.read(aiMaskInferringProvider.notifier).setInferring(false);
      }
    }
  }

  notifier.addLayer(
    AdjustmentLayer(
      maskKind: MaskKind.object,
      maskParams: [bounds[0], bounds[1], bounds[2], bounds[3], 0.1],
      exposure: 0.3,
      aiIntent: 'object',
    ),
  );
  ref.read(nodeEditorProvider.notifier).enable();
  ref.read(nodeEditorProvider.notifier).select(idx);
  HapticFeedback.selectionClick();
}

/// Phase 21: opens [PeopleSheet] to pick a named person and applies a face mask.
Future<void> addPeopleMask(BuildContext context, WidgetRef ref) async {
  await showAppSheet(
    context,
    PeopleSheet(
      onSelectPerson: (person) {
        final notifier = ref.read(recipeControllerProvider.notifier);
        final idx = ref.read(recipeControllerProvider).recipe.layers.length;
        notifier.addLayer(
          AdjustmentLayer(
            maskKind: MaskKind.personFace,
            maskParams: const [0.5, 0.4, 0.15, 0.2, 0.2],
            exposure: 0.3,
            aiIntent: 'people:${person.name}',
          ),
        );
        ref.read(nodeEditorProvider.notifier).enable();
        ref.read(nodeEditorProvider.notifier).select(idx);
        HapticFeedback.selectionClick();
      },
    ),
  );
}

Future<void> addSkyMask(BuildContext context, WidgetRef ref) async {
  final notifier = ref.read(recipeControllerProvider.notifier);
  final layers = ref.read(recipeControllerProvider).recipe.layers;
  final idx = layers.length;
  var horizon = 0.5;
  var feather = 0.15;
  var blueWeight = 0.6;

  final bytes = ref.read(activeImageBytesProvider);
  if (bytes != null) {
    ref.read(aiMaskInferringProvider.notifier).setInferring(true);
    ref.read(aiMaskStatusMessageProvider.notifier).setMessage(
        'Detecting sky boundary… Please wait a moment');
    try {
      final detector = ref.read(skyDetectorProvider);
      final detected = await detector(bytes);
      if (detected != null) {
        horizon = detected.horizonY;
        feather = detected.feather;
        blueWeight = detected.blueWeight;
      }
    } catch (e, st) {
      axLog(LogDomain.editor, 'Sky detection fallback: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
    } finally {
      ref.read(aiMaskInferringProvider.notifier).setInferring(false);
      ref.read(aiMaskStatusMessageProvider.notifier).setMessage(null);
    }
  }

  notifier.addLayer(
    AdjustmentLayer(
      maskKind: MaskKind.sky,
      maskParams: [horizon, feather, blueWeight],
      highlights: -0.6,
      saturation: 0.2,
      aiIntent: 'sky',
    ),
  );
  ref.read(nodeEditorProvider.notifier).enable();
  ref.read(nodeEditorProvider.notifier).select(idx);
}

Future<void> addDepthMapMask(BuildContext context, WidgetRef ref) async {
  final notifier = ref.read(recipeControllerProvider.notifier);
  final layers = ref.read(recipeControllerProvider).recipe.layers;
  Uint8List? bytes = ref.read(activeImageBytesProvider);
  final asset = ref.read(currentEditingAssetProvider);
  if (asset != null) {
    try {
      final original =
          await ref.read(gallerySourceProvider).loadImage(asset.id);
      if (original.isNotEmpty) bytes = original;
    } catch (e, st) {
      axLog(LogDomain.editor, 'Gallery image load for depth fallback: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
    }
  }
  if (!context.mounted) return;
  if (bytes == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppStrings.of(context).maskNoPhotoDepth)),
    );
    return;
  }
  ref.read(aiMaskInferringProvider.notifier).setInferring(true);
  ref.read(aiMaskStatusMessageProvider.notifier).setMessage(
      'Extracting portrait depth map… Please wait a moment');
  try {
    final depthResult =
        await ref.read(embeddedDepthExtractorProvider)(bytes);
    if (depthResult != null) {
      final alphas = depthResult.depth.map((b) => b / 255.0).toList();
      final idx = layers.length;
      notifier.addLayer(
        AdjustmentLayer.bitmap(
          width: depthResult.width,
          height: depthResult.height,
          alphas: alphas,
          exposure: 0.3,
          aiIntent: 'depth',
        ),
      );
      ref.read(nodeEditorProvider.notifier).enable();
      ref.read(nodeEditorProvider.notifier).select(idx);
      HapticFeedback.selectionClick();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).maskDepthLoaded)),
        );
      }
    } else {
      final activeDepth =
          ref.read(aiPluginProvider.notifier).getActivePluginForTask(AiTask.depthEstimation);
      final modelName = activeDepth?.name ?? 'Depth Anything V2';
      ref.read(aiMaskStatusMessageProvider.notifier).setMessage(
          'Synthesizing AI monocular depth map via $modelName…');
      final decoded = await AxEngine.decodeAnalysisProxy(bytes);
      final estimated = await ref.read(depthEstimatorProvider)(
        decoded.rgba,
        decoded.width,
        decoded.height,
      );
      final idx = layers.length;
      notifier.addLayer(
        AdjustmentLayer.bitmap(
          width: decoded.width,
          height: decoded.height,
          alphas: estimated.toList(),
          exposure: 0.3,
          aiIntent: 'depth',
        ),
      );
      ref.read(nodeEditorProvider.notifier).enable();
      ref.read(nodeEditorProvider.notifier).select(idx);
      HapticFeedback.selectionClick();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppStrings.of(context).maskDepthGenerated(modelName))),
        );
      }
    }
  } catch (e, st) {
    axLog(LogDomain.editor, 'Depth map extraction failed: $e', level: LogLevel.warning, error: e.toString(), stack: st.toString());
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.of(context).maskDepthFailed)),
      );
    }
  } finally {
    ref.read(aiMaskInferringProvider.notifier).setInferring(false);
    ref.read(aiMaskStatusMessageProvider.notifier).setMessage(null);
  }
}

void showCreateMaskSheet(BuildContext context, WidgetRef ref) {
  HapticFeedback.selectionClick();
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (modalCtx) {
      final isInferring = ref.watch(aiMaskInferringProvider);
      return Padding(
        padding: Insets.sheet,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Add New Mask',
                    style: Theme.of(modalCtx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.of(modalCtx).pop(),
                  ),
                ],
              ),
              const SizedBox(height: Insets.xs),
              CreateMaskCategorizedSection(
                context: modalCtx,
                ref: ref,
                isInferring: isInferring,
                onAddMask: (kind, {inverted = false, exposure}) =>
                    addMask(context, ref, kind, inverted: inverted, exposure: exposure),
                onAddAiSubject: ({required inverted}) =>
                    addAiSubjectMask(context, ref, inverted: inverted),
                onAddAiFace: () => addAiFaceMask(context, ref),
                onAddAiSkin: () => addAiSkinMask(context, ref),
                onAddAiHair: () => addAiHairMask(context, ref),
                onAddAiObject: () => addAiObjectMask(context, ref),
                onAddSky: () => addSkyMask(context, ref),
                onAddDepthMap: () => addDepthMapMask(context, ref),
                onAddLightingSplit: () => addAiLightingSplit(context, ref),
                onToolTap: () => Navigator.of(modalCtx).pop(),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// 1-Tap Adjustment Brush Presets (Lightroom parity).
enum AdjustmentBrushPreset {
  softenSkin,
  irisEnhance,
  teethWhiten,
  dodge,
  burn,
}

/// Creates a pre-configured non-destructive [MaskKind.brush] layer for [preset]
/// and activates on-canvas painting immediately.
void addBrushPreset(WidgetRef ref, AdjustmentBrushPreset preset) {
  final notifier = ref.read(recipeControllerProvider.notifier);
  final idx = ref.read(recipeControllerProvider).recipe.layers.length;
  final baseParams = emptyBrushParams(
    layout: BrushMaskLayout.regular,
    radius: 0.05,
    feather: 0.5,
  );
  final layer = switch (preset) {
    AdjustmentBrushPreset.softenSkin => AdjustmentLayer(
        maskKind: MaskKind.brush,
        maskParams: baseParams,
        texture: -0.45,
        clarity: -0.20,
        noiseReduction: 0.25,
        aiIntent: 'brush-skin',
      ),
    AdjustmentBrushPreset.irisEnhance => AdjustmentLayer(
        maskKind: MaskKind.brush,
        maskParams: baseParams,
        exposure: 0.25,
        clarity: 0.45,
        saturation: 0.25,
        sharpness: 0.35,
        aiIntent: 'brush-iris',
      ),
    AdjustmentBrushPreset.teethWhiten => AdjustmentLayer(
        maskKind: MaskKind.brush,
        maskParams: baseParams,
        exposure: 0.20,
        saturation: -0.35,
        temperature: -0.15,
        aiIntent: 'brush-teeth',
      ),
    AdjustmentBrushPreset.dodge => AdjustmentLayer(
        maskKind: MaskKind.brush,
        maskParams: baseParams,
        exposure: 0.40,
        shadows: 0.15,
        brushFlow: 0.35,
        aiIntent: 'brush-dodge',
      ),
    AdjustmentBrushPreset.burn => AdjustmentLayer(
        maskKind: MaskKind.brush,
        maskParams: baseParams,
        exposure: -0.40,
        highlights: -0.15,
        brushFlow: 0.35,
        aiIntent: 'brush-burn',
      ),
  };
  notifier.addLayer(layer);
  ref.read(nodeEditorProvider.notifier).enable();
  ref.read(nodeEditorProvider.notifier).select(idx);
  HapticFeedback.selectionClick();
}

/// Box-Select Object Masking: crops/masks subject segmentation inside
/// [normalizedBox] (`[0..1]` rect) to isolate any object cleanly.
Future<void> addAiObjectBoxMask(
  BuildContext context,
  WidgetRef ref, {
  Rect normalizedBox = const Rect.fromLTWH(0.25, 0.25, 0.5, 0.5),
}) async {
  final bytes = ref.read(activeImageBytesProvider);
  if (bytes == null) {
    final notifier = ref.read(recipeControllerProvider.notifier);
    final idx = ref.read(recipeControllerProvider).recipe.layers.length;
    notifier.addLayer(
      AdjustmentLayer(
        maskKind: MaskKind.radial,
        maskParams: [
          normalizedBox.center.dx,
          normalizedBox.center.dy,
          (normalizedBox.width * 0.5).clamp(0.05, 0.5),
          (normalizedBox.height * 0.5).clamp(0.05, 0.5),
          0.15,
        ],
        exposure: 0.35,
        aiIntent: 'object-box',
      ),
    );
    ref.read(nodeEditorProvider.notifier).enable();
    ref.read(nodeEditorProvider.notifier).select(idx);
    return;
  }

  ref.read(aiMaskInferringProvider.notifier).setInferring(true);
  ref.read(aiMaskStatusMessageProvider.notifier).setMessage(
      'Isolating boxed object on-device…');
  try {
    final segmenter = ref.read(subjectSegmenterProvider);
    final alphas = await segmenter(bytes, targetWidth: 256, targetHeight: 256);
    if (alphas != null && alphas.isNotEmpty) {
      final masked = Float32List(alphas.length);
      final x0 = (normalizedBox.left * 255).floor().clamp(0, 255);
      final x1 = (normalizedBox.right * 255).ceil().clamp(0, 255);
      final y0 = (normalizedBox.top * 255).floor().clamp(0, 255);
      final y1 = (normalizedBox.bottom * 255).ceil().clamp(0, 255);
      for (var y = y0; y <= y1; y++) {
        for (var x = x0; x <= x1; x++) {
          masked[y * 256 + x] = alphas[y * 256 + x];
        }
      }
      final notifier = ref.read(recipeControllerProvider.notifier);
      final idx = ref.read(recipeControllerProvider).recipe.layers.length;
      notifier.addLayer(
        AdjustmentLayer.bitmap(
          width: 256,
          height: 256,
          alphas: masked,
          exposure: 0.35,
          aiIntent: 'object-box',
        ),
      );
      ref.read(nodeEditorProvider.notifier).enable();
      ref.read(nodeEditorProvider.notifier).select(idx);
      HapticFeedback.selectionClick();
    }
  } finally {
    ref.read(aiMaskInferringProvider.notifier).setInferring(false);
    ref.read(aiMaskStatusMessageProvider.notifier).setMessage(null);
  }
}

void addMask(
  BuildContext context,
  WidgetRef ref,
  MaskKind kind, {
  String? groupId,
  MaskJoinOp joinOp = MaskJoinOp.add,
  bool inverted = false,
  double? exposure,
}) {
  final notifier = ref.read(recipeControllerProvider.notifier);
  final transform = ref.read(canvasTransformProvider);
  final center = transform?.viewportCenterNormalized() ?? const Offset(0.5, 0.5);
  final halfSpan = (0.25 / (transform?.scale ?? 1.0)).clamp(0.06, 0.35);
  final p0y = (center.dy - halfSpan).clamp(0.02, 0.98);
  final p1y = (center.dy + halfSpan).clamp(0.02, 0.98);
  final rx = (0.25 / (transform?.scale ?? 1.0)).clamp(0.05, 0.4);
  final ry = rx * (transform?.aspect ?? 1.0);

  final AdjustmentLayer layer = switch (kind) {
    MaskKind.brush => AdjustmentLayer(
      maskKind: MaskKind.brush,
      maskParams: const [0.06, 0.25, 0],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? 0.6,
    ),
    MaskKind.linear => AdjustmentLayer(
      maskKind: MaskKind.linear,
      maskParams: [center.dx, p0y, center.dx, p1y],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? 0.6,
    ),
    MaskKind.radial => AdjustmentLayer(
      maskKind: MaskKind.radial,
      maskParams: [center.dx, center.dy, rx, ry, 0.3],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? 0.7,
    ),
    MaskKind.subject => AdjustmentLayer(
      maskKind: MaskKind.subject,
      maskParams: [center.dx, center.dy, 0.28, 0.38, 0.25],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? (inverted ? -0.4 : 0.5),
    ),
    MaskKind.sky => AdjustmentLayer(
      maskKind: MaskKind.sky,
      maskParams: const [0.5, 0.15, 0.6],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      highlights: -0.6,
      saturation: 0.2,
    ),
    MaskKind.luminance => AdjustmentLayer(
      maskKind: MaskKind.luminance,
      maskParams: const [0, 0.4],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? 0.8,
    ),
    MaskKind.bitmap => AdjustmentLayer(
      maskKind: MaskKind.brush,
      maskParams: const [0.06, 0.25, 0],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? 0.6,
    ),
    MaskKind.colorRange => AdjustmentLayer(
      maskKind: MaskKind.colorRange,
      maskParams: const [0.0, 30.0, 0.0, 1.0, 0.0, 1.0, 0.1],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      saturation: 0.2,
    ),
    MaskKind.autoBrush => AdjustmentLayer(
      maskKind: MaskKind.autoBrush,
      maskParams: const [0.06, 0.25, 0.25, 0.5, 0.5, 0.5, 0],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? 0.6,
    ),
    MaskKind.depthRange => AdjustmentLayer(
      maskKind: MaskKind.depthRange,
      maskParams: const [0.2, 0.6, 0.1],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? 0.5,
    ),
    MaskKind.background => AdjustmentLayer(
      maskKind: MaskKind.background,
      maskParams: const [],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? -0.3,
    ),
    MaskKind.personFace => AdjustmentLayer(
      maskKind: MaskKind.personFace,
      maskParams: [center.dx, center.dy, rx, ry, 0.2],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? 0.3,
    ),
    MaskKind.personSkin => AdjustmentLayer(
      maskKind: MaskKind.personSkin,
      maskParams: [center.dx, center.dy, rx, ry, 0.2],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      contrast: -0.2,
    ),
    MaskKind.personHair => AdjustmentLayer(
      maskKind: MaskKind.personHair,
      maskParams: [center.dx, center.dy, rx, ry, 0.2],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      contrast: 0.2,
    ),
    MaskKind.object => AdjustmentLayer(
      maskKind: MaskKind.object,
      maskParams: [center.dx - rx, center.dy - ry, center.dx + rx, center.dy + ry, 0.1],
      inverted: inverted,
      groupId: groupId,
      joinOp: joinOp,
      exposure: exposure ?? 0.4,
    ),
  };

  final idx = ref.read(recipeControllerProvider).recipe.layers.length;
  if (groupId != null) {
    final groups = ref.read(recipeControllerProvider).recipe.maskGroups;
    final gi = groups.indexWhere((g) => g.id == groupId);
    if (gi != -1 && groups[gi].isGradeNeutral) {
      notifier.updateMaskGroup(groups[gi].withGradeOf(layer));
    }
    notifier.addLayerToGroup(
      groupId: groupId,
      layer: layer.withoutGrade,
      joinOp: joinOp,
    );
  } else {
    notifier.addLayer(layer);
  }
  ref.read(nodeEditorProvider.notifier).enable();
  ref.read(nodeEditorProvider.notifier).select(idx);
}
