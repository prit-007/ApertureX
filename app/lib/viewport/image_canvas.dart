import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:universal_io/io.dart' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';

import '../color/advanced_spec.dart';
import '../color/grade_spec.dart';
import '../color/histogram_view.dart';
import '../color/imported_lut.dart';
import '../color/lut_atlas.dart';
import '../color/lut_texture.dart';
import '../color/tat.dart';
import '../edit/active_image.dart';
import '../edit/lens_blur_controller.dart';
import '../edit/muted_parameters.dart';
import '../edit/parameter.dart';
import '../edit/recipe.dart';
import '../edit/recipe_controller.dart';
import '../edit/recipe_state.dart';
import '../edit/settings_clipboard.dart';
import '../edit/snapshots_provider.dart';
import '../engine/engine.dart';
import '../engine/image_format.dart';
import '../engine/preview_texture.dart';
import '../features/editor/editor_shortcuts.dart';
import '../gallery/gallery_controller.dart' show gallerySourceProvider;
import '../ui/edit_activity.dart';
import '../core/haptics.dart';
import '../core/theme/design_tokens.dart';
import '../gesture/gesture_interpreter.dart';
import '../gesture/zone_mask.dart';
import '../settings/app_settings.dart';
import 'compare_hold.dart';
import 'base_spec.dart';
import 'change_keys.dart';
import 'wiper_compare.dart';
import 'split_compare.dart';
import 'exposure_assist.dart';
import 'canvas_transform.dart';
import 'canvas_painter.dart';
import 'depth_visualizer_overlay.dart';
import 'focus_ring.dart';
import 'exif_orientation.dart';
import 'live_warp.dart';
import 'mask_peek.dart';
import 'preview_surface.dart';
import 'roi_decoder.dart';
import 'roi_overlay.dart';
import 'shader_warmup.dart';
import 'soft_proofing.dart';
import 'tile_grid.dart';
import 'tile_lru.dart';

/// Computes the next zoom scale from a desktop mouse wheel / trackpad
/// scroll event (`scrollDeltaY < 0` zooms in, `> 0` zooms out).
double computeScrollZoomScale({
  required double currentScale,
  required double scrollDeltaY,
  double minScale = 1.0,
  double maxScale = 8.0,
}) {
  if (scrollDeltaY == 0) return currentScale.clamp(minScale, maxScale);
  final factor = math.pow(1.0018, -scrollDeltaY).toDouble();
  return (currentScale * factor).clamp(minScale, maxScale);
}

/// The contain-fit display size of [content] within [bounds]: the largest
/// size at which the whole content is visible with its aspect preserved.
/// (Top-level so unit tests can pin the behaviour directly.)
Size fitContained(Size content, Size bounds) {
  if (content.width <= 0 || content.height <= 0) return bounds;
  if (bounds.width <= 0 || bounds.height <= 0) return bounds;
  final scale = math.min(
    bounds.width / content.width,
    bounds.height / content.height,
  );
  return Size(content.width * scale, content.height * scale);
}

/// The shared editing canvas, rendered by BOTH shells (ADR 0008 invariant).
///
/// **Gesture routing** (the fix for the classic zoom-vs-edit conflict): a single
/// scale recognizer owns the surface and routes by finger count —
///  * **1 finger** → the edit model (Snapseed shell, via [editInterpreter]) or,
///    in the Lightroom shell, pan; the Target-Adjust tool uses it too;
///  * **2+ fingers** → zoom + pan (the transform is built here);
///  * **long-press** → before/after compare; **double-tap** → reset zoom.
///
/// **Rendering**: the image is drawn **contain-fit** (the whole photo is
/// always visible, centred, aspect preserved — Lightroom-style) and the chrome
/// floats above it as a HUD. Processing runs at proxy resolution with split
/// base/grade bakes (see the field docs below).
class ImageCanvas extends ConsumerStatefulWidget {
  const ImageCanvas({
    super.key,
    this.imageBytes,
    this.heroTag,
    this.editInterpreter,
    this.onTap,
  });

  /// JPEG bytes of the photo being edited (null → the built-in sample).
  final Uint8List? imageBytes;

  /// Optional [Hero] tag so the gallery thumbnail can fly into the editor
  /// canvas on open (issue: buttery gallery→editor transition).
  final String? heroTag;

  /// When non-null, 1-finger drags are routed to this Snapseed gesture model
  /// instead of panning (Lightroom).
  final GestureInterpreter? editInterpreter;

  /// Tapping the canvas toggles Immersive Mode (dissolving HUD chrome).
  final VoidCallback? onTap;

  @override
  ConsumerState<ImageCanvas> createState() => _ImageCanvasState();
}

class _ImageCanvasState extends ConsumerState<ImageCanvas>
    with TickerProviderStateMixin {
  /// Longest side of the preview proxy. ~1.3MP on mobile for fast scrubbing,
  /// 2560px on desktop (Windows/macOS/Linux) so high-res images stay crisp on
  /// wide monitors even while rotated/cropped.
  static int get _maxPreviewDim =>
      (Platform.isWindows || Platform.isMacOS || Platform.isLinux) ? 2560 : 1440;

  /// Settled preview LUT matches export LUT resolution (65³) for parity.
  static const int _previewLutSize = 65;

  /// Fast 17³ LUT during active gesture drags (~3.2x faster bake &
  /// GPU upload than 25³); settles to 65³ 80ms after release.
  static const int _scrubLutSize = 17;

  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  ui.Image? _source; // proxy, unedited — for the before/after compare
  /// Handle of the decoded proxy resident in Rust (#37 spike A); all base
  /// bakes and histograms reference it instead of shuttling pixels.
  int? _previewHandle;

  /// Whether the 16-bit scene-linear pipeline is active for wide-dynamic-range RAW inputs.
  final bool _useLinearPipeline = true;
  Float32List? _linearProxy;

  /// Returns the cached scene-linear float proxy when operating in linear float mode.
  Float32List? get linearProxy => _linearProxy;

  /// Asset whose embedded GDepth map is already loaded into [_previewHandle].
  String? _embeddedDepthAssetId;

  /// Handle of the 50% downscaled proxy resident in Rust for active scrubbing.
  int? _fastProxyHandle;
  bool _isBaseProxy = false;
  int? _lastProxyBaseKey;
  Timer? _settleDebounce;
  bool _pendingForceFullRes = false;

  ui.Image? _baseImage; // geometry + spatial + masks applied
  Uint8List? _baseRgba;
  int _baseW = 0;
  int _baseH = 0;

  /// Baked snapshot image for A/B compare. When [snapshotCompareEnabledProvider]
  /// is on and [snapshotCompareRecipeProvider] holds a recipe, this image is
  /// shown as the "before" side of the compare instead of the original source.
  ui.Image? _snapshotImage;

  /// Spike B: platform texture id when Rust writes frames straight into a
  /// Flutter `Texture` (zero pixels over the bridge). Null → spike-A
  /// return-frame + shader path. `_useTexture` is false while an imported LUT
  /// is active (the Rust render path doesn't carry an external atlas), so the
  /// shader path keeps imported-LUT support.
  int? _textureId;
  int _textureW = 0;
  int _textureH = 0;
  bool _useTexture = false;

  ui.Image? _lut;
  int _activeLutSize = _previewLutSize;

  bool _failed = false;
  bool _comparing = false;
  bool _editing = false;
  bool _needsReset = true;
  bool _viewInitialized = false;
  double _devicePixelRatio = 1.0;
  bool _disposed = false;
  int _bakeToken = 0;
  final ValueNotifier<bool> _busy = ValueNotifier(false);
  int? _lastBaseKey;
  int? _lastGradeKey;
  int _importedKey = 0;
  int? _tatBand;
  Timer? _debounce;
  Timer? _histogramDebounce;
  bool _baking = false;
  EditRecipe? _pendingRecipe;
  EditRecipe? _pendingSnapshotRecipe;
  bool _pendingBaseChanged = false;
  bool _pendingGradeChanged = false;

  // --- high-zoom tiles (#16) ----------------------------------------------
  // Level-0 tiles of the ORIGINAL frame, decoded natively (never the full
  // frame), baked with the same spatial+mask chain as the proxy through
  // `bake_roi_rect`, and drawn over the proxy through the grading shader
  // once the proxy would upscale. The editing canvas uses level 0 only —
  // the proxy itself already covers every zoom below the ROI gate
  // (`scale * fitted.width >= proxyW`) — so the multi-level mip pyramid
  // (`TilePyramid`, removed with the `TileViewport` harness in #167) is
  // not needed here.
  static const int _tileSize = 512;

  /// Decoded-tile cache budget. A 512×512 RGBA tile is 1 MiB; 64 tiles is
  /// comfortably more than one screenful at the worst zoom.
  static const int _tileBudgetBytes = 64 << 20;

  final RoiDecoder _roiDecoder = RoiDecoder();
  final TileLru<TileCoord, ui.Image> _tiles = TileLru<TileCoord, ui.Image>(
    maxBytes: _tileBudgetBytes,
    sizeOf: (img) => img.width * img.height * 4,
    onEvict: (_, img) => img.dispose(),
  );
  Timer? _roiDebounce;
  int _roiToken = 0;
  Uint8List? _roiBytes; // the bytes actually loaded (widget bytes or sample)
  int _fullW = 0; // original source dims; 0 while unknown or RAW (no ROI)
  int _fullH = 0;

  /// Level-0 tile grid once the full-res dims are known; null → no tiles.
  TileGrid? _tileGrid;

  /// Key of the spatial/mask recipe the cached tiles were baked with; any
  /// other change (including the first tile schedule) re-bakes. Grade-only
  /// edits don't invalidate — the shader picks up the new LUT on repaint.
  int? _tileBaseKey;

  /// True while any tile is decoding/baking — the painter shows the proxy
  /// underneath until the first tiles land, and `useTextureDelivery` stays
  /// off so the shader path (which draws the tiles) is live.
  bool _tilesActive = false;
  Size _lastFitted = Size.zero;
  Size _lastBounds = Size.zero;
  late final AnimationController _compare;

  /// Crossfade into/out of the auto-peeking mask view (issue #27).
  late final AnimationController _maskPeek;

  /// Continuous ticker for animated zebra peaking stripes (Issue #98).
  late final AnimationController _zebraTicker;

  // Transform (own, so it never fights the edit gestures).
  double _scale = 1;
  Offset _offset = Offset.zero;
  double _minScale = 1;
  double _startScale = 1;
  Offset _startOffset = Offset.zero;
  Offset _startFocal = Offset.zero;
  Offset _lastDoubleTapPos = Offset.zero;
  bool _multi = false;
  bool _zoneTargeting = false;
  bool _wiperDragging = false;
  final List<ProviderSubscription<dynamic>> _subscriptions = [];

  static int _selectGeometryTransform(RecipeState s) => Object.hash(
    s.recipe.straighten,
    s.recipe.perspectiveX,
    s.recipe.perspectiveY,
    s.recipe.skewX,
    s.recipe.skewY,
  );

  @override
  void initState() {
    super.initState();
    _compare = AnimationController(
      vsync: this,
      duration: AppMotion.microDuration,
    );
    _maskPeek = AnimationController(
      vsync: this,
      duration: AppMotion.standardDuration,
    );
    _zebraTicker = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
    // Re-evaluate delivery whenever a compare/peek crossfade settles: the
    // fade runs on the shader path, idle returns to zero-copy (#54).
    _compare.addStatusListener(_onDeliveryGestureSettled);
    _maskPeek.addStatusListener(_onDeliveryGestureSettled);
    _setupListeners();
    _load();
  }

  void _setupListeners() {
    _subscriptions.add(
      ref.listenManual<Uint8List?>(activeImageBytesProvider, (previous, next) {
        if (next != null && next.isNotEmpty && next != _roiBytes) {
          _upgradeRoiBytes(next);
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual(recipeControllerProvider, (previous, next) {
        if (previous?.recipe != next.recipe) {
          _scheduleBake(next.recipe);
          _scheduleRoi(); // spatial/mask changes must re-bake the overlay band
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual<bool>(
        recipeControllerProvider.select((s) => s.recipe.blurEnabled),
        (previous, next) {
          if (next && previous != true) unawaited(_ensureEmbeddedDepth());
        },
      ),
    );

    _subscriptions.add(
      ref.listenManual(
        importedLutProvider,
        (_, _) => _scheduleBake(ref.read(recipeControllerProvider).recipe),
      ),
    );

    _subscriptions.add(
      ref.listenManual(
        mutedParametersProvider,
        (_, _) => _scheduleBake(ref.read(recipeControllerProvider).recipe),
      ),
    );

    _subscriptions.add(
      ref.listenManual(zeroCopyTextureProvider, (_, enabled) {
        setState(() {
          _useTexture = _computeUseTexture();
          _needsReset = true;
        });
      }),
    );

    _subscriptions.add(
      ref.listenManual<ExposureAssistState>(exposureAssistProvider, (
        previous,
        next,
      ) {
        if (next.mode == ExposureAssistMode.zebras) {
          if (!_reduceMotion && !_zebraTicker.isAnimating) {
            _zebraTicker.repeat();
          }
        } else {
          if (_zebraTicker.isAnimating) {
            _zebraTicker.stop();
          }
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual<bool>(editActivityProvider, (previous, active) {
        if (previous == true && !active) {
          _settleDebounce?.cancel();
          _settleFullRes();
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual(maskPeekProvider, (previous, next) {
        if (previous == next) return;
        if (_reduceMotion) {
          _maskPeek.value = next ? 1.0 : 0.0;
        } else {
          if (next) {
            _maskPeek.forward();
          } else {
            _maskPeek.reverse();
          }
        }
        _scheduleBake(_renderRecipe(ref.read(recipeControllerProvider).recipe));
      }),
    );

    _subscriptions.add(
      ref.listenManual(compareHoldProvider, (previous, next) {
        if (previous == next) return;
        if (_reduceMotion) {
          _compare.value = next ? 1.0 : 0.0;
        } else {
          setState(() => _comparing = next);
          if (next) {
            _compare.forward();
          } else {
            _compare.reverse();
          }
        }
        _scheduleBake(_renderRecipe(ref.read(recipeControllerProvider).recipe));
      }),
    );

    _subscriptions.add(
      ref.listenManual<bool>(snapshotCompareEnabledProvider, (_, enabled) {
        if (enabled) {
          final snapshot = ref.read(snapshotCompareRecipeProvider);
          if (snapshot != null) {
            _scheduleSnapshotBake(snapshot);
          }
        } else {
          _snapshotImage?.dispose();
          _snapshotImage = null;
          setState(() {});
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual<EditRecipe?>(snapshotCompareRecipeProvider, (_, recipe) {
        if (ref.read(snapshotCompareEnabledProvider) && recipe != null) {
          _scheduleSnapshotBake(recipe);
        } else if (recipe == null) {
          _snapshotImage?.dispose();
          _snapshotImage = null;
          if (mounted) setState(() {});
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual(zoneMaskProvider, (previous, next) {
        if (previous?.isTargeting != next.isTargeting) {
          _scheduleBake(
            _renderRecipe(ref.read(recipeControllerProvider).recipe),
          );
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual(wiperCompareProvider, (previous, next) {
        if (previous?.isActive != next.isActive) {
          _scheduleBake(
            _renderRecipe(ref.read(recipeControllerProvider).recipe),
          );
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual(splitCompareProvider, (previous, next) {
        if (previous?.isEnabled != next.isEnabled) {
          _scheduleBake(
            _renderRecipe(ref.read(recipeControllerProvider).recipe),
          );
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual(softProofingProvider, (previous, next) {
        if (previous?.enabled != next.enabled) {
          _scheduleBake(
            _renderRecipe(ref.read(recipeControllerProvider).recipe),
          );
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual(canvasGestureProvider, (previous, next) {
        if (next == null) return;
        if (next.isStart && next.focalPoint != null) {
          _multi = true;
          _startScale = _scale;
          _startOffset = _offset;
          _startFocal = next.focalPoint!;
        } else if (next.isEnd) {
          _onScaleEnd();
        } else if (_multi && next.focalPoint != null) {
          final scale = (_scale * next.scaleDelta).clamp(_minScale, _maxScale);
          final offset = _offset + next.focalDelta;
          setState(() {
            _scale = scale;
            _offset = _clampOffset(offset, scale, _lastFitted, _lastBounds);
          });
          _scheduleRoi();
        }
      }),
    );

    _subscriptions.add(
      ref.listenManual<bool>(tatModeProvider, (previous, next) {
        if (!next && _baseRgba != null) {
          _baseRgba = null;
          _updatePixelSampler();
        } else if (next && _baseRgba == null) {
          _scheduleBake(ref.read(recipeControllerProvider).recipe);
        }
      }),
    );
  }

  @override
  void didUpdateWidget(ImageCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.imageBytes != null &&
        widget.imageBytes != oldWidget.imageBytes) {
      _upgradeRoiBytes(widget.imageBytes!);
    }
  }

  /// Upgrades the high-zoom ROI tile pyramid to the master photo's full
  /// resolution when master bytes arrive from background load.
  /// Preserves the user's active viewport scale and pan position perfectly.
  Future<void> _upgradeRoiBytes(Uint8List bytes) async {
    if (_disposed || !mounted) return;
    try {
      int width = 0;
      int height = 0;
      if (isRawImage(bytes)) {
        try {
          final dims = await AxEngine.rawDimensions(bytes);
          width = dims.width;
          height = dims.height;
        } catch (e, st) {
          axLog(
            LogDomain.engine,
            'rawDimensions failed: $e',
            error: e.toString(),
            stack: st.toString(),
          );
          width = 0;
          height = 0;
        }
      } else {
        try {
          final dims = await AxEngine.jpegDimensions(bytes);
          width = dims.width;
          height = dims.height;
        } catch (e) {
          axLog(
            LogDomain.engine,
            'jpegDimensions failed, falling back to ImageDescriptor: $e',
          );
          final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
          final descriptor = await ui.ImageDescriptor.encoded(buffer);
          width = descriptor.width;
          height = descriptor.height;
          descriptor.dispose();
          buffer.dispose();
        }
      }
      if (_disposed || !mounted) return;
      if (width > _fullW || height > _fullH) {
        setState(() {
          _roiBytes = bytes;
          _fullW = width;
          _fullH = height;
          _tileGrid = TileGrid(
            imageWidth: _fullW,
            imageHeight: _fullH,
            tileSize: _tileSize,
          );
        });
        _scheduleRoi();
      }
    } catch (e, st) {
      axLog(
        LogDomain.engine,
        'setFullResBytes header parse failed: $e',
        error: e.toString(),
        stack: st.toString(),
      );
      // Header parse failed or non-standard format; keep existing proxy ROI.
    }
  }

  Future<void> _load() async {
    try {
      // Shared, warm-on-startup program (#72): awaiting the provider skips
      // the first-open compile the splash already paid for.
      final program = await ref.read(lutProgramProvider.future);
      final jpeg =
          widget.imageBytes ??
          await AxEngine.syntheticJpeg(width: 1024, height: 1024);
      // Original frame dims for the ROI overlay (#55): header-only for both
      // JPEG and RAW (RAW tiles decode via `decodeRawRoi`).
      _roiBytes = jpeg;
      if (isRawImage(jpeg)) {
        try {
          final dims = await AxEngine.rawDimensions(jpeg);
          _fullW = dims.width;
          _fullH = dims.height;
          _tileGrid = TileGrid(
            imageWidth: _fullW,
            imageHeight: _fullH,
            tileSize: _tileSize,
          );
        } catch (e) {
          axLog(
            LogDomain.engine,
            'RAW dimensions header read failed (falling back to decoded dims): $e',
            level: LogLevel.warning,
          );
          _fullW = 0;
          _fullH = 0;
          _tileGrid = null;
        }
      } else {
        try {
          final dims = await AxEngine.jpegDimensions(jpeg);
          _fullW = dims.width;
          _fullH = dims.height;
          _tileGrid = TileGrid(
            imageWidth: _fullW,
            imageHeight: _fullH,
            tileSize: _tileSize,
          );
        } catch (e) {
          axLog(
            LogDomain.engine,
            'JPEG dimensions load failed, falling back to descriptor: $e',
          );
          try {
            final buffer = await ui.ImmutableBuffer.fromUint8List(jpeg);
            final descriptor = await ui.ImageDescriptor.encoded(buffer);
            _fullW = descriptor.width;
            _fullH = descriptor.height;
            descriptor.dispose();
            buffer.dispose();
          } catch (e) {
            axLog(LogDomain.engine, 'ImageDescriptor fallback failed: $e');
            _fullW = 0;
            _fullH = 0;
          }
          if (_fullW > 0 && _fullH > 0) {
            _tileGrid = TileGrid(
              imageWidth: _fullW,
              imageHeight: _fullH,
              tileSize: _tileSize,
            );
          } else {
            _tileGrid = null;
          }
        }
      }
      // Phase 2: For RAW files, show embedded JPEG preview immediately while
      // full linear demosaic runs in the background.
      final rawInput = isRawImage(jpeg);
      Uint8List? embeddedPreview;
      if (rawInput) {
        try {
          embeddedPreview = await AxEngine.extractRawEmbeddedPreview(jpeg);
        } catch (e) {
          axLog(LogDomain.engine, 'Embedded RAW preview extraction failed: $e');
        }
      }

      final (ui.Image, Uint8List, int, int) proxy;
      final bool usingEmbeddedFastPath =
          rawInput && embeddedPreview != null && embeddedPreview.isNotEmpty;
      if (usingEmbeddedFastPath) {
        proxy = await _decode(embeddedPreview, maxDim: _maxPreviewDim);
      } else {
        proxy = await _decode(jpeg, maxDim: _maxPreviewDim);
      }
      if (!mounted) {
        proxy.$1.dispose();
        return;
      }
      if (_fullW == 0 && proxy.$3 > 0) {
        _fullW = proxy.$3;
        _fullH = proxy.$4;
        _tileGrid = TileGrid(
          imageWidth: _fullW,
          imageHeight: _fullH,
          tileSize: _tileSize,
        );
      }
      _program = program;
      _shader = program.fragmentShader();
      _source = proxy.$1;
      // Upload once into the Rust-resident store (#37 spike A); the pixels
      // never need to come back — every bake addresses the handle.
      _embeddedDepthAssetId = null;
      int handle;
      int? fastHandle;
      if (rawInput && !usingEmbeddedFastPath && proxy.$2.isNotEmpty) {
        handle = await AxEngine.previewOpen(
          rgba: proxy.$2,
          width: proxy.$1.width,
          height: proxy.$1.height,
        );
        try {
          final halfMaxDim = _maxPreviewDim ~/ 2;
          if (math.max(proxy.$1.width, proxy.$1.height) > halfMaxDim) {
            final downscaled = await AxEngine.downscale(
              proxy.$2,
              width: proxy.$1.width,
              height: proxy.$1.height,
              maxDim: halfMaxDim,
            );
            fastHandle = await AxEngine.previewOpen(
              rgba: downscaled.rgba,
              width: downscaled.width,
              height: downscaled.height,
            );
          }
        } catch (e) {
          axLog(LogDomain.engine, 'Fast proxy downscale failed: $e');
          fastHandle = null;
        }
      } else {
        final previewBytes = usingEmbeddedFastPath ? embeddedPreview : jpeg;
        try {
          handle = await AxEngine.previewOpenJpeg(
            jpegBytes: previewBytes,
            maxDim: _maxPreviewDim,
          );
          try {
            fastHandle = await AxEngine.previewOpenJpeg(
              jpegBytes: previewBytes,
              maxDim: _maxPreviewDim ~/ 2,
            );
          } catch (e) {
            axLog(LogDomain.engine, 'Fast proxy previewOpenJpeg failed: $e');
            fastHandle = null;
          }
        } catch (e) {
          // Universal media fallback: for PNG, WebP, HEIC/AVIF, GIF, BMP, or
          // any container Flutter's native codec already decoded into `proxy.$1`,
          // upload the RGBA pixels directly so any image opens in the editor.
          axLog(
            LogDomain.engine,
            'previewOpenJpeg fallback to decoded RGBA (${proxy.$3}x${proxy.$4}): $e',
          );
          final byteData = await proxy.$1.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          if (byteData == null) rethrow;
          final rgba = byteData.buffer.asUint8List();
          handle = await AxEngine.previewOpen(
            rgba: rgba,
            width: proxy.$3,
            height: proxy.$4,
          );
          try {
            final halfMaxDim = _maxPreviewDim ~/ 2;
            if (math.max(proxy.$3, proxy.$4) > halfMaxDim) {
              final downscaled = await AxEngine.downscale(
                rgba,
                width: proxy.$3,
                height: proxy.$4,
                maxDim: halfMaxDim,
              );
              fastHandle = await AxEngine.previewOpen(
                rgba: downscaled.rgba,
                width: downscaled.width,
                height: downscaled.height,
              );
            }
          } catch (fe) {
            axLog(LogDomain.engine, 'Fast proxy RGBA downscale failed: $fe');
            fastHandle = null;
          }
        }
      }
      if (!mounted) {
        unawaited(AxEngine.previewClose(handle));
        if (fastHandle != null) unawaited(AxEngine.previewClose(fastHandle));
        return;
      }
      _previewHandle = handle;
      _fastProxyHandle = fastHandle;
      // Spike B: prefer zero-copy texture delivery when the platform supports
      // it (Android SurfaceProducer, iOS CVPixelBuffer). Any failure leaves
      // `_textureId` null and we keep the spike-A return-frame path.
      await _tryBindTexture(handle, proxy.$3, proxy.$4);
      _useTexture = _computeUseTexture();
      _needsReset = true;
      await _rebake(
        _renderRecipe(ref.read(recipeControllerProvider).recipe),
        baseChanged: true,
        gradeChanged: true,
        forceFullRes: true,
      );
      if (mounted && (_baseImage != null || _useTexture)) setState(() {});
      if (usingEmbeddedFastPath) {
        unawaited(
          _upgradeRawLinearPreview(
            jpeg,
            expectedHandle: handle,
            expectedFastHandle: fastHandle,
          ),
        );
      }
      if (ref.read(recipeControllerProvider).recipe.blurEnabled) {
        unawaited(_ensureEmbeddedDepth());
      }
    } catch (e, st) {
      axLog(
        LogDomain.engine,
        '_load failed: $e',
        error: e.toString(),
        stack: st.toString(),
      );
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Registers a platform texture and binds it to the resident [handle] so
  /// Rust writes graded frames straight into it (zero-copy).
  ///
  /// Any failure — no plugin, native alloc error, or a buffer whose rows are
  /// padded past the frame — leaves `null` here and the viewport keeps the
  /// spike-A return-frame + shader path. The historical "stretched image"
  /// regression came from the NDK buffer-layout FFI bug (fixed in `6a61d9de`)
  /// and from non-identity geometry writing a smaller frame into the proxy
  /// buffer; geometry is gated in [useTextureDelivery], and the write path
  /// copies row-by-row through the buffer's actual stride.
  Future<void> _tryBindTexture(int handle, int width, int height) async {
    if (!ref.read(zeroCopyTextureProvider)) return;
    final tex = await PreviewTextureChannel.create(
      width: width,
      height: height,
    );
    if (tex == null) return;
    final bound = await PreviewTextureChannel.bind(
      textureId: tex,
      handle: handle,
    );
    if (!mounted || !bound) {
      unawaited(PreviewTextureChannel.dispose(tex));
      return;
    }
    _textureId = tex;
    _textureW = width;
    _textureH = height;
  }

  /// Texture delivery is used only when a texture is bound, zeroCopy is enabled,
  /// no imported LUT is active (imported atlases are applied by `lut.frag`, not Rust),
  /// no compare/peek crossfade is running — those fades are drawn by `lut.frag`
  /// (`blend`/`maskBlend`), which the Rust texture path doesn't carry — no
  /// high-zoom tiles are overlaying the proxy, and recipe geometry is
  /// identity. The geometry gate is required because HardwareBuffer-backed
  /// `SurfaceProducer`s ignore `setBuffersGeometry`, so a cropped/rotated
  /// frame written into the proxy buffer would be stretched to the wrong
  /// aspect by Flutter (see `useTextureDelivery`).
  bool _computeUseTexture() {
    if (!ref.read(zeroCopyTextureProvider)) return false;
    final recipe = ref.read(recipeControllerProvider).recipe;
    return useTextureDelivery(
      textureId: _textureId,
      hasImportedLut: ref.read(importedLutProvider) != null,
      gestureActive: _gestureActive,
      roiActive: _tilesActive,
      geometryActive: roiBlockedByGeometry(recipe),
    );
  }

  /// Compare (issue #28) + mask-peek (issue #27) crossfades are active (or
  /// animating towards/away from rest) — delivery must stay on the shader path
  /// for the whole gesture, and flip back to zero-copy once it settles.
  bool get _gestureActive =>
      _comparing ||
      _compare.status != AnimationStatus.dismissed ||
      _maskPeek.status != AnimationStatus.dismissed ||
      ref.read(zoneMaskProvider).isTargeting;

  void _onDeliveryGestureSettled(AnimationStatus _) =>
      _scheduleBake(_renderRecipe(ref.read(recipeControllerProvider).recipe));

  /// Debounced (#16): re-plans the high-zoom tiles after the viewport settles
  /// (pan/zoom end) or a spatial/mask recipe change the tiles must re-bake.
  void _scheduleRoi() {
    if (_roiBytes == null || _source == null) return;
    _roiDebounce?.cancel();
    _roiDebounce = Timer(const Duration(milliseconds: 16), _runRoi);
  }

  /// Fetches (native region decode), bakes and caches the level-0 tiles whose
  /// world rect intersects the visible region — or tears the overlay down when
  /// the plan goes inactive. Every await is token-guarded so a newer gesture
  /// wins over stale work; the LRU disposes evicted images.
  ///
  /// Tiles are level-0 only: the proxy already covers every zoom below the
  /// ROI gate (`scale * fitted.width >= proxyW`), so a coarser level would
  /// duplicate what the proxy already shows. Geometry is gated to identity by
  /// the same check the band path used, so each tile bakes with the proxy's
  /// spec plus a full halo on all four sides.
  Future<void> _runRoi() async {
    if (!mounted) return;
    final bytes = _roiBytes;
    final proxy = _source;
    if (bytes == null || proxy == null) return;
    final fitted = _lastFitted;
    final bounds = _lastBounds;
    if (fitted == Size.zero || bounds == Size.zero) return;
    final recipe = _renderRecipe(ref.read(recipeControllerProvider).recipe);

    final plan = planRoiOverlay(
      imageW: _fullW,
      imageH: _fullH,
      proxyW: proxy.width,
      fitted: fitted,
      scale: _scale,
      offset: _offset,
      viewport: bounds,
      devicePixelRatio: _devicePixelRatio,
      geometryActive: roiBlockedByWarp(recipe),
      roiSupported: _fullW > 0 && _fullH > 0,
      crop: recipe.crop,
    );
    if (plan == null) {
      if (!_tilesActive && _tiles.length == 0) return;
      ++_roiToken; // invalidate in-flight fetches/bakes
      setState(() {
        _tiles.clear();
        _tileBaseKey = null;
        _tilesActive = false;
      });
      _scheduleBake(recipe); // idle → zero-copy may resume
      return;
    }

    final grid = _tileGrid;
    if (grid == null || fitted.width <= 0 || fitted.height <= 0) return;
    final crop = recipe.crop;
    final cropL = crop.length >= 4 ? crop[0] : 0.0;
    final cropT = crop.length >= 4 ? crop[1] : 0.0;
    final cropR = crop.length >= 4 ? crop[2] : 1.0;
    final cropB = crop.length >= 4 ? crop[3] : 1.0;
    final cropW = (cropR - cropL).clamp(0.0001, 1.0);
    final cropH = (cropB - cropT).clamp(0.0001, 1.0);

    final imageCropX = cropL * _fullW;
    final imageCropY = cropT * _fullH;
    final imageCropW = cropW * _fullW;
    final imageCropH = cropH * _fullH;

    final scaleToImageX = imageCropW / fitted.width;
    final scaleToImageY = imageCropH / fitted.height;
    final imagePixelRect = Rect.fromLTWH(
      imageCropX + plan.dstRect.left * scaleToImageX,
      imageCropY + plan.dstRect.top * scaleToImageY,
      plan.dstRect.width * scaleToImageX,
      plan.dstRect.height * scaleToImageY,
    );
    final visible = grid.visibleTiles(imagePixelRect);

    final baseKey = _baseKey(recipe);
    final spatialChanged = _tileBaseKey != baseKey;
    final needed = [
      for (final t in visible)
        if (spatialChanged || !_tiles.containsKey(t.coord)) t.coord,
    ];
    if (needed.isEmpty) {
      if (!_tilesActive && _tiles.length > 0) {
        setState(() => _tilesActive = true);
        _scheduleBake(recipe);
      }
      return;
    }

    final token = ++_roiToken;
    // Geometry is gated to identity above, so tiles bake with the same spec
    // as the proxy; the halo gives the spatial chain true context on all
    // four sides. One halo fetch covers the whole visible set.
    final spec = _baseSpec(recipe);
    final halo = await AxEngine.roiHalo(
      spec: spec,
      fullWidth: _fullW,
      fullHeight: _fullH,
    );
    if (!mounted || token != _roiToken) return;
    final baked = <TileCoord, ui.Image>{};
    for (final coord in needed) {
      if (!mounted || token != _roiToken) break;
      final tile = await _fetchTile(grid, coord, halo, spec, recipe);
      if (!mounted || token != _roiToken) {
        tile?.dispose();
        break;
      }
      if (tile != null) baked[coord] = tile;
    }
    if (!mounted || token != _roiToken) {
      for (final img in baked.values) {
        img.dispose();
      }
      return;
    }
    setState(() {
      if (spatialChanged) _tiles.clear();
      for (final e in baked.entries) {
        _tiles.put(e.key, e.value);
      }
      _tilesActive = _tiles.length > 0;
      _tileBaseKey = baseKey;
    });
    _scheduleBake(recipe); // texture delivery must yield to the overlay pass
  }

  /// Decodes the halo-expanded rect around tile [coord] from the original
  /// frame, bakes it through the spatial+mask chain, and returns the cropped
  /// tile image — or null when the decode/bake fails.
  Future<ui.Image?> _fetchTile(
    TileGrid grid,
    TileCoord coord,
    int halo,
    PreviewBaseSpec spec,
    EditRecipe recipe,
  ) async {
    final bytes = _roiBytes;
    if (bytes == null) return null;
    final rect = grid.tileRect(coord.col, coord.row);
    final x0 = rect.left.toInt();
    final y0 = rect.top.toInt();
    final tw = rect.width.toInt();
    final th = rect.height.toInt();
    final decode = tileDecodeRect(
      rect,
      imageW: _fullW,
      imageH: _fullH,
      halo: halo,
    );
    final dx = decode.left.toInt();
    final dy = decode.top.toInt();
    final dw = decode.width.toInt();
    final dh = decode.height.toInt();
    final src = await _roiDecoder.decodeRect(
      bytes: bytes,
      imageW: _fullW,
      imageH: _fullH,
      x: dx,
      y: dy,
      width: dw,
      height: dh,
    );
    if (src == null) return null;
    final baked = await AxEngine.bakeRoiRect(
      src.rgba,
      decodeX: dx,
      decodeY: dy,
      decodeW: dw,
      decodeH: dh,
      outX: x0,
      outY: y0,
      outW: tw,
      outH: th,
      fullWidth: _fullW,
      fullHeight: _fullH,
      spec: spec,
      layers: recipe.layers,
      maskGroups: recipe.maskGroups,
    );
    return _imageFrom(baked.rgba, baked.width, baked.height);
  }

  /// Decodes [bytes] to RGBA in a **single** pass, capping the long side at
  /// [maxDim]. Reads the header via [ui.ImageDescriptor] (no pixel decode) so
  /// the one scaled decode is sized correctly — never decodes full-res then
  /// shrinks.
  Future<(ui.Image, Uint8List, int, int)> _decode(
    Uint8List bytes, {
    int? maxDim,
  }) async {
    // RAW/DNG can't go through Flutter's codec; the Rust engine (ADR 0005)
    // demosaics + applies the camera matrix, then we downscale to the proxy.
    if (isRawImage(bytes)) {
      try {
        return await _decodeRaw(bytes, maxDim: maxDim);
      } catch (e) {
        axLog(LogDomain.engine, 'Rust raw decode fallback in _decode: $e');
        // Fall back to standard codec if Rust raw decode failed
      }
    }

    try {
      // Wide-gamut (P3) detection: if the JPEG is Display-P3 encoded, decode
      // with Rust and convert to sRGB so the preview shader sees correct colors.
      final cs = await AxEngine.detectColorspace(bytes);
      if (cs == 2) {
        final decoded = await AxEngine.decodeJpegRgba(bytes);
        final srgb = await AxEngine.p3ToSrgb(
          decoded.rgba,
          width: decoded.width,
          height: decoded.height,
        );
        final image = await _imageFrom(srgb, decoded.width, decoded.height);
        return (image, Uint8List(0), image.width, image.height);
      }

      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      final orientation = readExifOrientation(bytes);
      final target = computeDecodeTarget(
        rawWidth: descriptor.width,
        rawHeight: descriptor.height,
        orientation: orientation,
        maxDim: maxDim,
      );
      final codec = await ui.instantiateImageCodecFromBuffer(
        buffer,
        targetWidth: target.targetWidth,
        targetHeight: target.targetHeight,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      descriptor.dispose();
      final image = frame.image;

      // Zero-copy: Rust already owns the source JPEG via previewOpenJpeg
      // (called from _load). Dart never calls image.toByteData(), avoiding
      // the synchronous GPU readback stall and 6 MB VRAM→RAM copy. The
      // shader path handles color space; P3→sRGB is applied at export time.
      return (image, Uint8List(0), image.width, image.height);
    } catch (e) {
      axLog(
        LogDomain.engine,
        'Standard codec failed, retrying Rust raw decoder: $e',
      );
      // If standard codec fails (e.g. uncommon raw or tiff variant), try Rust raw decoder
      return await _decodeRaw(bytes, maxDim: maxDim);
    }
  }

  /// RAW/DNG branch of [_decode]: demosaics in scene-linear float via
  /// `decodeRawLinear`, downscales in linear space to the proxy size, and
  /// converts to sRGB RGBA8 for display (avoiding a duplicate RGBA8 decode).
  Future<(ui.Image, Uint8List, int, int)> _decodeRaw(
    Uint8List bytes, {
    int? maxDim,
  }) async {
    if (_useLinearPipeline) {
      try {
        var linear = await AxEngine.decodeRawLinear(bytes);
        if (maxDim != null && math.max(linear.width, linear.height) > maxDim) {
          linear = await AxEngine.downscaleLinearRgba(
            linear.data,
            width: linear.width,
            height: linear.height,
            maxDim: maxDim,
          );
        }
        _linearProxy = linear.data;
        final rgba = await AxEngine.linearRgbaToSrgbRgba8(linear.data);
        final image = await _imageFrom(rgba, linear.width, linear.height);
        return (image, rgba, linear.width, linear.height);
      } catch (e) {
        axLog(
          LogDomain.engine,
          'Linear RAW decode fallback: $e',
          level: LogLevel.warning,
        );
      }
    }
    final decoded = await AxEngine.decodeRawRgba(bytes);
    var w = decoded.width;
    var h = decoded.height;
    var rgba = decoded.rgba;
    if (maxDim != null && math.max(w, h) > maxDim) {
      final d = await AxEngine.downscale(
        rgba,
        width: w,
        height: h,
        maxDim: maxDim,
      );
      rgba = d.rgba;
      w = d.width;
      h = d.height;
    }
    final image = await _imageFrom(rgba, w, h);
    return (image, rgba, w, h);
  }

  /// Background upgrade from fast embedded RAW preview to full linear demosaic.
  Future<void> _upgradeRawLinearPreview(
    Uint8List rawBytes, {
    required int expectedHandle,
    required int? expectedFastHandle,
  }) async {
    try {
      final decoded = await _decodeRaw(rawBytes, maxDim: _maxPreviewDim);
      if (!mounted || _disposed || _previewHandle != expectedHandle) {
        decoded.$1.dispose();
        return;
      }
      final newHandle = await AxEngine.previewOpen(
        rgba: decoded.$2,
        width: decoded.$3,
        height: decoded.$4,
      );
      int? newFastHandle;
      try {
        final halfMaxDim = _maxPreviewDim ~/ 2;
        if (math.max(decoded.$3, decoded.$4) > halfMaxDim) {
          final downscaled = await AxEngine.downscale(
            decoded.$2,
            width: decoded.$3,
            height: decoded.$4,
            maxDim: halfMaxDim,
          );
          newFastHandle = await AxEngine.previewOpen(
            rgba: downscaled.rgba,
            width: downscaled.width,
            height: downscaled.height,
          );
        }
      } catch (e) {
        axLog(LogDomain.engine, 'Linear RAW fast proxy downscale failed: $e');
      }
      if (!mounted || _disposed || _previewHandle != expectedHandle) {
        decoded.$1.dispose();
        unawaited(AxEngine.previewClose(newHandle));
        if (newFastHandle != null) {
          unawaited(AxEngine.previewClose(newFastHandle));
        }
        return;
      }
      final oldSource = _source;
      _source = decoded.$1;
      _previewHandle = newHandle;
      _fastProxyHandle = newFastHandle;
      oldSource?.dispose();
      unawaited(AxEngine.previewClose(expectedHandle));
      if (expectedFastHandle != null) {
        unawaited(AxEngine.previewClose(expectedFastHandle));
      }
      await _tryBindTexture(newHandle, decoded.$3, decoded.$4);
      _useTexture = _computeUseTexture();
      await _rebake(
        _renderRecipe(ref.read(recipeControllerProvider).recipe),
        baseChanged: true,
        gradeChanged: true,
        forceFullRes: true,
      );
      if (mounted) setState(() {});
    } catch (e) {
      axLog(
        LogDomain.engine,
        'Background linear RAW upgrade failed, keeping embedded preview: $e',
        level: LogLevel.warning,
      );
    }
  }

  Future<ui.Image> _imageFrom(Uint8List rgba, int w, int h) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      w,
      h,
      ui.PixelFormat.rgba8888,
      completer.complete,
      rowBytes: w * 4,
    );
    return completer.future;
  }

  // --- change detection -----------------------------------------------------

  /// Straighten/perspective/skew are GPU-warped during editing (issue #36),
  /// so they are excluded here — a slider tick must not re-run `applyGeometry`.
  /// Export bakes the full GeometrySpec independently.
  int _baseKey(EditRecipe r) => baseKeyOf(r);

  int _gradeKey(EditRecipe r) => gradeKeyOf(r);

  /// The recipe as it should be **rendered**: muted parameters neutralised
  /// (tap-to-mute, issue #31). The stored recipe keeps its values.
  EditRecipe _renderRecipe(EditRecipe recipe) =>
      withMuted(recipe, ref.read(mutedParametersProvider));

  /// Loads the original asset's embedded GDepth once per preview handle. The
  /// preview bytes are media-store thumbnails and usually lack the XMP block.
  Future<void> _ensureEmbeddedDepth() async {
    final handle = _previewHandle;
    final asset = ref.read(currentEditingAssetProvider);
    if (handle == null || asset == null) return;
    if (_embeddedDepthAssetId == asset.id) return;
    if (!ref.read(recipeControllerProvider).recipe.blurEnabled) return;
    _embeddedDepthAssetId = asset.id;
    try {
      final original = await ref
          .read(gallerySourceProvider)
          .loadImage(asset.id);
      if (original.isEmpty) return;
      final depth = await AxEngine.extractEmbeddedDepth(original);
      if (depth == null) {
        ref
            .read(lensBlurControllerProvider.notifier)
            .setStatusMessage('Synthetic Depth (no embedded map)');
        return;
      }
      ref
          .read(lensBlurControllerProvider.notifier)
          .setStatusMessage('Embedded GDepth Active');
      await AxEngine.previewSetEmbeddedDepth(
        handle,
        depth.depth,
        width: depth.width,
        height: depth.height,
      );
      if (_fastProxyHandle != null) {
        await AxEngine.previewSetEmbeddedDepth(
          _fastProxyHandle!,
          depth.depth,
          width: depth.width,
          height: depth.height,
        );
      }
      if (!mounted || handle != _previewHandle) return;
      _lastBaseKey = null;
      _scheduleBake(ref.read(recipeControllerProvider).recipe);
    } catch (e, st) {
      axLog(
        LogDomain.engine,
        'Embedded depth extraction failed: $e',
        error: e.toString(),
        stack: st.toString(),
      );
      _embeddedDepthAssetId = null;
      ref
          .read(lensBlurControllerProvider.notifier)
          .setStatusMessage('Synthetic Depth (extraction error)');
    }
  }

  bool get _isScrubbing =>
      ref.read(editActivityProvider) ||
      _editing ||
      (_settleDebounce?.isActive ?? false);

  void _scheduleBake(EditRecipe recipe, {bool forceFullRes = false}) {
    if (_program == null || _previewHandle == null) return;
    recipe = _renderRecipe(recipe);
    final imported = ref.read(importedLutProvider)?.hashCode ?? 0;
    // Switch delivery path when texture availability changes (e.g. an imported
    // LUT is selected, or a failed write dropped us to the shader path). Force
    // a full rebuild across the seam so neither path renders a stale frame.
    final useTexture = _computeUseTexture();
    final modeChanged = useTexture != _useTexture;
    _useTexture = useTexture;
    final currentBaseKey = _baseKey(recipe);
    final baseChanged =
        modeChanged ||
        forceFullRes ||
        currentBaseKey != _lastBaseKey ||
        (_isBaseProxy && currentBaseKey != _lastProxyBaseKey);
    final targetLutSize =
        (!forceFullRes && (_isScrubbing || ref.read(editActivityProvider)))
        ? _scrubLutSize
        : _previewLutSize;
    final gradeChanged =
        modeChanged ||
        _gradeKey(recipe) != _lastGradeKey ||
        imported != _importedKey ||
        _activeLutSize != targetLutSize;
    if (!baseChanged && !gradeChanged) return;

    if ((baseChanged || _activeLutSize != _previewLutSize) && !forceFullRes) {
      _settleDebounce?.cancel();
      _settleDebounce = Timer(const Duration(milliseconds: 80), () {
        if (!_disposed && mounted) {
          _settleFullRes();
        }
      });
    }

    if (_baking) {
      _pendingRecipe = recipe;
      _pendingBaseChanged |= baseChanged;
      _pendingGradeChanged |= gradeChanged;
      _pendingForceFullRes |= forceFullRes;
      return;
    }

    if (!baseChanged && gradeChanged) {
      // Color grading changes (exposure, contrast, highlights, shadows, curves,
      // HSL, color wheels, etc.) are executed purely via GPU 3D LUT shader (<0.5ms).
      // Zero debounce timer: update immediately for silky 60-120fps live scrubbing.
      _rebake(
        recipe,
        baseChanged: false,
        gradeChanged: true,
        forceFullRes: forceFullRes,
      );
      return;
    }

    // Execute immediately on the leading edge; any ticks arriving while
    // `_baking` is true are coalesced into `_pendingRecipe` and flushed in
    // `finally` with zero extra timer delay.
    _debounce?.cancel();
    _rebake(
      recipe,
      baseChanged: baseChanged,
      gradeChanged: gradeChanged,
      forceFullRes: forceFullRes,
    );
  }

  /// Bakes the [recipe] into `_snapshotImage` for A/B compare.
  /// Uses the same bake pipeline as the main recipe but stores the result
  /// separately so it can serve as the compare "before" image.
  void _scheduleSnapshotBake(EditRecipe recipe) {
    if (_program == null || _previewHandle == null) return;
    if (_baking) {
      // Defer: will be picked up after the current bake settles.
      _pendingSnapshotRecipe = recipe;
      return;
    }
    _rebakeSnapshot(recipe);
  }

  Future<void> _rebakeSnapshot(EditRecipe recipe) async {
    if (_program == null || _previewHandle == null) return;
    _baking = true;
    final token = ++_bakeToken;
    try {
      await AxEngine.syncDoubleExposure(_previewHandle!, recipe.doubleExposure);
      final baked = await AxEngine.previewBase(
        _previewHandle!,
        spec: _baseSpec(recipe),
        layers: recipe.layers,
        maskGroups: recipe.maskGroups,
        retouchPatches: recipe.retouchPatches,
      );
      if (!mounted || _disposed || token != _bakeToken) return;
      final image = await _imageFrom(baked.rgba, baked.width, baked.height);
      if (!mounted || _disposed) {
        image.dispose();
        return;
      }
      _snapshotImage?.dispose();
      _snapshotImage = image;
      setState(() {});
    } catch (e) {
      axLog(LogDomain.engine, 'Snapshot bake failure (non-fatal): $e');
      // Snapshot bake failure is non-fatal: compare falls back to original.
    } finally {
      _baking = false;
      if (_pendingSnapshotRecipe != null) {
        final pending = _pendingSnapshotRecipe!;
        _pendingSnapshotRecipe = null;
        _scheduleSnapshotBake(pending);
      }
    }
  }

  bool _isDraftBlur = false;

  void _settleFullRes() {
    if (_disposed || !mounted || _program == null || _previewHandle == null) {
      return;
    }
    final recipe = _renderRecipe(ref.read(recipeControllerProvider).recipe);
    if (_isBaseProxy ||
        _lastBaseKey != _baseKey(recipe) ||
        _activeLutSize != _previewLutSize ||
        _isDraftBlur) {
      _scheduleBake(recipe, forceFullRes: true);
    }
  }

  Future<void> _rebake(
    EditRecipe recipe, {
    required bool baseChanged,
    required bool gradeChanged,
    bool forceFullRes = false,
  }) async {
    if (_program == null || _previewHandle == null) return;
    _baking = true;
    final token = ++_bakeToken;
    try {
      _setBusy(true);
      if (_useTexture) {
        // Zero-copy: Rust bakes base + grade and writes the bound texture; no
        // pixels cross the bridge. Histogram still reads Rust's cached base.
        await _rebuildTexture(
          recipe,
          token,
          baseChanged: baseChanged,
          gradeChanged: gradeChanged,
          forceFullRes: forceFullRes,
        );
      } else {
        if (baseChanged && gradeChanged) {
          await Future.wait([
            _rebuildBase(recipe, token, forceFullRes: forceFullRes),
            _rebuildLut(recipe, token, forceFullRes: forceFullRes),
          ]);
        } else if (baseChanged) {
          await _rebuildBase(recipe, token, forceFullRes: forceFullRes);
        } else if (gradeChanged) {
          await _rebuildLut(recipe, token, forceFullRes: forceFullRes);
        }
      }
      if (token != _bakeToken) return;
      _scheduleHistogram(recipe, token);
    } finally {
      _baking = false;
      if (token == _bakeToken && _pendingRecipe == null) _setBusy(false);
      if (_pendingRecipe != null && mounted && !_disposed) {
        final nextRecipe = _pendingRecipe!;
        final nextBase = _pendingBaseChanged;
        final nextGrade = _pendingGradeChanged;
        final nextForce = _pendingForceFullRes;
        _pendingRecipe = null;
        _pendingBaseChanged = false;
        _pendingGradeChanged = false;
        _pendingForceFullRes = false;
        scheduleMicrotask(() {
          if (mounted && !_disposed) {
            _rebake(
              nextRecipe,
              baseChanged: nextBase,
              gradeChanged: nextGrade,
              forceFullRes: nextForce,
            );
          }
        });
      }
    }
  }

  /// Spike B: one Rust round trip (params in, size out) bakes base + grade
  /// straight into the platform texture. On any failure the texture is dropped
  /// and we rebuild through the return-frame path so the preview never stalls.
  PreviewBaseSpec _baseSpec(EditRecipe recipe, {bool forceFullRes = false}) {
    final isScrub =
        !forceFullRes && (_isScrubbing || ref.read(editActivityProvider));
    final sampleCount = isScrub
        ? 12
        : (recipe.blurSampleCount >= 36 ? recipe.blurSampleCount : 36);
    _isDraftBlur = isScrub && recipe.blurEnabled;
    return baseSpecFromRecipe(recipe.copyWith(blurSampleCount: sampleCount));
  }

  void _setBusy(bool value) {
    if (!_disposed) _busy.value = value;
  }

  Future<void> _rebuildBase(
    EditRecipe recipe,
    int token, {
    bool forceFullRes = false,
  }) async {
    final useFastProxy =
        !forceFullRes &&
        _fastProxyHandle != null &&
        recipe.blurEnabled &&
        _scale <= 1.05 &&
        (_isScrubbing || ref.read(editActivityProvider));
    final handle = useFastProxy ? _fastProxyHandle! : _previewHandle;
    if (handle == null) return;

    await AxEngine.syncDoubleExposure(handle, recipe.doubleExposure);
    final frame = await AxEngine.previewBase(
      handle,
      spec: _baseSpec(recipe, forceFullRes: forceFullRes),
      layers: recipe.layers,
      maskGroups: recipe.maskGroups,
      retouchPatches: recipe.retouchPatches,
    );
    final image = await _imageFrom(frame.rgba, frame.width, frame.height);
    if (!mounted || token != _bakeToken) {
      image.dispose();
      return;
    }
    setState(() {
      _baseImage?.dispose();
      _baseImage = image;
      _baseRgba = frame.rgba;
      _baseW = frame.width;
      _baseH = frame.height;
      _isBaseProxy = useFastProxy;
      if (useFastProxy) {
        _lastProxyBaseKey = _baseKey(recipe);
      } else {
        _lastBaseKey = _baseKey(recipe);
      }
    });
    _updatePixelSampler();
  }

  void _updatePixelSampler() {
    if (_disposed || !mounted) return;
    final rgba = _baseRgba;
    final w = _baseW;
    final h = _baseH;
    if (rgba == null || w <= 0 || h <= 0) {
      ref.read(pixelSamplerProvider.notifier).setSampler(null);
      ref.read(pixelRgbSamplerProvider.notifier).setSampler(null);
      return;
    }
    ref.read(pixelSamplerProvider.notifier).setSampler((double u, double v) {
      final x = (u * w).clamp(0, w - 1).toInt();
      final y = (v * h).clamp(0, h - 1).toInt();
      final i = (y * w + x) * 4;
      if (i + 2 >= rgba.length) return null;
      final r = rgba[i] / 255.0;
      final g = rgba[i + 1] / 255.0;
      final b = rgba[i + 2] / 255.0;
      return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    });
    ref.read(pixelRgbSamplerProvider.notifier).setSampler((double u, double v) {
      final x = (u * w).clamp(0, w - 1).toInt();
      final y = (v * h).clamp(0, h - 1).toInt();
      final i = (y * w + x) * 4;
      if (i + 2 >= rgba.length) return null;
      return <double>[rgba[i] / 255.0, rgba[i + 1] / 255.0, rgba[i + 2] / 255.0];
    });
  }

  Future<void> _rebuildLut(
    EditRecipe recipe,
    int token, {
    bool forceFullRes = false,
  }) async {
    // Spatial pass in baseImage already applied edge-preserving guided shadows and highlights;
    // zero them out for the 3D LUT fragment shader to prevent double-applying tone curves.
    final spec = GradeSpec.fromRecipe(
      recipe,
    ).copyWith(shadows: 0.0, highlights: 0.0);
    final imported = ref.read(importedLutProvider);
    final ui.Image lutImage;
    final int lutSize;
    if (imported != null) {
      lutImage = await lutAtlasToImage(imported);
      lutSize = imported.size;
    } else {
      final isScrubbing =
          !forceFullRes && (_isScrubbing || ref.read(editActivityProvider));
      final targetSize = isScrubbing ? _scrubLutSize : _previewLutSize;
      final data = await AxEngine.bakeLut3d(
        spec,
        size: targetSize,
        advanced: AdvancedSpec.fromRecipe(recipe),
      );
      if (token != _bakeToken) return;
      lutImage = await lutAtlasToImage(
        LutAtlas(size: data.size, rgba: data.rgba),
      );
      lutSize = data.size;
    }
    if (!mounted || token != _bakeToken) {
      lutImage.dispose();
      return;
    }
    setState(() {
      _lut?.dispose();
      _lut = lutImage;
      _activeLutSize = lutSize;
      _lastGradeKey = _gradeKey(recipe);
      _importedKey = imported?.hashCode ?? 0;
    });
  }

  /// The histogram is a non-interactive readout; recomputing it inside every
  /// 16ms scrub tick burns a Rust round trip per frame. Trailing-debounce it
  /// so it lands shortly after the recipe stops moving (and never later than
  /// ~one settle window after the last tick).
  void _scheduleHistogram(EditRecipe recipe, int token) {
    _histogramDebounce?.cancel();
    _histogramDebounce = Timer(const Duration(milliseconds: 280), () {
      if (_disposed || token != _bakeToken) return;
      _rebuildHistogram(recipe, token);
    });
  }

  Future<void> _rebuildHistogram(EditRecipe recipe, int token) async {
    final handle = _previewHandle;
    if (handle == null) return;
    // Binned from the Rust-resident cached base (#37 spike A) — zero pixels
    // cross the bridge, so scrubbing the grade no longer re-uploads the frame.
    final histogram = await AxEngine.previewHistogram(
      handle,
      sampleDim: 256,
      spec: GradeSpec.fromRecipe(
        recipe,
      ).copyWith(shadows: 0.0, highlights: 0.0),
    );
    if (token != _bakeToken) return;
    ref.read(histogramProvider.notifier).publish(histogram);
  }

  Future<void> _rebuildTexture(
    EditRecipe recipe,
    int token, {
    required bool baseChanged,
    required bool gradeChanged,
    bool forceFullRes = false,
  }) async {
    final handle = _previewHandle;
    if (handle == null) return;
    try {
      final size = await AxEngine.previewRender(
        handle,
        spec: _baseSpec(recipe, forceFullRes: forceFullRes),
        layers: recipe.layers,
        maskGroups: recipe.maskGroups,
        retouchPatches: recipe.retouchPatches,
        grade: GradeSpec.fromRecipe(
          recipe,
        ).copyWith(shadows: 0.0, highlights: 0.0),
        baseChanged: baseChanged,
      );
      if (!mounted || token != _bakeToken) return;
      // The write above just landed in the bound buffer. iOS never notices a
      // raw CVPixelBuffer mutation on its own — poke the registry so the
      // engine re-samples `copyPixelBuffer` on the next vsync (Android's
      // SurfaceProducer watches its own queue; the call is a no-op there).
      final textureId = _textureId;
      if (textureId != null) {
        if (size.width != _textureW || size.height != _textureH) {
          final resized = await PreviewTextureChannel.resize(
            textureId: textureId,
            width: size.width,
            height: size.height,
          );
          if (!mounted || token != _bakeToken) return;
          if (resized) {
            _textureW = size.width;
            _textureH = size.height;
          } else {
            // Surface dimensions differ from rendered frame; fall back to
            // shader path so the image is never stretched.
            _dropTexture();
            if (baseChanged) await _rebuildBase(recipe, token);
            if (gradeChanged) await _rebuildLut(recipe, token);
            return;
          }
        }
        unawaited(PreviewTextureChannel.frameAvailable(textureId));
      }
      setState(() {
        _baseW = size.width;
        _baseH = size.height;
        _lastBaseKey = _baseKey(recipe);
        _lastGradeKey = _gradeKey(recipe);
        _importedKey = 0;
        _baseRgba = null;
      });
    } catch (e) {
      axLog(
        LogDomain.engine,
        'Texture render failed, dropping to fallback: $e',
      );
      _dropTexture();
      if (baseChanged) await _rebuildBase(recipe, token);
      if (gradeChanged) await _rebuildLut(recipe, token);
    }
  }

  void _dropTexture() {
    final id = _textureId;
    _textureId = null;
    _textureW = 0;
    _textureH = 0;
    _useTexture = false;
    _baseRgba = null;
    if (!_disposed && mounted) {
      _updatePixelSampler();
    }
    if (id != null) unawaited(PreviewTextureChannel.dispose(id));
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _settleDebounce?.cancel();
    _histogramDebounce?.cancel();
    _compare.dispose();
    _maskPeek.dispose();
    _zebraTicker.dispose();
    _busy.dispose();
    _shader?.dispose();
    _source?.dispose();
    _baseImage?.dispose();
    _snapshotImage?.dispose();
    _lut?.dispose();
    _dropTexture(); // release the platform texture (#54)
    _roiDebounce?.cancel();
    _roiToken++; // invalidate any in-flight tile decode/bake
    _tiles.clear(); // disposes every cached tile image (onEvict)
    final handle = _previewHandle;
    if (handle != null) {
      unawaited(AxEngine.previewClose(handle));
    }
    final fastHandle = _fastProxyHandle;
    if (fastHandle != null) {
      unawaited(AxEngine.previewClose(fastHandle));
    }
    try {
      unawaited(AxEngine.clearRawDecodeCache());
    } catch (e) {
      axLog(LogDomain.engine, 'clearRawDecodeCache error on dispose: $e');
    }
    for (final sub in _subscriptions) {
      sub.close();
    }
    _subscriptions.clear();
    super.dispose();
  }

  /// Whether the user has requested reduced motion (accessibility setting).
  bool get _reduceMotion =>
      ui.PlatformDispatcher.instance.accessibilityFeatures.reduceMotion;

  @override
  Widget build(BuildContext context) {
    _devicePixelRatio =
        MediaQuery.maybeOf(context)?.devicePixelRatio ??
        View.of(context).devicePixelRatio;

    final program = _program;
    final shader = _shader;
    final baseImage = _baseImage;
    final uneditedSource = _source;
    final lut = _lut;
    final zeroCopy = _useTexture && _textureId != null;
    final effectiveUseTexture =
        zeroCopy &&
        (!_tilesActive && !ref.read(zoneMaskProvider).isTargeting ||
            lut == null);
    final needsPlaceholder = previewNeedsPlaceholder(
      failed: _failed,
      hasProgram: program != null,
      hasShader: shader != null,
      hasSource: baseImage != null || uneditedSource != null,
      hasLut: lut != null,
      useTexture: effectiveUseTexture,
    );
    if (needsPlaceholder) {
      return _placeholder();
    }
    // The gate above proved the shader-path inputs (it only passes texture
    // mode without a LUT); the `!`s feed definite-assignment analysis.
    final fragShader = shader!;
    // The shader grades the edited base image when available; falls back to
    // the unedited proxy. The compare "before" side uses the snapshot recipe
    // when snapshot A/B compare is active, otherwise the unedited source.
    final proxySource = baseImage ?? uneditedSource!;
    final snapshotCompareEnabled = ref.watch(snapshotCompareEnabledProvider);
    final activeRecipe = ref.watch(recipeControllerProvider).recipe;
    final useSnapshotCompare =
        snapshotCompareEnabled && _snapshotImage != null;
    final compareSource = useSnapshotCompare
        ? _snapshotImage!
        : uneditedSource!;

    final tat = ref.watch(tatModeProvider);
    final tatComponent = ref.watch(tatComponentProvider);
    // Warp params no longer schedule a CPU bake (issue #36), so rebuild the
    // Transform directly when they move.
    ref.watch(recipeControllerProvider.select(_selectGeometryTransform));
    // The texture frame carries its own (possibly cropped/rotated) dimensions;
    // fall back to the proxy source until the first render reports them.
    final content = zeroCopy && _baseW > 0 && _baseH > 0
        ? Size(_baseW.toDouble(), _baseH.toDouble())
        : Size(proxySource.width.toDouble(), proxySource.height.toDouble());

    // Register the 1:1 zoom listener during build (not inside LayoutBuilder,
    // which runs during layout and violates Riverpod's debugDoingBuild gate).
    ref.listen<bool>(zoom100Provider, (prev, next) {
      if (!mounted) return;
      final targetScale = next ? 2.5 : 1.0;
      final anchor = Offset(_lastBounds.width / 2, _lastBounds.height / 2);
      final scene = _toScene(anchor);
      final nextOffset = _clampOffset(
        anchor - scene * targetScale,
        targetScale,
        _lastFitted,
        _lastBounds,
      );
      setState(() {
        _scale = targetScale;
        _offset = nextOffset;
      });
      _publishTransform(
        CanvasTransform(fitted: _lastFitted, offset: nextOffset, scale: targetScale),
        immediate: true,
      );
      _scheduleRoi();
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = constraints.biggest;
        final fitted = fitContained(content, bounds);
        final boundsChanged = _lastBounds != bounds && _lastBounds != Size.zero;
        _lastFitted = fitted;
        _lastBounds = bounds;
        final blurEnabled = ref.watch(
          recipeControllerProvider.select((s) => s.recipe.blurEnabled),
        );
        final lensBlur = ref.watch(lensBlurControllerProvider);
        if (!_viewInitialized) {
          _viewInitialized = true;
          _needsReset = false;
          // Contain-fit is the baseline: the photo always fits inside the
          // canvas, so zoom only ever goes in.
          _minScale = 1.0;
          _resetView(fitted, bounds);
        } else if (_needsReset) {
          _needsReset = false;
          _minScale = 1.0;
          _resetView(fitted, bounds);
        } else if (_scale == 1.0 && boundsChanged) {
          _resetView(fitted, bounds);
        } else if (_scale > 1.0) {
          _offset = _clampOffset(_offset, _scale, fitted, bounds);
        }
        // Publish the view transform so overlays outside this widget (the
        // selective-editing nodes, issue #25) can map image ↔ screen.
        _publishTransform(
          CanvasTransform(fitted: fitted, offset: _offset, scale: _scale),
        );

        final wiper = ref.watch(wiperCompareProvider);
        final splitCompare = ref.watch(splitCompareProvider);
        final zoneMask = ref.watch(zoneMaskProvider);
        final exposureAssist = ref.watch(exposureAssistProvider);
        final softProof = ref.watch(softProofingProvider);

        if (exposureAssist.isActive &&
            exposureAssist.mode != ExposureAssistMode.falseColor) {
          if (!_reduceMotion && !_zebraTicker.isAnimating) {
            _zebraTicker.repeat();
          }
        } else if (_zebraTicker.isAnimating) {
          _zebraTicker.stop();
        }

        final effectiveZebraMode = exposureAssist.mode != ExposureAssistMode.off
            ? exposureAssist.mode
            : (exposureAssist.isActive
                ? ExposureAssistMode.zebras
                : ExposureAssistMode.off);
        final effectiveZebraHigh =
            (exposureAssist.mode != ExposureAssistMode.off ||
                    exposureAssist.showHighlightClipping)
                ? exposureAssist.zebraHigh
                : 2.0;
        final effectiveZebraLow =
            (exposureAssist.mode != ExposureAssistMode.off ||
                    exposureAssist.showShadowClipping)
                ? exposureAssist.zebraLow
                : -1.0;

        // The image content — optionally wrapped in a [Hero] so the gallery
        // thumbnail flies into the editor canvas on open.
        Widget imageContent(double width, double height) {
          final sized = SizedBox(
            width: width,
            height: height,
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: Listenable.merge([_compare, _maskPeek, _zebraTicker]),
                builder: (context, _) {
                  // High-zoom tiles (#16): the cached, baked level-0
                  // tiles, drawn over the proxy through the shader.
                  // World rect → fitted rect, same mapping as the
                  // proxy (image px → contain-fit content px).
                  final tiles = _tilesActive && _fullH > 0
                      ? _visibleTileImages(fitted)
                      : const <CanvasTile>[];
                  final (zLo, zHi) = zoneMask.isTargeting
                      ? zoneMask.lumaBounds
                      : (-1.0, -1.0);
                  final rubyPeeks = ref.watch(rubyPeeksEnabledProvider);
                  final effectiveMaskBlend = zoneMask.isTargeting
                      ? 1.0
                      : math.max(_maskPeek.value, rubyPeeks ? 0.85 : 0.0);
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      PreviewSurface(
                        // Issue #54 / Flaw 22: actually display the texture Rust is
                        // writing into; assist modes (zebras, wiper, split compare, soft proof)
                        // composite as overlays without dropping zero-copy texture.
                        textureId: effectiveUseTexture ? _textureId : null,
                        zebraActive: exposureAssist.isActive,
                        zebraMode: effectiveZebraMode,
                        zebraTime: _zebraTicker.value * 1.0,
                        zebraHigh: effectiveZebraHigh,
                        zebraLow: effectiveZebraLow,
                        wiperActive: wiper.isActive,
                        wiperPosition: wiper.position,
                        wiperOrientation: wiper.orientation,
                        splitCompareActive: splitCompare.isEnabled,
                        splitCompareOrientation: splitCompare.orientation,
                        softProofActive: softProof.enabled,
                        softProof: softProof,
                        zoneTargeting: zoneMask.isTargeting,
                        compareSource: compareSource,
                        fallback: (_) {
                          if (lut == null) {
                            return SizedBox.fromSize(
                              size: fitted,
                              child: RawImage(
                                image: proxySource,
                                fit: BoxFit.contain,
                              ),
                            );
                          }
                          return CustomPaint(
                            size: fitted,
                            painter: CanvasPainter(
                              shader: fragShader,
                              source: proxySource,
                              compareSource: compareSource,
                              // Only ever built when `!zeroCopy`, where the
                              // placeholder gate proved the LUT exists.
                              lut: lut,
                              lutSize: _activeLutSize.toDouble(),
                              dst: Offset.zero & fitted,
                              blend: _compare.value,
                              maskBlend: effectiveMaskBlend,
                              zoneLo: zLo,
                              zoneHi: zHi,
                              wiperActive: wiper.isActive,
                              wiperPosition: wiper.position,
                              wiperOrientation: wiper.orientation,
                              splitCompareActive: splitCompare.isEnabled,
                              splitCompareOrientation: splitCompare.orientation,
                              zebraMode: effectiveZebraMode,
                              time: _zebraTicker.value * 1.0,
                              zebraHigh: effectiveZebraHigh,
                              zebraLow: effectiveZebraLow,
                              softProof: softProof,
                              tiles: tiles,
                              compareRotation: useSnapshotCompare ? 0 : activeRecipe.rotation,
                              compareFlipH: useSnapshotCompare ? false : activeRecipe.flipH,
                              compareFlipV: useSnapshotCompare ? false : activeRecipe.flipV,
                              compareCrop: useSnapshotCompare ? fullCrop : activeRecipe.crop,
                            ),
                          );
                        },
                      ),
                      const Positioned.fill(
                        child: DepthVisualizerOverlay(),
                      ),
                    ],
                  );
                },
              ),
            ),
          );
          if (widget.heroTag == null) return sized;
          return Hero(tag: widget.heroTag!, child: sized);
        }

        return Stack(
          children: [
            Positioned.fill(
              child: MouseRegion(
                cursor: _scale > 1.02
                    ? SystemMouseCursors.grab
                    : (tat ? SystemMouseCursors.precise : SystemMouseCursors.basic),
                child: Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent) {
                      _onScrollZoom(event, fitted, bounds);
                    }
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onSecondaryTapDown: (d) =>
                        _showCanvasContextMenu(context, d.globalPosition),
                onTap: () {
                  if (!blurEnabled) {
                    widget.onTap?.call();
                  }
                },
                onTapUp: (d) {
                  if (blurEnabled) {
                    final originX =
                        (bounds.width - fitted.width) / 2 + _offset.dx;
                    final originY =
                        (bounds.height - fitted.height) / 2 + _offset.dy;
                    final nx =
                        ((d.localPosition.dx - originX) /
                                (fitted.width * _scale))
                            .clamp(0.0, 1.0);
                    final ny =
                        ((d.localPosition.dy - originY) /
                                (fitted.height * _scale))
                            .clamp(0.0, 1.0);
                    final blurNotifier =
                        ref.read(lensBlurControllerProvider.notifier);
                    final blurState = ref.read(lensBlurControllerProvider);
                    if (blurState.refineBrushMode != DepthRefineBrushMode.off) {
                      blurNotifier.paintRefineBrushAt(nx, ny);
                      ref
                          .read(recipeControllerProvider.notifier)
                          .commit(label: 'Refine Lens Blur');
                    } else if (blurState.pinSecondPersonMode) {
                      blurNotifier.pinSecondaryFocusPoint(nx, ny);
                    } else {
                      blurNotifier.setFocusPoint(nx, ny);
                    }
                  }
                },
                onScaleStart: (d) => _onScaleStart(d, fitted, tat),
                onScaleUpdate: (d) => _onScaleUpdate(d, fitted, bounds, tat),
                onScaleEnd: (_) => _onScaleEnd(),
                onDoubleTapDown: (d) => _lastDoubleTapPos = d.localPosition,
                onDoubleTap: () =>
                    _handleDoubleTap(_lastDoubleTapPos, fitted, bounds),
                onLongPressStart: (_) =>
                    ref.read(compareHoldProvider.notifier).hold(),
                onLongPressEnd: (_) =>
                    ref.read(compareHoldProvider.notifier).release(),
                onLongPressCancel: () =>
                    ref.read(compareHoldProvider.notifier).release(),
                child: ClipRect(
                  child: Transform(
                    alignment: Alignment.center,
                    transform: _computeLiveWarp(
                      ref.read(recipeControllerProvider).recipe,
                      content,
                    ),
                    child: Transform(
                      alignment: Alignment.topLeft,
                      transform: Matrix4.identity()
                        ..translateByDouble(_offset.dx, _offset.dy, 0, 1)
                        ..scaleByDouble(_scale, _scale, _scale, 1),
                      child: imageContent(fitted.width, fitted.height),
                    ),
                  ),
                ),
              ),
              ),
              ),
            ),
            if (tat && _tatBand != null)
              Positioned(
                top: 8,
                left: 8,
                child: IgnorePointer(
                  child: CanvasChip(
                    text:
                        'Target: ${_bandNames[_tatBand!]} · '
                        '${tatComponentLabels[tatComponent]}',
                  ),
                ),
              ),
            if (_comparing)
              const Positioned(
                top: 8,
                right: 8,
                child: IgnorePointer(child: CanvasBadge(text: 'BEFORE')),
              )
            else if (_scale > 1.02)
              Positioned(
                top: 8,
                right: 8,
                child: GestureDetector(
                  key: const Key('canvas-zoom-pill'),
                  onTap: () {
                    HapticFeedback.lightImpact();
                    setState(() => _resetView(fitted, bounds));
                  },
                  child: CanvasChip(
                    icon: Icons.zoom_out_map,
                    text: '${(_scale * 100).round()}% · Fit',
                  ),
                ),
              ),
            if (blurEnabled)
              Positioned(
                top: 8,
                left: 8,
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    ref
                        .read(lensBlurControllerProvider.notifier)
                        .toggleDepthVisualizer();
                  },
                  child: CanvasChip(
                    icon: lensBlur.showDepthVisualizer
                        ? Icons.visibility
                        : Icons.visibility_outlined,
                    text: lensBlur.showDepthVisualizer
                        ? 'Depth: Visualizer Active · Tap to close'
                        : (lensBlur.statusMessage ??
                              'Depth: Tap to inspect visualizer'),
                  ),
                ),
              ),
            if (blurEnabled && lensBlur.focusPointNormalized != null) ...[
              Builder(
                builder: (context) {
                  final recipe = ref.watch(
                    recipeControllerProvider.select((s) => s.recipe),
                  );
                  final outerRadius =
                      26.0 + recipe.blurFocalRange.clamp(0.01, 1.0) * 44.0;
                  final widgetSize = (outerRadius + 20.0) * 2;
                  final cx =
                      (bounds.width - fitted.width) / 2 +
                      _offset.dx +
                      lensBlur.focusPointNormalized!.$1 * fitted.width * _scale;
                  final cy =
                      (bounds.height - fitted.height) / 2 +
                      _offset.dy +
                      lensBlur.focusPointNormalized!.$2 *
                          fitted.height *
                          _scale;
                  return Positioned(
                    left: cx - widgetSize / 2,
                    top: cy - widgetSize / 2,
                    child: FocusRingWidget(
                      focalRange: recipe.blurFocalRange,
                      blurAmount: recipe.blurAmount,
                      onFocalRangeChanged: (range) {
                        ref
                            .read(recipeControllerProvider.notifier)
                            .update(Parameter.blurFocalRange, range);
                      },
                      onFocalRangeCommit: () {
                        ref
                            .read(recipeControllerProvider.notifier)
                            .commit(label: 'Focus Range');
                      },
                      onFocusPointDelta: (delta) {
                        final originX =
                            (bounds.width - fitted.width) / 2 + _offset.dx;
                        final originY =
                            (bounds.height - fitted.height) / 2 + _offset.dy;
                        final curX =
                            originX +
                            lensBlur.focusPointNormalized!.$1 *
                                fitted.width *
                                _scale +
                            delta.dx;
                        final curY =
                            originY +
                            lensBlur.focusPointNormalized!.$2 *
                                fitted.height *
                                _scale +
                            delta.dy;
                        final nx = ((curX - originX) / (fitted.width * _scale))
                            .clamp(0.0, 1.0);
                        final ny = ((curY - originY) / (fitted.height * _scale))
                            .clamp(0.0, 1.0);
                        ref
                            .read(lensBlurControllerProvider.notifier)
                            .setFocusPoint(nx, ny);
                      },
                      onResetFocusPoint: () {
                        ref
                            .read(lensBlurControllerProvider.notifier)
                            .resetFocusPoint();
                      },
                    ),
                  );
                },
              ),
            ],
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<bool>(
                valueListenable: _busy,
                builder: (context, busy, _) => busy
                    ? LinearProgressIndicator(
                        minHeight: 3,
                        backgroundColor: Colors.transparent,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ],
        );
      },
    );
  }

  /// GPU preview of straighten/perspective/skew (issue #36), with the
  /// auto-crop scale folded in so the rotation never reveals empty corners.
  Matrix4 _computeLiveWarp(EditRecipe r, Size content) {
    final m = calculateLiveGeometry(
      straightenAngle: r.straighten,
      perspectiveX: r.perspectiveX,
      perspectiveY: r.perspectiveY,
      skewX: r.skewX,
      skewY: r.skewY,
    );
    if (r.straighten == 0) return m;
    final scale = calculateAutoCropScale(
      r.straighten * math.pi / 180,
      content.width,
      content.height,
    );
    return m.scaledByDouble(scale, scale, 1, 1);
  }

  void _onScrollZoom(PointerScrollEvent event, Size fitted, Size bounds) {
    final nextScale = computeScrollZoomScale(
      currentScale: _scale,
      scrollDeltaY: event.scrollDelta.dy,
      maxScale: _maxScale,
    );
    if ((nextScale - _scale).abs() < 1e-4) return;
    final scene = _toScene(event.localPosition);
    final nextOffset = _clampOffset(
      event.localPosition - scene * nextScale,
      nextScale,
      fitted,
      bounds,
    );
    setState(() {
      _scale = nextScale;
      _offset = nextOffset;
    });
    _publishTransform(
      CanvasTransform(fitted: fitted, offset: nextOffset, scale: nextScale),
      immediate: true,
    );
    _scheduleRoi();
  }

  Future<void> _showCanvasContextMenu(
    BuildContext context,
    Offset globalPosition,
  ) async {
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPosition.dx,
        globalPosition.dy,
        globalPosition.dx,
        globalPosition.dy,
      ),
      items: const [
        PopupMenuItem(value: 'compare', child: Text('Before / After (\\)')),
        PopupMenuItem(value: 'zoom100', child: Text('Toggle 100% Zoom (Z)')),
        PopupMenuItem(value: 'clipping', child: Text('Clipping Zebras (J)')),
        PopupMenuItem(value: 'copy', child: Text('Copy Settings (Ctrl+C)')),
        PopupMenuItem(value: 'paste', child: Text('Paste Settings (Ctrl+V)')),
      ],
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case 'compare':
        final hold = ref.read(compareHoldProvider);
        ref.read(compareHoldProvider.notifier).set(!hold);
      case 'zoom100':
        ref.read(zoom100Provider.notifier).toggle();
      case 'clipping':
        final mode = ref.read(exposureAssistProvider).mode;
        ref.read(exposureAssistProvider.notifier).setMode(
              mode == ExposureAssistMode.zebras
                  ? ExposureAssistMode.off
                  : ExposureAssistMode.zebras,
            );
      case 'copy':
        ref
            .read(settingsClipboardProvider.notifier)
            .copy(ref.read(recipeControllerProvider).recipe);
      case 'paste':
        final clip = ref.read(settingsClipboardProvider);
        if (clip != null) {
          ref
              .read(recipeControllerProvider.notifier)
              .loadRecipe(clip, label: 'Pasted');
        }
    }
  }

  void _onScaleStart(ScaleStartDetails d, Size fitted, bool tat) {
    final wiper = ref.read(wiperCompareProvider);
    if (wiper.isActive) {
      if (d.pointerCount >= 2) {
        ref.read(wiperCompareProvider.notifier).toggleOrientation();
        HapticFeedback.selectionClick();
        return;
      }
      _wiperDragging = true;
      final pos = wiper.orientation == WiperOrientation.vertical
          ? (d.localFocalPoint.dx / fitted.width).clamp(0.0, 1.0)
          : (d.localFocalPoint.dy / fitted.height).clamp(0.0, 1.0);
      ref.read(wiperCompareProvider.notifier).setPosition(pos);
      return;
    }
    _startScale = _scale;
    _startOffset = _offset;
    _startFocal = d.localFocalPoint;
    _multi = d.pointerCount >= 2;
    _editing = false;
    _zoneTargeting = false;
    if (_multi) {
      if (widget.editInterpreter != null && d.pointerCount == 2) {
        _zoneTargeting = true;
        ref.read(zoneMaskProvider.notifier).beginTargeting();
        HapticFeedback.selectionClick();
      }
      return;
    }
    if (d.pointerCount == 1) {
      final recipe = ref.read(recipeControllerProvider).recipe;
      final blurState = ref.read(lensBlurControllerProvider);
      if (recipe.blurEnabled &&
          blurState.refineBrushMode != DepthRefineBrushMode.off &&
          fitted.width > 0 &&
          fitted.height > 0) {
        final originX = (_lastBounds.width - fitted.width) / 2 + _offset.dx;
        final originY = (_lastBounds.height - fitted.height) / 2 + _offset.dy;
        final nx = ((d.localFocalPoint.dx - originX) / (fitted.width * _scale))
            .clamp(0.0, 1.0);
        final ny = ((d.localFocalPoint.dy - originY) / (fitted.height * _scale))
            .clamp(0.0, 1.0);
        ref.read(lensBlurControllerProvider.notifier).paintRefineBrushAt(nx, ny);
        _editing = true;
        return;
      }
    }
    if (tat) {
      _tatTouch(d.localFocalPoint, fitted);
    } else if (widget.editInterpreter != null) {
      widget.editInterpreter!.onPanStart(
        d.localFocalPoint,
        screenWidth: _lastBounds.width > 0 ? _lastBounds.width : null,
      );
      _editing = true;
    }
  }

  void _onScaleUpdate(
    ScaleUpdateDetails d,
    Size fitted,
    Size bounds,
    bool tat,
  ) {
    if (_wiperDragging) {
      final wiper = ref.read(wiperCompareProvider);
      final pos = wiper.orientation == WiperOrientation.vertical
          ? (d.localFocalPoint.dx / fitted.width).clamp(0.0, 1.0)
          : (d.localFocalPoint.dy / fitted.height).clamp(0.0, 1.0);
      ref.read(wiperCompareProvider.notifier).setPosition(pos);
      return;
    }
    if (d.pointerCount >= 2 || _multi) {
      if (!_multi) {
        // Transition 1 -> 2 fingers: cancel the edit (no tap-reset) and
        // re-anchor so the pinch doesn't jump.
        if (_editing) {
          widget.editInterpreter?.cancel();
          _editing = false;
        }
        _multi = true;
        _startScale = _scale;
        _startOffset = _offset;
        _startFocal = d.localFocalPoint;
        if (widget.editInterpreter != null && d.pointerCount == 2) {
          _zoneTargeting = true;
          ref.read(zoneMaskProvider.notifier).beginTargeting();
          HapticFeedback.selectionClick();
          return;
        }
      }
      if (_zoneTargeting) {
        if ((d.scale - 1.0).abs() > 0.15) {
          ref.read(zoneMaskProvider.notifier).endTargeting();
          _zoneTargeting = false;
        } else {
          final tick = ref
              .read(zoneMaskProvider.notifier)
              .updateDelta(d.focalPointDelta.dy);
          if (tick != null) {
            fireHaptic(tick);
          }
          return;
        }
      }
      final scale = (_startScale * d.scale).clamp(_minScale, _maxScale);
      final scene = (_startFocal - _startOffset) / _startScale;
      final offset = d.localFocalPoint - scene * scale;
      final clampedOffset = _clampOffset(offset, scale, fitted, bounds);
      setState(() {
        _scale = scale;
        _offset = clampedOffset;
      });
      _publishTransform(
        CanvasTransform(fitted: fitted, offset: clampedOffset, scale: scale),
        immediate: true,
      );
      _scheduleRoi();
      return;
    }
    if (_multi) return;
    if (d.pointerCount == 1) {
      final recipe = ref.read(recipeControllerProvider).recipe;
      final blurState = ref.read(lensBlurControllerProvider);
      if (recipe.blurEnabled &&
          blurState.refineBrushMode != DepthRefineBrushMode.off &&
          fitted.width > 0 &&
          fitted.height > 0) {
        final originX = (bounds.width - fitted.width) / 2 + _offset.dx;
        final originY = (bounds.height - fitted.height) / 2 + _offset.dy;
        final nx = ((d.localFocalPoint.dx - originX) / (fitted.width * _scale))
            .clamp(0.0, 1.0);
        final ny = ((d.localFocalPoint.dy - originY) / (fitted.height * _scale))
            .clamp(0.0, 1.0);
        ref.read(lensBlurControllerProvider.notifier).paintRefineBrushAt(nx, ny);
        return;
      }
    }
    if (tat) {
      _tatAdjust(d.localFocalPoint, d.focalPointDelta, fitted);
    } else if (_editing) {
      widget.editInterpreter!.onPanUpdate(d.focalPointDelta);
    } else {
      final clampedOffset = _clampOffset(
        _offset + d.focalPointDelta,
        _scale,
        fitted,
        bounds,
      );
      setState(() {
        _offset = clampedOffset;
      });
      _publishTransform(
        CanvasTransform(fitted: fitted, offset: clampedOffset, scale: _scale),
        immediate: true,
      );
      if (_scale > 1.0) {
        _scheduleRoi();
      }
    }
  }

  void _onScaleEnd() {
    if (_wiperDragging) {
      _wiperDragging = false;
      return;
    }
    if (_editing) widget.editInterpreter?.onPanEnd();
    _editing = false;
    _multi = false;
    if (_zoneTargeting) {
      ref.read(zoneMaskProvider.notifier).lockMask();
      HapticFeedback.mediumImpact();
      _zoneTargeting = false;
    }
    // Releasing the photo ends the gesture-shell mask peek (#27).
    ref.read(maskPeekProvider.notifier).set(false);
    if (_isBaseProxy) {
      _settleDebounce?.cancel();
      _settleFullRes();
    }
    // The viewport settled → maybe a sharp band replaces the upscaled proxy.
    _scheduleRoi();
  }

  static const double _maxScale = 8;

  Offset _toScene(Offset viewport) => (viewport - _offset) / _scale;

  Offset _clampOffset(Offset o, double scale, Size fitted, Size bounds) {
    final cw = fitted.width * scale;
    final ch = fitted.height * scale;
    final cx = cw <= bounds.width
        ? (bounds.width - cw) / 2
        : o.dx.clamp(bounds.width - cw, 0.0);
    final cy = ch <= bounds.height
        ? (bounds.height - ch) / 2
        : o.dy.clamp(bounds.height - ch, 0.0);
    return Offset(cx, cy);
  }

  /// Hands the current view to [canvasTransformProvider]. When called from
  /// gesture event handlers outside the build phase, [immediate] allows updating
  /// the provider synchronously so overlay pins and nodes track the finger with
  /// zero frame lag. Inside widget build, updates stay deferred to a microtask.
  void _publishTransform(CanvasTransform next, {bool immediate = false}) {
    if (immediate) {
      if (!mounted) return;
      if (ref.read(canvasTransformProvider) == next) return;
      ref.read(canvasTransformProvider.notifier).set(next);
      return;
    }
    Future.microtask(() {
      if (!mounted) return;
      if (ref.read(canvasTransformProvider) == next) return;
      ref.read(canvasTransformProvider.notifier).set(next);
    });
  }

  void _resetView(Size fitted, Size bounds) {
    _scale = 1;
    _offset = Offset(
      (bounds.width - fitted.width) / 2,
      (bounds.height - fitted.height) / 2,
    );
  }

  /// Toggles between Fit (1.0x) and 100% 1:1 sensor resolution centered on the tapped point.
  void _handleDoubleTap(Offset tapPos, Size fitted, Size bounds) {
    if (ref.read(wiperCompareProvider).isActive) {
      ref.read(wiperCompareProvider.notifier).resetPosition();
      HapticFeedback.selectionClick();
      return;
    }
    final next = computeDoubleTapZoom(
      currentScale: _scale,
      currentOffset: _offset,
      tapPosition: tapPos,
      fitted: fitted,
      bounds: bounds,
      fullWidth: _fullW,
    );
    setState(() {
      _scale = next.scale;
      _offset = next.offset;
    });
    _publishTransform(next, immediate: true);
    _scheduleRoi();
    HapticFeedback.selectionClick();
  }

  /// The cached tiles that intersect the visible world rect, each mapped to
  /// its fitted-space draw rect (image px → contain-fit content px). Tiles
  /// not yet decoded are simply absent — the proxy underneath shows through
  /// until they land.
  List<CanvasTile> _visibleTileImages(Size fitted) {
    final grid = _tileGrid;
    if (grid == null || fitted.width <= 0 || fitted.height <= 0) {
      return const [];
    }
    final scale = _scale;
    if (scale <= 0) return const [];
    // Inverse of the viewport transform (translate(offset) * scale, topLeft):
    // world = (screen - offset) / scale (in fitted coordinates).
    final visibleFitted = Rect.fromLTWH(
      -_offset.dx / scale,
      -_offset.dy / scale,
      _lastBounds.width / scale,
      _lastBounds.height / scale,
    ).intersect(Rect.fromLTWH(0, 0, fitted.width, fitted.height));
    if (visibleFitted.width <= 0 || visibleFitted.height <= 0) return const [];

    final recipe = ref.read(recipeControllerProvider).recipe;
    final crop = recipe.crop;
    final cropL = crop.length >= 4 ? crop[0] : 0.0;
    final cropT = crop.length >= 4 ? crop[1] : 0.0;
    final cropR = crop.length >= 4 ? crop[2] : 1.0;
    final cropB = crop.length >= 4 ? crop[3] : 1.0;
    final cropW = (cropR - cropL).clamp(0.0001, 1.0);
    final cropH = (cropB - cropT).clamp(0.0001, 1.0);

    final imageCropX = cropL * _fullW;
    final imageCropY = cropT * _fullH;
    final imageCropW = cropW * _fullW;
    final imageCropH = cropH * _fullH;

    final scaleToImageX = imageCropW / fitted.width;
    final scaleToImageY = imageCropH / fitted.height;
    final visibleWorld = Rect.fromLTWH(
      imageCropX + visibleFitted.left * scaleToImageX,
      imageCropY + visibleFitted.top * scaleToImageY,
      visibleFitted.width * scaleToImageX,
      visibleFitted.height * scaleToImageY,
    );

    final out = <CanvasTile>[];
    for (final t in grid.visibleTiles(visibleWorld)) {
      final img = _tiles.get(t.coord);
      if (img == null) continue;
      final r = t.worldRect;
      out.add(
        CanvasTile(
          image: img,
          dst: Rect.fromLTWH(
            (r.left - imageCropX) / imageCropW * fitted.width,
            (r.top - imageCropY) / imageCropH * fitted.height,
            r.width / imageCropW * fitted.width,
            r.height / imageCropH * fitted.height,
          ),
        ),
      );
    }
    return out;
  }

  static const List<String> _bandNames = [
    'Red',
    'Orange',
    'Yellow',
    'Green',
    'Aqua',
    'Blue',
    'Purple',
    'Magenta',
  ];

  int? _bandAt(Offset viewportLocal, Size fitted) {
    final rgba = _baseRgba;
    if (rgba == null ||
        _baseW == 0 ||
        fitted.width == 0 ||
        fitted.height == 0) {
      return null;
    }
    final scene = _toScene(viewportLocal);
    final fx = (scene.dx / fitted.width).clamp(0.0, 1.0);
    final fy = (scene.dy / fitted.height).clamp(0.0, 1.0);
    if (scene.dx < 0 || scene.dy < 0) return null;
    final x = (fx * _baseW).clamp(0, _baseW - 1).toInt();
    final y = (fy * _baseH).clamp(0, _baseH - 1).toInt();
    final i = (y * _baseW + x) * 4;
    if (i + 2 >= rgba.length) return null;
    return nearestHslBand(hueOf(rgba[i], rgba[i + 1], rgba[i + 2]));
  }

  void _tatTouch(Offset local, Size fitted) {
    final band = _bandAt(local, fitted);
    if (band != null && band != _tatBand) setState(() => _tatBand = band);
  }

  void _tatAdjust(Offset local, Offset delta, Size fitted) {
    final band = _bandAt(local, fitted) ?? _tatBand;
    if (band == null) return;
    if (band != _tatBand) setState(() => _tatBand = band);
    final notifier = ref.read(recipeControllerProvider.notifier);
    final recipe = ref.read(recipeControllerProvider).recipe;
    final amount = (delta.dx / fitted.width) * 2;
    switch (ref.read(tatComponentProvider)) {
      case 0:
        notifier.setHsl(band, hue: recipe.hsl[band * 3] + amount);
      case 1:
        notifier.setHsl(band, saturation: recipe.hsl[band * 3 + 1] + amount);
      default:
        notifier.setHsl(band, luminance: recipe.hsl[band * 3 + 2] + amount);
    }
  }

  Widget _placeholder() {
    final scheme = Theme.of(context).colorScheme;
    if (_failed) {
      return ColoredBox(
        color: scheme.surfaceContainerLowest,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.broken_image_outlined,
                color: scheme.onSurfaceVariant,
                size: 48,
              ),
              const SizedBox(height: 12),
              Text(
                'Preview unavailable',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }
    return ColoredBox(
      color: scheme.surfaceContainerLowest,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 16),
            Text(
              'Loading image…',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
