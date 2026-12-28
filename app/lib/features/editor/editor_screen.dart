import 'dart:async' show unawaited;
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:universal_io/io.dart';
import 'dart:typed_data';
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart'
    show HapticFeedback, SystemChrome, SystemUiMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../color/advanced_spec.dart';
import '../../color/blur_spec.dart';
import '../../color/grade_spec.dart';
import '../../color/optics_spec.dart';
import '../../color/spatial_spec.dart';
import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../color/imported_lut.dart';
import '../../core/theme/aperture_transition.dart';
import '../../core/theme/design_tokens.dart';
import '../../core/theme/window_size_class.dart';
import '../../ui/desktop/desktop_workspace_home.dart' show recordDesktopRecentFile;
import 'background_export_worker.dart';
import 'editor_shortcuts.dart';
import 'export_progress.dart';
import '../../edit/active_image.dart' show activeImageBytesProvider;
import '../../edit/geometry_spec.dart';
import '../../edit/library_catalog.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe.dart';
import '../../edit/recipe_controller.dart';
import '../../edit/recipe_store.dart';
import '../../edit/tool_definition.dart';
import '../presets/preset_card_dialog.dart';
import '../../edit/xmp_sidecar.dart';
import '../../edit/xmp_writer.dart';
import '../../gallery/edit_preview_store.dart';
import '../../gallery/gallery_asset.dart';
import '../../gallery/gallery_controller.dart';
import '../../platform/photo_saver.dart';
import '../../l10n/app_strings.dart';
import 'export_options_sheet.dart';
import 'export_screen.dart';
import '../../engine/engine.dart';
import '../../engine/image_format.dart';
import '../../settings/app_settings.dart';
import '../../settings/shell_preference.dart';
import '../../settings/export_branding_settings.dart';
import '../../settings/export_settings.dart';
import '../../src/rust/api/export.dart' as rust_export;
import '../c2pa/c2pa_service.dart';
import '../../ui/app_shell.dart';
import '../../ui/common/app_primitives.dart';
import '../../ui/common/history_tree_sheet.dart';
import '../../ui/settings/settings_hub.dart';
import '../../ui/edit_activity.dart';
import '../../edit/active_image.dart' show currentEditingAssetProvider;
import '../../settings/xmp_sidecar_preference.dart';

/// The full-screen editor: a top app bar (back · undo · redo · export ·
/// overflow) over the shared [AppShell] (canvas + active shell toolbar). One
/// recipe is the single source of truth for the whole session (ADR 0008).
class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({
    super.key,
    this.asset,
    this.entryId,
    this.imageBytes,
    this.heroTag,
  });

  /// Photo to edit, loaded from [gallerySourceProvider].
  final GalleryAsset? asset;

  /// Catalog entry to read/write the recipe under (#73). Defaults to the
  /// original entry of [asset] (`orig:<assetId>`); virtual copies pass their
  /// own `vc:<…>` id while sharing [asset]'s pixels.
  final String? entryId;

  /// Direct JPEG bytes (used by the sample-editor entry point).
  final Uint8List? imageBytes;

  /// Optional custom hero tag to match the calling screen's Hero widget.
  final String? heroTag;

  /// The hero tag used for transition between gallery and editor.
  String? get resolvedHeroTag {
    if (heroTag != null) return heroTag;
    if (entryId != null && entryId!.startsWith('vc:')) {
      return 'photo-vc-$entryId';
    }
    return asset != null ? 'photo-${asset!.id}' : null;
  }

  /// The entry id this session saves to (null in sample mode, which has
  /// nothing to persist).
  String? get _entryId =>
      entryId ?? (asset != null ? originalEntryId(asset!.id) : null);

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  Uint8List? _bytes;
  GalleryAsset? _currentAsset;
  String? _currentEntryId;

  GalleryAsset? get currentAsset => _currentAsset;
  String? get currentEntryId => _currentEntryId;

  bool _loading = true;
  String? _error;
  bool _exporting = false;
  /// Live cancel token for an in-flight export (P4); null when idle.
  int? _exportCancelToken;
  /// Current export phase for the progress bar; null when idle.
  ExportPhase? _exportPhase;
  /// Engine render fraction (0..1) polled from the Rust progress cell.
  double _exportRenderFraction = 0;
  /// True while an [ExportProgressPoller] is actively feeding the render bar.
  /// DNG and TIFF16 exports lack a cancel token (no progress cell), so they
  /// show an indeterminate marquee instead of a fake percent.
  bool _exportPollerActive = false;
  /// True while the share sheet is being prepared (temp files writing).
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _currentAsset = widget.asset;
    _currentEntryId = widget._entryId;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _resolve();
  }

  Future<void> _resolve() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final asset = _currentAsset;
      final isRawAsset = asset != null && _isRawAsset(asset);
      Uint8List bytes;
      if (widget.imageBytes != null) {
        bytes = widget.imageBytes!;
      } else if (asset == null) {
        bytes = await AxEngine.syntheticJpeg(width: 1024, height: 1024);
      } else if (isRawAsset) {
        // RAW embedded preview fast path: show embedded JPEG immediately
        // while full demosaic runs in the background via _upgradeToMaster.
        final embedded = await ref
            .read(gallerySourceProvider)
            .loadPreview(asset.id);
        final extracted = await AxEngine.extractRawEmbeddedPreview(embedded);
        bytes = embedded;
        if (extracted != null && extracted.isNotEmpty) {
          bytes = extracted;
          axLog(LogDomain.editor, 'Using embedded RAW preview (${embedded.length} bytes)');
        }
      } else {
        bytes = await ref.read(gallerySourceProvider).loadPreview(asset.id);
      }
      if (bytes.isEmpty) throw StateError('The image could not be read.');
      if (!mounted) return;
      axLog(LogDomain.editor, 'Opened ${asset != null ? asset.id : 'sample image'}');

      // Restore this entry's saved (non-destructive) recipe, or start neutral.
      final notifier = ref.read(recipeControllerProvider.notifier);
      final entryId = _currentEntryId;
      if (entryId != null) {
        final saved = ref.read(recipeStoreProvider)[entryId];
        notifier.loadRecipe(saved ?? EditRecipe.neutral, label: 'Opened');
      } else {
        notifier.loadRecipe(EditRecipe.neutral, label: 'Sample');
      }

      setState(() {
        _bytes = bytes;
        _loading = false;
      });
      ref.read(currentEditingAssetProvider.notifier).setAsset(_currentAsset);
      ref.read(activeImageBytesProvider.notifier).setBytes(bytes);
      if (asset != null && widget.imageBytes == null) {
        unawaited(_upgradeToMaster(asset));
      }
    } catch (e) {
      axLog(LogDomain.editor, 'Open failed: $e', level: LogLevel.error);
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  /// Whether [asset] is a RAW file based on its MIME type or extension.
  bool _isRawAsset(GalleryAsset asset) {
    final mime = asset.mimeType ?? '';
    if (mime.startsWith('image/') && !mime.contains('jpeg') &&
        !mime.contains('png') && !mime.contains('webp') &&
        !mime.contains('gif') && !mime.contains('bmp') &&
        !mime.contains('heic') && !mime.contains('avif') &&
        !mime.contains('tiff')) {
      return true;
    }
    final ext = (asset.relativePath ?? '').toLowerCase();
    return ext.endsWith('.dng') || ext.endsWith('.cr2') ||
        ext.endsWith('.nef') || ext.endsWith('.arw') ||
        ext.endsWith('.rw2') || ext.endsWith('.orf') ||
        ext.endsWith('.pef') || ext.endsWith('.srw') ||
        ext.endsWith('.cr3') || ext.endsWith('.raf');
  }

  Future<void> _switchToAsset(GalleryAsset nextAsset) async {
    final entryId = _currentEntryId;
    if (entryId != null) {
      ref.read(recipeStoreProvider.notifier).put(
            entryId,
            ref.read(recipeControllerProvider).recipe,
          );
    }
    setState(() {
      _currentAsset = nextAsset;
      _currentEntryId = originalEntryId(nextAsset.id);
      _loading = true;
    });
    try {
      final bytes = await ref.read(gallerySourceProvider).loadPreview(nextAsset.id);
      if (!mounted) return;
      final newEntryId = _currentEntryId;
      final saved = newEntryId != null ? ref.read(recipeStoreProvider)[newEntryId] : null;
      ref.read(recipeControllerProvider.notifier).loadRecipe(
            saved ?? EditRecipe.neutral,
            label: 'Opened',
          );
      setState(() {
        _bytes = bytes;
        _loading = false;
      });
      ref.read(activeImageBytesProvider.notifier).setBytes(bytes);
      unawaited(_upgradeToMaster(nextAsset));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  /// Loads full master resolution bytes in the background and upgrades
  /// activeImageBytesProvider and preview surfaces for crisp 1:1 zoom inspection.
  Future<void> _upgradeToMaster(GalleryAsset asset) async {
    try {
      final masterBytes =
          await ref.read(gallerySourceProvider).loadImage(asset.id);
      if (!mounted || _currentAsset?.id != asset.id || masterBytes.isEmpty) {
        return;
      }
      ref.read(activeImageBytesProvider.notifier).setBytes(masterBytes);
      setState(() {
        _bytes = masterBytes;
      });
      axLog(LogDomain.editor, 'Upgraded ${asset.id} to full master resolution');
    } catch (e) {
      axLog(LogDomain.editor, 'Master background upgrade skipped: $e');
    }
  }

  void _navigateToNext() {
    final assets = ref.read(galleryControllerProvider).assets;
    if (assets.isEmpty) return;
    final currentId = _currentAsset?.id;
    if (currentId == null) return;
    final idx = assets.indexWhere((a) => a.id == currentId);
    if (idx >= 0 && idx + 1 < assets.length) {
      _switchToAsset(assets[idx + 1]);
    }
  }

  void _navigateToPrevious() {
    final assets = ref.read(galleryControllerProvider).assets;
    if (assets.isEmpty) return;
    final currentId = _currentAsset?.id;
    if (currentId == null) return;
    final idx = assets.indexWhere((a) => a.id == currentId);
    if (idx > 0) {
      _switchToAsset(assets[idx - 1]);
    }
  }

  Future<void> _export() => _onExportPressed();

  Future<void> _onExportPressed() async {
    final previewBytes = _bytes;
    final isRaw = previewBytes != null && isRawImage(previewBytes);
    int srcW = _currentAsset?.width ?? 0;
    int srcH = _currentAsset?.height ?? 0;
    if ((srcW <= 0 || srcH <= 0) && previewBytes != null && previewBytes.isNotEmpty) {
      try {
        final dims = isRaw
            ? await AxEngine.rawDimensions(previewBytes)
            : await AxEngine.jpegDimensions(previewBytes);
        srcW = dims.width;
        srcH = dims.height;
      } catch (e, st) {
        axLog(
          LogDomain.export,
          'Could not read source dimensions before export screen',
          level: LogLevel.debug,
          error: e.toString(),
          stack: st.toString(),
        );
      }
    }
    if (!mounted) return;
    final action = await ExportScreen.open(
      context,
      previewBytes: previewBytes,
      isRaw: isRaw,
      recipe: ref.read(recipeControllerProvider).recipe,
      sourceWidth: srcW > 0 ? srcW : 4032,
      sourceHeight: srcH > 0 ? srcH : 3024,
    );
    if (action == null || !mounted) return;
    await _handleExportAction(action);
  }

  Future<void> _handleExportAction(ExportAction action) async {
    switch (action) {
      case ExportAction.openExportStudio:
        await _onExportPressed();
        break;
      case ExportAction.saveToApertureX:
        await _saveToApertureX();
        break;
      case ExportAction.saveToPhotos:
        await _exportToPhotos();
        break;
      case ExportAction.savePng:
        await _exportPngToPhotos();
        break;
      case ExportAction.saveHeic:
        await _exportHeicToPhotos();
        break;
      case ExportAction.saveDngWithXmp:
        await _exportDngToPhotos();
        break;
      case ExportAction.saveTiff16:
        await _exportTiff16ToPhotos();
        break;
      case ExportAction.saveWebp:
        await _exportWebpJxlToPhotos('webp', 'webp');
        break;
      case ExportAction.saveJxl:
        await _exportWebpJxlToPhotos('jxl', 'jxl');
        break;
      case ExportAction.share:
        await _exportAndShare();
        break;
      case ExportAction.sharePresetCard:
        _exportPresetCard();
        break;
      case ExportAction.backgroundExport:
        await _queueBackgroundExport();
        break;
    }
  }

  void _exportPresetCard() {
    final recipe = ref.read(recipeControllerProvider).recipe;
    final params = <String, double>{};
    for (final p in Parameter.values) {
      final v = valueOf(recipe, p);
      final neutral = specOf(p).neutral;
      if ((v - neutral).abs() > 1e-4) {
        params[p.name] = v;
      }
    }
    final tool = ToolDefinition(
      name: 'Custom Look',
      description: 'Custom color grade from ApertureX',
      params: params.isEmpty ? {'contrast': 0.0} : params,
    );
    showPresetCardDialog(
      context,
      tool: tool,
      previewImageBytes: _bytes,
    );
  }

  Future<void> _queueBackgroundExport() async {
    final previewBytes = _bytes;
    if (previewBytes == null) return;
    try {
      final decoded = await AxEngine.decodeAnalysisProxy(previewBytes);
      final recipe = ref.read(recipeControllerProvider).recipe;
      final tempDir = await getTemporaryDirectory();
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final targetPath = '${tempDir.path}/export_$stamp.jpg';

      // The queue references the source by path. Writing the bytes to disk
      // keeps a decoded frame out of the task list — a batch of five 24 MP
      // photos would otherwise hold ~480 MB of RGBA at once.
      final sourcePath = '${tempDir.path}/export_source_$stamp.bin';
      await File(sourcePath).writeAsBytes(previewBytes, flush: true);

      final worker = ref.read(backgroundExportWorkerProvider.notifier);
      final taskId = worker.enqueue(
        sourcePath: sourcePath,
        width: decoded.width,
        height: decoded.height,
        recipe: recipe,
        targetPath: targetPath,
        format: ExportFormat.jpeg,
        layers: recipe.layers,
        lutAtlas: ref.read(importedLutProvider)?.rgba,
        lutSize: ref.read(importedLutProvider)?.size ?? 0,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export queued in background ($taskId)'),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to queue export: $e')),
      );
    }
  }

  /// Shared JPEG export pipeline: load → decode → token+poller → exportJpegFull
  /// → onSaveResult → cleanup. Handles state management and cancellation
  /// consistently across all export entry points (#PERF-02).
  ///
  /// [exportJpeg] builds the Rust export call with method-specific params and
  /// returns the exported JPEG bytes (or null if cancelled).
  /// [onSaveResult] receives the exported JPEG plus decoded metadata and
  /// performs the method-specific save (gallery / preview store / share).
  /// [onCancelled] is called when the export is cancelled.
  /// [onError] is called on failure and should show a snackbar.
  Future<void> _runJpegExportPipeline({
    required Future<Uint8List?> Function(
      RgbaImage decoded,
      Uint8List exif,
      int token,
      Uint8List bytes,
      EditRecipe recipe,
      int residentHandle,
    ) exportJpeg,
    required Future<void> Function(
      Uint8List jpeg,
      EditRecipe recipe,
      Uint8List exif,
      Uint8List rgba,
      int width,
      int height,
    ) onSaveResult,
    required VoidCallback onCancelled,
    required void Function(Object e) onError,
  }) async {
    final previewBytes = _bytes;
    if (previewBytes == null) return;
    setState(() {
      _exporting = true;
      _exportPhase = ExportPhase.loading;
      _exportRenderFraction = 0;
    });
    var token = 0;
    int? residentHandle;
    ExportProgressPoller? poller;
    try {
      final currentAsset = _currentAsset ?? widget.asset;
      final bytes = currentAsset != null
          ? await ref.read(gallerySourceProvider).loadImage(currentAsset.id)
          : previewBytes;

      if (bytes.isEmpty) throw StateError('The image could not be read.');

      final recipe = ref.read(recipeControllerProvider).recipe;
      final isRaw = isRawImage(bytes);
      if (!mounted) return;
      setState(() => _exportPhase = ExportPhase.decoding);
      final decoded = isRaw
          ? await AxEngine.decodeRawRgba(bytes)
          : await AxEngine.decodeJpegRgba(bytes);
      final exif = await AxEngine.extractExif(bytes);

      residentHandle = isRaw
          ? await AxEngine.previewOpen(
              rgba: decoded.rgba,
              width: decoded.width,
              height: decoded.height,
            )
          : await AxEngine.previewOpenJpeg(
              jpegBytes: bytes,
              maxDim: 0,
            );

      token = await AxEngine.exportCancelNew();
      if (!mounted) return;
      setState(() {
        _exportCancelToken = token;
        _exportPhase = ExportPhase.rendering;
        _exportPollerActive = true;
      });
      poller = ExportProgressPoller(
        token: token,
        read: AxEngine.exportProgressFraction,
        onValue: (fraction) {
          if (!mounted) return;
          setState(() => _exportRenderFraction = fraction);
        },
      )..start();

      final jpeg = await exportJpeg(
        decoded,
        exif,
        token,
        bytes,
        recipe,
        residentHandle,
      );
      if (jpeg == null) {
        onCancelled();
        return;
      }

      await onSaveResult(
        jpeg,
        recipe,
        exif,
        decoded.rgba,
        decoded.width,
        decoded.height,
      );
    } catch (e) {
      onError(e);
    } finally {
      poller?.stop();
      if (token != 0) {
        await AxEngine.exportCancelDrop(token);
      }
      if (residentHandle != null) {
        await AxEngine.previewClose(residentHandle);
      }
      if (mounted) {
        setState(() {
          _exporting = false;
          _exportCancelToken = null;
          _exportPhase = null;
          _exportRenderFraction = 0;
          _exportPollerActive = false;
        });
      }
    }
  }

  Future<void> _saveToApertureX() async {
    await _runJpegExportPipeline(
      exportJpeg: (decoded, exif, token, bytes, recipe, residentHandle) async {
        // Explicit save: proxy render with maxDim 1600, quality 85 (#85)
        return await AxEngine.exportJpegFullFromHandle(
          handle: residentHandle,
          spec: GradeSpec.fromRecipe(recipe),
          spatial: SpatialSpec.fromRecipe(recipe),
          geometry: GeometrySpec.fromRecipe(recipe),
          optics: OpticsSpec.fromRecipe(recipe),
          blur: LensBlurSpec.fromRecipe(recipe),
  advanced: AdvancedSpec.fromRecipe(recipe),
          layers: recipe.layers,
          maskGroups: recipe.maskGroups,
          retouchPatches: recipe.retouchPatches,
          doubleExposure: recipe.doubleExposure,
          lutAtlas: ref.read(importedLutProvider)?.rgba,
          lutSize: ref.read(importedLutProvider)?.size ?? 0,
          exif: exif,
          quality: 85,
          maxDim: 1600,
          cancelToken: token,
        );
      },
      onSaveResult: (jpeg, recipe, exif, rgba, width, height) async {
        if (!mounted) return;
        setState(() => _exportPhase = ExportPhase.saving);

        final entryId = _currentEntryId ?? widget._entryId ?? 'sample';
        final hash = computeRecipeHash(recipe);
        final aspect = width / height;
        int outW = width;
        int outH = height;
        if (outW > 1600 || outH > 1600) {
          if (aspect >= 1.0) {
            outW = 1600;
            outH = (1600 / aspect).round();
          } else {
            outH = 1600;
            outW = (1600 * aspect).round();
          }
        }

        final store = ref.read(editPreviewStoreProvider);
        await store.savePreview(
          entryId: entryId,
          jpegBytes: jpeg,
          width: outW,
          height: outH,
          recipeHash: hash,
        );

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Saved to Edits'),
            action: SnackBarAction(
              label: 'View',
              onPressed: () {
                if (Navigator.of(context).canPop()) {
                  Navigator.of(context).pop('show_edits');
                }
              },
            ),
          ),
        );
      },
      onCancelled: () {
        axLog(LogDomain.export, 'Save to ApertureX cancelled');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Save cancelled')),
          );
        }
      },
      onError: (e) {
        axLog(LogDomain.export, 'Save to ApertureX failed: $e',
            level: LogLevel.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Save failed: $e'),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _saveToApertureX(),
            ),
          ),
        );
      },
    );
  }

  Future<({rust_export.ExportBrandingSpec branding, rust_export.C2paExportSpec? c2pa})>
      _buildExportBrandingAndC2pa({
    required Uint8List bytes,
    required EditRecipe recipe,
    required Uint8List exif,
  }) async {
    final branding = ref.read(exportBrandingProvider);
    final c2paService = ref.read(c2paServiceProvider);

    var rustBranding = branding.toRustBrandingSpec();
    if (branding.enableMuseumFrame &&
        branding.exifLine1.isEmpty &&
        branding.exifLine2.isEmpty) {
      try {
        final meta = await AxEngine.getImageMetadata(bytes);
        final makeModel = [meta.make, meta.model]
            .where((s) => s != null && s.isNotEmpty)
            .join(' ');
        final lens = meta.lensModel ?? '';
        final line1 = [makeModel, lens].where((s) => s.isNotEmpty).join(' • ');
        final exposureParts = <String>[];
        if (meta.exposureTime != null && meta.exposureTime!.isNotEmpty) {
          exposureParts.add(meta.exposureTime!);
        }
        if (meta.iso != null && meta.iso! > 0) {
          exposureParts.add('ISO ${meta.iso}');
        }
        if (meta.fNumber != null && meta.fNumber! > 0) {
          exposureParts.add('f/${meta.fNumber!.toStringAsFixed(1)}');
        }
        final line2 = exposureParts.join(' • ');
        rustBranding = branding.copyWith(
          enableMuseumFrame: true,
          frameThemeIndex: branding.frameThemeIndex,
          exifLine1: line1.isEmpty ? 'APERTUREX • ORIGINAL' : line1,
          exifLine2: line2,
        ).toRustBrandingSpec();
      } catch (e, st) {
        axLog(LogDomain.export, 'Museum frame metadata build fallback: $e', level: LogLevel.debug, error: e.toString(), stack: st.toString());
      }
    }

    rust_export.C2paExportSpec? c2paSpec;
    if (branding.enableC2pa) {
      c2paSpec = await c2paService.buildExportSpec(
        enabled: true,
        recipeJson: jsonEncode(recipe.toJson()),
        exifSummary: 'Exif (${exif.length} bytes)',
      );
    }

    return (branding: rustBranding, c2pa: c2paSpec);
  }

  Future<void> _exportToPhotos() async {
    await _runJpegExportPipeline(
      exportJpeg: (decoded, exif, token, bytes, recipe, residentHandle) async {
        final settings = ref.read(exportSettingsProvider);
        // Build custom branding (Museum Frame, Signature, FOSS Badge) and C2PA provenance
        final exportCustoms = await _buildExportBrandingAndC2pa(
          bytes: bytes,
          recipe: recipe,
          exif: exif,
        );
        return await AxEngine.exportJpegFullFromHandle(
          handle: residentHandle,
          spec: GradeSpec.fromRecipe(recipe),
          spatial: SpatialSpec.fromRecipe(recipe),
          geometry: GeometrySpec.fromRecipe(recipe),
          optics: OpticsSpec.fromRecipe(recipe),
          blur: LensBlurSpec.fromRecipe(recipe),
  advanced: AdvancedSpec.fromRecipe(recipe),
          layers: recipe.layers,
          maskGroups: recipe.maskGroups,
          retouchPatches: recipe.retouchPatches,
          doubleExposure: recipe.doubleExposure,
          lutAtlas: ref.read(importedLutProvider)?.rgba,
          lutSize: ref.read(importedLutProvider)?.size ?? 0,
          exif: exif,
          branding: exportCustoms.branding,
          c2pa: exportCustoms.c2pa,
          quality: settings.quality,
          maxDim: settings.maxDim == 0 ? null : settings.maxDim,
          cancelToken: token,
          colorSpace: settings.colorSpace,
          ultraHdr: settings.ultraHdr,
          hdrHeadroom: settings.hdrHeadroom,
          outputSharpenMedia: settings.outputSharpenMedia,
          outputSharpen: settings.outputSharpen,
        );
      },
      onSaveResult: (jpeg, recipe, exif, rgba, width, height) async {
        if (!mounted) return;
        setState(() => _exportPhase = ExportPhase.saving);
        final outName = 'aperturex_${DateTime.now().millisecondsSinceEpoch}';
        final settings = ref.read(exportSettingsProvider);
        final saver = ref.read(photoSaverProvider);
        final PhotoSaveOutcome? outcome;
        if (settings.destination == ExportDestination.overwriteOriginal &&
            widget.asset != null) {
          outcome = await saver.saveOverwriteOriginal(
            jpeg,
            originalPath: widget.asset!.id,
          );
        } else {
          outcome = await saver.saveCopy(jpeg, originalName: outName);
        }
        if (outcome == null) {
          // User cancelled the dialog: abort quietly, no sidecar (#104).
          axLog(LogDomain.export, 'Save cancelled at the file dialog');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Save cancelled')),
            );
          }
          return;
        }
        // Sidecar next to the export (#77): the same recipe as a Lightroom-
        // readable .xmp, best effort (a failure logs, never fails the export).
        if (ref.read(xmpSidecarPreferenceProvider)) {
          await emitXmpSidecar(
            ref.read(exportSidecarSinkProvider),
            outName,
            recipe,
          );
        }
        axLog(
          LogDomain.export,
          'Exported $width×$height '
              '(q${settings.quality}, ${jpeg.length} bytes)',
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: switch (outcome) {
              OverwrittenOriginal(:final path) =>
                Text('Overwrote original at $path'),
              SavedToFile(:final file) => Text('Saved to ${file.path}'),
              SavedToGallery() => const Text('Saved to your photos'),
            },
            action: SnackBarAction(
              label: 'Share',
              onPressed: () => _share(jpeg, recipe),
            ),
          ),
        );
      },
      onCancelled: () {
        axLog(LogDomain.export, 'Export cancelled');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Export cancelled')),
          );
        }
      },
      onError: (e) {
        axLog(LogDomain.export, 'Export failed: $e', level: LogLevel.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _exportToPhotos(),
            ),
          ),
        );
      },
    );
  }

  Future<void> _exportWebpJxlToPhotos(
    String formatName, String extension,
  ) async {
    await _runJpegExportPipeline(
      exportJpeg: (decoded, exif, token, bytes, recipe, residentHandle) async {
        final settings = ref.read(exportSettingsProvider);
        final exportCustoms = await _buildExportBrandingAndC2pa(
          bytes: bytes,
          recipe: recipe,
          exif: exif,
        );
        return await AxEngine.exportJpegFullFromHandle(
          handle: residentHandle,
          spec: GradeSpec.fromRecipe(recipe),
          spatial: SpatialSpec.fromRecipe(recipe),
          geometry: GeometrySpec.fromRecipe(recipe),
          optics: OpticsSpec.fromRecipe(recipe),
          blur: LensBlurSpec.fromRecipe(recipe),
          advanced: AdvancedSpec.fromRecipe(recipe),
          layers: recipe.layers,
          maskGroups: recipe.maskGroups,
          retouchPatches: recipe.retouchPatches,
          doubleExposure: recipe.doubleExposure,
          lutAtlas: ref.read(importedLutProvider)?.rgba,
          lutSize: ref.read(importedLutProvider)?.size ?? 0,
          exif: exif,
          branding: exportCustoms.branding,
          c2pa: exportCustoms.c2pa,
          quality: settings.quality,
          formatName: formatName,
          maxDim: settings.maxDim == 0 ? null : settings.maxDim,
          cancelToken: token,
          colorSpace: settings.colorSpace,
          ultraHdr: false,
          hdrHeadroom: settings.hdrHeadroom,
          outputSharpenMedia: settings.outputSharpenMedia,
          outputSharpen: settings.outputSharpen,
        );
      },
      onSaveResult: (encoded, recipe, exif, rgba, width, height) async {
        if (!mounted) return;
        setState(() => _exportPhase = ExportPhase.saving);
        final outName = 'aperturex_${DateTime.now().millisecondsSinceEpoch}';
        final saver = ref.read(photoSaverProvider);
        final outcome = await saver.saveFile(
          encoded,
          name: outName,
          extension: extension,
        );
        if (outcome == null) {
          axLog(LogDomain.export, 'Save cancelled at the file dialog');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Save cancelled')),
            );
          }
          return;
        }
        if (ref.read(xmpSidecarPreferenceProvider)) {
          await emitXmpSidecar(
            ref.read(exportSidecarSinkProvider),
            outName,
            recipe,
          );
        }
        axLog(LogDomain.export,
            'Exported $width×$height $formatName (${encoded.length} bytes)');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: switch (outcome) {
              SavedToFile(:final file) => Text('Saved to ${file.path}'),
              SavedToGallery() => const Text('Saved to your photos'),
              _ => const Text('Saved'),
            },
          ),
        );
      },
      onCancelled: () {
        axLog(LogDomain.export, '$formatName export cancelled');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Export cancelled')),
          );
        }
      },
      onError: (e) {
        axLog(LogDomain.export, '$formatName export failed: $e',
            level: LogLevel.error);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('$formatName export failed: $e'),
              action: SnackBarAction(
                label: 'Retry',
                onPressed: () => _exportWebpJxlToPhotos(formatName, extension),
              ),
            ),
          );
        }
      },
    );
  }

  Future<void> _exportDngToPhotos() async {
    final previewBytes = _bytes;
    if (previewBytes == null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _exporting = true;
      _exportPhase = ExportPhase.loading;
      _exportRenderFraction = 0;
    });
    try {
      final currentAsset = _currentAsset ?? widget.asset;
      final bytes = currentAsset != null
          ? await ref.read(gallerySourceProvider).loadImage(currentAsset.id)
          : previewBytes;

      if (bytes.isEmpty) throw StateError('The image could not be read.');
      if (!isRawImage(bytes)) throw StateError('The image is not a RAW image.');

      final recipe = ref.read(recipeControllerProvider).recipe;
      final xmp = writeXmp(recipe);

      if (!mounted) return;
      setState(() => _exportPhase = ExportPhase.rendering);

      final dng = await AxEngine.exportDng(
        rawBytes: bytes,
        xmp: xmp,
      );

      if (!mounted) return;
      setState(() => _exportPhase = ExportPhase.saving);
      final outName = 'aperturex_${DateTime.now().millisecondsSinceEpoch}';

      // Desktop writes the dialog path directly; mobile stages a temp file
      // for gal — PhotoSaver owns that split (#104).
      final outcome = await ref
          .read(photoSaverProvider)
          .saveFile(dng, name: outName, extension: 'dng');
      if (outcome == null) {
        axLog(LogDomain.export, 'DNG save cancelled at the file dialog');
        messenger.showSnackBar(
          const SnackBar(content: Text('Save cancelled')),
        );
        return;
      }

      await emitXmpSidecar(
        ref.read(exportSidecarSinkProvider),
        outName,
        recipe,
      );

      axLog(
        LogDomain.export,
        'Exported lossless DNG with injected XMP (${dng.length} bytes)',
      );
      messenger.showSnackBar(
        SnackBar(
          content: outcome is SavedToFile
              ? Text('DNG saved to ${outcome.file.path}')
              : const Text('DNG saved to your photos'),
          action: SnackBarAction(
            label: 'Share',
            onPressed: () => _shareDng(Uint8List.fromList(dng)),
          ),
        ),
      );
    } catch (e) {
      axLog(LogDomain.export, 'DNG export failed: $e', level: LogLevel.error);
      messenger.showSnackBar(
        SnackBar(
          content: Text('DNG export failed: $e'),
          action: SnackBarAction(
            label: 'Retry',
            onPressed: () => _exportDngToPhotos(),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _exportPhase = null;
          _exportRenderFraction = 0;
        });
      }
    }
  }

  Future<void> _exportTiff16ToPhotos() async {
    if (_exporting) return;
    final bytes = widget.imageBytes;
    final recipe = ref.read(recipeControllerProvider).recipe;
    if (bytes == null || bytes.isEmpty) return;

    setState(() {
      _exporting = true;
      _exportPhase = ExportPhase.rendering;
    });
    try {
      final xmp = writeXmp(recipe);
      final tiff = await AxEngine.exportTiff16LinearGraded(
        bytes: bytes,
        isRaw: isRawImage(bytes),
        spec: GradeSpec.fromRecipe(recipe),
        xmp: xmp,
      );

      if (!mounted) return;
      setState(() => _exportPhase = ExportPhase.saving);

      final outName = 'aperturex_${DateTime.now().millisecondsSinceEpoch}';
      final outcome = await ref
          .read(photoSaverProvider)
          .saveFile(tiff, name: outName, extension: 'tiff');
      if (outcome == null) {
        axLog(LogDomain.export, 'TIFF save cancelled at the file dialog');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Save cancelled')),
          );
        }
        return;
      }

      await emitXmpSidecar(
        ref.read(exportSidecarSinkProvider),
        outName,
        recipe,
      );

      axLog(
        LogDomain.export,
        '16-bit linear TIFF saved: $outName (${tiff.length} bytes)',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved 16-bit linear TIFF ($outName)')),
        );
      }
    } catch (e, st) {
      axLog(
        LogDomain.export,
        '16-bit linear TIFF export failed: $e',
        level: LogLevel.error,
        error: e.toString(),
        stack: st.toString(),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('TIFF export failed: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _exportPhase = ExportPhase.loading;
        });
      }
    }
  }

  Future<void> _exportPngToPhotos() async {
    await _runJpegExportPipeline(
      exportJpeg: (decoded, exif, token, bytes, recipe, residentHandle) async {
        final settings = ref.read(exportSettingsProvider);
        final exportCustoms = await _buildExportBrandingAndC2pa(
          bytes: bytes,
          recipe: recipe,
          exif: exif,
        );
        return await AxEngine.exportJpegFullFromHandle(
          handle: residentHandle,
          spec: GradeSpec.fromRecipe(recipe),
          spatial: SpatialSpec.fromRecipe(recipe),
          geometry: GeometrySpec.fromRecipe(recipe),
          optics: OpticsSpec.fromRecipe(recipe),
          blur: LensBlurSpec.fromRecipe(recipe),
  advanced: AdvancedSpec.fromRecipe(recipe),
          layers: recipe.layers,
          maskGroups: recipe.maskGroups,
          retouchPatches: recipe.retouchPatches,
          doubleExposure: recipe.doubleExposure,
          lutAtlas: ref.read(importedLutProvider)?.rgba,
          lutSize: ref.read(importedLutProvider)?.size ?? 0,
          exif: exif,
          branding: exportCustoms.branding,
          c2pa: exportCustoms.c2pa,
          quality: settings.quality,
          maxDim: settings.maxDim == 0 ? null : settings.maxDim,
          cancelToken: token,
          colorSpace: settings.colorSpace,
          ultraHdr: false,
          hdrHeadroom: settings.hdrHeadroom,
          outputSharpenMedia: settings.outputSharpenMedia,
          outputSharpen: settings.outputSharpen,
        );
      },
      onSaveResult: (jpeg, recipe, exif, rgba, width, height) async {
        if (!mounted) return;
        setState(() => _exportPhase = ExportPhase.saving);

        final baked = await AxEngine.decodeJpegRgba(jpeg);
        final png = await AxEngine.exportPng(
          rgba: baked.rgba,
          width: baked.width,
          height: baked.height,
        );

        if (!mounted) return;
        final settings = ref.read(exportSettingsProvider);
        final baseName =
            widget.asset?.id.split('/').last.split('\\').last ?? 'photo';
        final outName =
            settings.formatFilename(original: baseName, preset: 'lossless');

        final outcome = await ref
            .read(photoSaverProvider)
            .saveFile(png, name: outName, extension: 'png');
        if (outcome == null) {
          axLog(LogDomain.export, 'PNG save cancelled at the file dialog');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Save cancelled')),
            );
          }
          return;
        }

        if (ref.read(xmpSidecarPreferenceProvider)) {
          await emitXmpSidecar(
            ref.read(exportSidecarSinkProvider),
            outName,
            recipe,
          );
        }

        axLog(LogDomain.export, 'Exported PNG lossless (${png.length} bytes)');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: outcome is SavedToFile
                  ? Text('PNG saved to ${outcome.file.path}')
                  : const Text('PNG saved to your photos'),
            ),
          );
        }
      },
      onCancelled: () {
        axLog(LogDomain.export, 'PNG export cancelled');
      },
      onError: (e) {
        axLog(LogDomain.export, 'PNG export failed: $e', level: LogLevel.error);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('PNG export failed: $e'),
              action: SnackBarAction(
                label: 'Retry',
                onPressed: () => _exportPngToPhotos(),
              ),
            ),
          );
        }
      },
    );
  }

  Future<void> _exportHeicToPhotos() async {
    await _runJpegExportPipeline(
      exportJpeg: (decoded, exif, token, bytes, recipe, residentHandle) async {
        final settings = ref.read(exportSettingsProvider);
        final exportCustoms = await _buildExportBrandingAndC2pa(
          bytes: bytes,
          recipe: recipe,
          exif: exif,
        );
        return await AxEngine.exportJpegFullFromHandle(
          handle: residentHandle,
          spec: GradeSpec.fromRecipe(recipe),
          spatial: SpatialSpec.fromRecipe(recipe),
          geometry: GeometrySpec.fromRecipe(recipe),
          optics: OpticsSpec.fromRecipe(recipe),
          blur: LensBlurSpec.fromRecipe(recipe),
  advanced: AdvancedSpec.fromRecipe(recipe),
          layers: recipe.layers,
          maskGroups: recipe.maskGroups,
          retouchPatches: recipe.retouchPatches,
          doubleExposure: recipe.doubleExposure,
          lutAtlas: ref.read(importedLutProvider)?.rgba,
          lutSize: ref.read(importedLutProvider)?.size ?? 0,
          exif: exif,
          branding: exportCustoms.branding,
          c2pa: exportCustoms.c2pa,
          quality: settings.quality,
          maxDim: settings.maxDim == 0 ? null : settings.maxDim,
          cancelToken: token,
          colorSpace: settings.colorSpace,
          ultraHdr: false,
          hdrHeadroom: settings.hdrHeadroom,
          outputSharpenMedia: settings.outputSharpenMedia,
          outputSharpen: settings.outputSharpen,
        );
      },
      onSaveResult: (jpeg, recipe, exif, rgba, width, height) async {
        if (!mounted) return;
        setState(() => _exportPhase = ExportPhase.saving);

        final baked = await AxEngine.decodeJpegRgba(jpeg);
        final settings = ref.read(exportSettingsProvider);
        final heic = await AxEngine.exportHeic(
          rgba: baked.rgba,
          width: baked.width,
          height: baked.height,
          quality: settings.quality,
        );

        if (!mounted) return;
        final baseName =
            widget.asset?.id.split('/').last.split('\\').last ?? 'photo';
        final outName =
            settings.formatFilename(original: baseName, preset: 'heic');

        final outcome = await ref
            .read(photoSaverProvider)
            .saveFile(heic, name: outName, extension: 'heic');
        if (outcome == null) {
          axLog(LogDomain.export, 'HEIC save cancelled at the file dialog');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Save cancelled')),
            );
          }
          return;
        }

        if (ref.read(xmpSidecarPreferenceProvider)) {
          await emitXmpSidecar(
            ref.read(exportSidecarSinkProvider),
            outName,
            recipe,
          );
        }

        axLog(LogDomain.export, 'Exported HEIC (${heic.length} bytes)');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: outcome is SavedToFile
                  ? Text('HEIC saved to ${outcome.file.path}')
                  : const Text('HEIC saved to your photos'),
            ),
          );
        }
      },
      onCancelled: () {
        axLog(LogDomain.export, 'HEIC export cancelled');
      },
      onError: (e) {
        axLog(LogDomain.export, 'HEIC export failed: $e', level: LogLevel.error);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('HEIC export failed: $e'),
              action: SnackBarAction(
                label: 'Retry',
                onPressed: () => _exportHeicToPhotos(),
              ),
            ),
          );
        }
      },
    );
  }

  Future<void> _exportAndShare() async {
    await _runJpegExportPipeline(
      exportJpeg: (decoded, exif, token, bytes, recipe, residentHandle) async {
        final settings = ref.read(exportSettingsProvider);
        // Build custom branding (Museum Frame, Signature, FOSS Badge) and C2PA provenance
        final exportCustoms = await _buildExportBrandingAndC2pa(
          bytes: bytes,
          recipe: recipe,
          exif: exif,
        );
        return await AxEngine.exportJpegFullFromHandle(
          handle: residentHandle,
          spec: GradeSpec.fromRecipe(recipe),
          spatial: SpatialSpec.fromRecipe(recipe),
          geometry: GeometrySpec.fromRecipe(recipe),
          optics: OpticsSpec.fromRecipe(recipe),
          blur: LensBlurSpec.fromRecipe(recipe),
  advanced: AdvancedSpec.fromRecipe(recipe),
          layers: recipe.layers,
          maskGroups: recipe.maskGroups,
          retouchPatches: recipe.retouchPatches,
          doubleExposure: recipe.doubleExposure,
          lutAtlas: ref.read(importedLutProvider)?.rgba,
          lutSize: ref.read(importedLutProvider)?.size ?? 0,
          exif: exif,
          branding: exportCustoms.branding,
          c2pa: exportCustoms.c2pa,
          quality: settings.quality,
          maxDim: settings.maxDim == 0 ? null : settings.maxDim,
          cancelToken: token,
          colorSpace: settings.colorSpace,
          ultraHdr: settings.ultraHdr,
          hdrHeadroom: settings.hdrHeadroom,
          outputSharpenMedia: settings.outputSharpenMedia,
          outputSharpen: settings.outputSharpen,
        );
      },
      onSaveResult: (jpeg, recipe, exif, rgba, width, height) async {
        if (!mounted) return;
        await _share(jpeg, recipe);
      },
      onCancelled: () {
        axLog(LogDomain.export, 'Export cancelled');
      },
      onError: (e) {
        axLog(LogDomain.export, 'Export and share failed: $e', level: LogLevel.error);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            action: SnackBarAction(
              label: 'Retry',
              onPressed: () => _exportAndShare(),
            ),
          ),
        );
      },
    );
  }

  Future<void> _cancelExport() async {
    final token = _exportCancelToken;
    if (token == null) return;
    axLog(LogDomain.export, 'Cancel requested');
    await AxEngine.exportCancelSet(token);
  }

  Future<void> _share(Uint8List jpeg, EditRecipe recipe) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sharing = true);
    final tempFiles = <File>[];
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/aperturex-share.jpg');
      await file.writeAsBytes(jpeg, flush: true);
      tempFiles.add(file);
      // The .xmp rides along so the user can drop it next to the photo in
      // Lightroom/darktable (#77 — edits must be able to leave the app).
      final xmp = File(
        '${dir.path}/${XmpSidecar.fileNameFor('aperturex-share.jpg')}',
      );
      await xmp.writeAsString(writeXmp(recipe), flush: true);
      tempFiles.add(xmp);
      if (!mounted) return;
      setState(() => _sharing = false);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(file.path, mimeType: 'image/jpeg'),
            XFile(xmp.path, mimeType: 'application/xml'),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _sharing = false);
      messenger.showSnackBar(SnackBar(content: Text('Share failed: $e')));
    } finally {
      // Clean up temp files after sharing (#SEC-01).
      for (final f in tempFiles) {
        if (await f.exists()) {
          await f.delete();
        }
      }
    }
  }

  Future<void> _shareDng(Uint8List dngBytes) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sharing = true);
    final tempFiles = <File>[];
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/aperturex-share.dng');
      await file.writeAsBytes(dngBytes, flush: true);
      tempFiles.add(file);
      if (!mounted) return;
      setState(() => _sharing = false);
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(file.path, mimeType: 'image/x-adobe-dng'),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _sharing = false);
      messenger.showSnackBar(SnackBar(content: Text('Share failed: $e')));
    } finally {
      // Clean up temp files after sharing (#SEC-01).
      for (final f in tempFiles) {
        if (await f.exists()) {
          await f.delete();
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Persist every edit back to this photo's recipe (non-destructive editing:
    // the recipe survives leaving and re-opening the photo).
    ref.listen(recipeControllerProvider, (previous, next) {
      final entryId = _currentEntryId;
      if (entryId != null) {
        ref.read(recipeStoreProvider.notifier).put(entryId, next.recipe);
      }
    });

    final canUndo = ref.watch(
      recipeControllerProvider.select((s) => s.index > 0),
    );
    final canRedo = ref.watch(
      recipeControllerProvider.select((s) => s.index < s.history.length - 1),
    );
    final notifier = ref.read(recipeControllerProvider.notifier);
    final active = ref.watch(editActivityProvider);
    final glassmorphic = ref.watch(glassmorphicUiProvider);

    // Active Mode (issue #26): hand the whole screen to the photo while the
    // user is touching it — system bars out, chrome faded; restore on lift.
    ref.listen(editActivityProvider, (previous, next) {
      if (previous == next) return;
      SystemChrome.setEnabledSystemUIMode(
        next ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    });

    final strings = AppStrings.of(context);
    final undo = Semantics(
      label: strings.undo,
      hint: 'Double tap to undo, long press to open edit history tree',
      button: true,
      enabled: canUndo,
      child: Tooltip(
        message: strings.undo,
        triggerMode: TooltipTriggerMode.manual,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () {
            HapticFeedback.mediumImpact();
            HistoryTreeSheet.show(context);
          },
          child: IconButton(
            tooltip: null,
            onPressed: canUndo ? notifier.undo : null,
            icon: const Icon(Icons.undo),
          ),
        ),
      ),
    );
    final redo = IconButton(
      tooltip: strings.redo,
      onPressed: canRedo ? notifier.redo : null,
      icon: const Icon(Icons.redo),
    );
    final more = Semantics(
      label: 'More options and photo details',
      button: true,
      child: IconButton(
        tooltip: 'More',
        onPressed: () => _openSettings(context),
        icon: const Icon(Icons.more_vert),
      ),
    );
    final isWideViewport =
        windowSizeClassFor(MediaQuery.sizeOf(context).width) !=
        WindowSizeClass.compact;
    final openAnother = isWideViewport
        ? IconButton(
            key: const Key('editor-open-another-btn'),
            tooltip: 'Open Image…',
            onPressed: () async {
              try {
                final picked = await FilePicker.pickFile(type: FileType.image);
                if (picked == null || !context.mounted) return;
                final path = picked.path;
                if (path != null && path.isNotEmpty) {
                  await recordDesktopRecentFile(path);
                }
                final bytes = await picked.readAsBytes();
                if (!context.mounted) return;
                Navigator.of(context).pushReplacement(
                  AperturePageRoute<void>(
                    builder: (_) => EditorScreen(imageBytes: bytes),
                  ),
                );
              } catch (e, st) {
                axLog(
                  LogDomain.editor,
                  'Open image from editor failed: $e',
                  level: LogLevel.warning,
                  error: '$e',
                  stack: '$st',
                );
              }
            },
            icon: const Icon(Icons.file_open_outlined, size: 20),
          )
        : const SizedBox.shrink();
    final shellKind = ref.watch(shellPreferenceProvider);
    final shellSwitch = IconButton(
      key: const Key('editor-shell-switch-btn'),
      tooltip: shellKind == AppShellKind.lightroom
          ? 'Switch to Gesture HUD'
          : 'Switch to Lightroom Inspector',
      onPressed: () {
        HapticFeedback.selectionClick();
        ref.read(shellPreferenceProvider.notifier).select(
              shellKind == AppShellKind.lightroom
                  ? AppShellKind.snapseed
                  : AppShellKind.lightroom,
            );
      },
      icon: Icon(
        shellKind == AppShellKind.lightroom
            ? Icons.gesture_outlined
            : Icons.tune_outlined,
        size: 20,
      ),
    );
    final export = Semantics(
      label: _exporting ? 'Cancel export' : '${strings.export} photo',
      hint: _exporting
          ? 'Double tap to cancel the current export'
          : 'Double tap to open export options',
      button: true,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          visualDensity: VisualDensity.compact,
          shape: const RoundedRectangleBorder(borderRadius: Radii.smAll),
        ),
        onPressed: _bytes == null
            ? null
            : _exporting
                ? _cancelExport
                : _export,
        icon: _exporting
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: 'Exporting in progress',
                ),
              )
            : const Icon(Icons.ios_share, size: 16),
        label: Text(_exporting ? 'Cancel' : strings.export),
      ),
    );

    return EditorShortcuts(
      entryId: _currentEntryId ?? widget._entryId,
      child: Scaffold(
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: AnimatedOpacity(
            opacity: active ? 0 : 1,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            child: ExcludeSemantics(
              excluding: active,
              child: IgnorePointer(
                ignoring: active,
                child: AppBar(
                  leading: const BackButton(),
                  centerTitle: true,
                  title: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Hero(
                        tag: 'aperture-studio-emblem',
                        child: Icon(
                          Icons.camera_outlined,
                          size: 16,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      undo,
                      const SizedBox(width: 8),
                      redo,
                    ],
                  ),
                  actions: [
                    if (isWideViewport) openAnother,
                    shellSwitch,
                    export,
                    const SizedBox(width: 4),
                    more,
                    const SizedBox(width: Insets.xs),
                  ],
                  backgroundColor: glassmorphic
                      ? Theme.of(context).colorScheme.surface.withValues(alpha: 0.70)
                      : null,
                  flexibleSpace: glassmorphic
                      ? ClipRect(
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                            child: const SizedBox.expand(),
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
        body: Column(
          children: [
            // Slim determinate bar under the app bar while an export runs:
            // phase label + percent, fed by the Rust progress cell (no more
            // "frozen Cancel button" during a long render).
            if (_exporting)
              ExportProgressBar(
                key: const Key('export-progress'),
                label: _exportPhase == null
                    ? 'Exporting'
                    : phaseLabel(_exportPhase!),
                // No poller (DNG / TIFF16) → indeterminate marquee, not a stuck
                // percent. Only JPEG/HDR-merge exports poll the Rust cell.
                value: _exportPhase == null || !_exportPollerActive
                    ? null
                    : exportOverall(_exportPhase!, _exportRenderFraction),
                onCancel: _cancelExport,
              ),
            Expanded(
              child: Stack(
                children: [
                  _body(),
                  // Modal barrier while the share sheet's temp files are
                  // being written. It dismisses itself right before the system
                  // share UI opens, so the user only ever sees it for the
                  // file-write window.
                  if (_sharing)
                    Positioned.fill(
                      child: ColoredBox(
                        color: Theme.of(context)
                            .colorScheme
                            .scrim
                            .withValues(alpha: 0.32),
                        child: const Center(
                          child: Card(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SizedBox(
                                    width: 28,
                                    height: 28,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                    ),
                                  ),
                                  SizedBox(height: 14),
                                  Text('Preparing share…'),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      final strings = AppStrings.of(context);
      return EmptyState(
        icon: Icons.broken_image_outlined,
        title: strings.couldNotOpenPhoto,
        message: _error,
        action: FilledButton.tonal(
          onPressed: _resolve,
          child: Text(strings.tryAgain),
        ),
      );
    }
    return AppShell(
      imageBytes: _bytes,
      heroTag: widget.resolvedHeroTag,
      onNextPhoto: _navigateToNext,
      onPreviousPhoto: _navigateToPrevious,
    );
  }

  void _openSettings(BuildContext context) {
    SettingsHub.show(context);
  }
}
