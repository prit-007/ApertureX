import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/crop_math.dart';
import '../../edit/recipe_controller.dart';
import '../../engine/engine.dart';
import '../../engine/image_format.dart';
import '../../viewport/live_warp.dart';
import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';

/// Composition overlay guide types for CropScreen (Lightroom-style).
enum CropGuideOverlay {
  thirds('Thirds'),
  golden('Golden φ'),
  goldenTriangle('Golden Triangle'),
  fibonacci('Fibonacci'),
  diagonal('Diagonal'),
  grid('Fine Grid'),
  igPortrait('IG 4:5'),
  reels('9:16 Reels'),
  printSafe('Print 3:2');

  const CropGuideOverlay(this.label);
  final String label;
}

/// Aspect presets for the crop tool (`null` = free).
const List<(String, double?)> kCropAspects = [
  ('Free', null),
  ('Original', -1),
  ('1:1', 1),
  ('4:5', 4 / 5),
  ('5:4', 5 / 4),
  ('4:3', 4 / 3),
  ('3:4', 3 / 4),
  ('16:9', 16 / 9),
  ('9:16', 9 / 16),
  ('2.39:1', 2.39),
];

/// A full-screen, non-destructive crop tool: drag handles over the image, pick
/// an aspect ratio, rotate/flip, then Apply. Writes a normalized crop into the
/// shared recipe (the export path crops at full resolution).
class CropScreen extends ConsumerStatefulWidget {
  const CropScreen({super.key, required this.imageBytes});

  final Uint8List imageBytes;

  @override
  ConsumerState<CropScreen> createState() => _CropScreenState();
}

enum _Corner { topLeft, topRight, bottomLeft, bottomRight, move }

class _CropScreenState extends ConsumerState<CropScreen>
    with SingleTickerProviderStateMixin {
  ui.Image? _image;
  bool _loading = true;

  Size _sourceSize = Size.zero;
  Size _imageSize = Size.zero;

  Rect _crop = const Rect.fromLTRB(0, 0, 1, 1);
  int _aspectIndex = 0;
  CropGuideOverlay _guide = CropGuideOverlay.thirds;
  late int _rotation;
  late bool _flipH;
  double _straighten = 0;

  /// Rule-of-thirds grid opacity: 0 when idle, 1 while dragging crop handles.
  late final AnimationController _gridController;

  @override
  void initState() {
    super.initState();
    _gridController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );
    final recipe = ref.read(recipeControllerProvider).recipe;
    _rotation = recipe.rotation;
    _flipH = recipe.flipH;
    _straighten = recipe.straighten;
    _crop = clampNormalized(listToRect(recipe.crop));
    _init();
  }

  @override
  void dispose() {
    _gridController.dispose();
    super.dispose();
  }

  double? get _aspect {
    final raw = kCropAspects[_aspectIndex].$2;
    if (raw == null) return null;
    if (raw == -1) {
      return _imageSize.height == 0
          ? null
          : _imageSize.width / _imageSize.height;
    }
    return raw;
  }

  Future<void> _init() async {
    try {
      final decoded = isRawImage(widget.imageBytes)
          ? await AxEngine.decodeRawRgba(widget.imageBytes)
          : await AxEngine.decodeJpegRgba(widget.imageBytes);
      _sourceSize = Size(decoded.width.toDouble(), decoded.height.toDouble());
      final image = await _imageFrom(
        decoded.rgba,
        decoded.width,
        decoded.height,
      );
      if (!mounted) {
        image.dispose();
        return;
      }
      setState(() {
        _image = image;
        _imageSize = _rotatedSize;
        _crop = clampNormalized(_withAspect(_crop));
        _loading = false;
      });
    } catch (e, st) {
      axLog(LogDomain.editor, 'Crop image load failed', level: LogLevel.warning, error: e.toString(), stack: st.toString());
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Logical (rotated) frame size — quarter turns swap the axes.
  Size get _rotatedSize => _rotation % 2 == 1
      ? Size(_sourceSize.height, _sourceSize.width)
      : _sourceSize;

  /// GPU preview of rotate/flip/straighten (issue #53): no CPU resample
  /// until Apply. Flip runs first, then the quarter turn, then straighten —
  /// matching Rust's `geometry_apply` order.
  Matrix4 _previewMatrix() {
    final turn = Matrix4.rotationZ(_rotation * math.pi / 2)
      ..scaleByDouble(_flipH ? -1.0 : 1.0, 1, 1, 1);
    if (_straighten == 0) return turn;
    final s = calculateAutoCropScale(
      _straighten * math.pi / 180,
      _sourceSize.width,
      _sourceSize.height,
    );
    // Rust's sampler maps output→source with R(-a); the content therefore
    // lands at R(+a), which is what the widget transform must apply.
    return (Matrix4.rotationZ(_straighten * math.pi / 180) * turn)
      ..scaleByDouble(s, s, 1, 1);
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

  Rect _withAspect(Rect r) {
    final a = _aspect;
    if (a == null || _imageSize.isEmpty) return r;
    return clampNormalized(fitAspectWithin(r, a, _imageSize));
  }

  void _pickAspect(int index) {
    setState(() {
      _aspectIndex = index;
      _crop = _withAspect(
        _crop.isEmpty ? const Rect.fromLTRB(0, 0, 1, 1) : _crop,
      );
    });
  }

  void _rotate(int dir) {
    setState(() {
      _rotation = ((_rotation + dir) % 4 + 4) % 4;
      _imageSize = _rotatedSize;
      _crop = clampNormalized(_withAspect(_crop));
    });
  }

  void _flip() {
    setState(() => _flipH = !_flipH);
  }

  void _dragCorner(_Corner corner, Offset deltaNorm) {
    _gridController.forward();
    final d = Offset(deltaNorm.dx, deltaNorm.dy);
    var r = _crop;
    switch (corner) {
      case _Corner.topLeft:
        r = Rect.fromLTRB(r.left + d.dx, r.top + d.dy, r.right, r.bottom);
      case _Corner.topRight:
        r = Rect.fromLTRB(r.left, r.top + d.dy, r.right + d.dx, r.bottom);
      case _Corner.bottomLeft:
        r = Rect.fromLTRB(r.left + d.dx, r.top, r.right, r.bottom + d.dy);
      case _Corner.bottomRight:
        r = Rect.fromLTRB(r.left, r.top, r.right + d.dx, r.bottom);
      case _Corner.move:
        final w = r.width, h = r.height;
        final l = (r.left + d.dx).clamp(0.0, 1.0 - w);
        final t = (r.top + d.dy).clamp(0.0, 1.0 - h);
        r = Rect.fromLTWH(l, t, w, h);
    }
    r = clampNormalized(r);
    if (corner != _Corner.move) r = _withAspect(r);
    setState(() => _crop = r);
  }

  void _apply() {
    ref
        .read(recipeControllerProvider.notifier)
        .applyCrop(crop: rectToList(_crop), rotation: _rotation, flipH: _flipH);
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        leading: IconButton(
          tooltip: 'Cancel',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.close),
        ),
        title: const Text('Crop'),
        actions: [
          TextButton(
            onPressed: _loading ? null : _apply,
            child: const Text('Apply'),
          ),
        ],
      ),
      body: _loading || _image == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Expanded(child: _canvas(scheme)),
                _controls(scheme),
              ],
            ),
    );
  }

  Widget _canvas(ColorScheme scheme) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bounds = constraints.biggest;
        final dst = _contain(_imageSize, bounds);
        return Stack(
          children: [
            Positioned.fromRect(
              rect: dst,
              // The raw image is source-sized; the preview matrix performs
              // rotate/flip/straighten on the GPU (issue #53).
              child: ClipRect(
                child: Transform(
                  alignment: Alignment.center,
                  transform: _previewMatrix(),
                  child: Center(
                    child: SizedBox(
                      width: _rotation % 2 == 1 ? dst.height : dst.width,
                      height: _rotation % 2 == 1 ? dst.width : dst.height,
                      child: RawImage(image: _image, fit: BoxFit.fill),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _gridController,
                builder: (context, _) => CustomPaint(
                  painter: _CropPainter(
                    crop: _crop,
                    dst: dst,
                    guide: _guide,
                    gridOpacity: _gridController.value,
                  ),
                ),
              ),
            ),
            // Movable interior.
            _handle(
              rect: Rect.fromLTRB(
                dst.left + _crop.left * dst.width,
                dst.top + _crop.top * dst.height,
                dst.left + _crop.right * dst.width,
                dst.top + _crop.bottom * dst.height,
              ),
              dst: dst,
              corner: _Corner.move,
            ),
            for (final corner in const [
              _Corner.topLeft,
              _Corner.topRight,
              _Corner.bottomLeft,
              _Corner.bottomRight,
            ])
              _cornerHandle(corner, dst),
          ],
        );
      },
    );
  }

  Widget _cornerHandle(_Corner corner, Rect dst) {
    final p = _cornerPoint(corner);
    final x = dst.left + p.dx * dst.width;
    final y = dst.top + p.dy * dst.height;
    const size = 44.0;
    return Positioned(
      left: x - size / 2,
      top: y - size / 2,
      width: size,
      height: size,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (d) => _dragCorner(
          corner,
          Offset(d.delta.dx / dst.width, d.delta.dy / dst.height),
        ),
        onPanEnd: (_) => _gridController.reverse(),
        child: const Center(child: _HandleDot()),
      ),
    );
  }

  Offset _cornerPoint(_Corner corner) => switch (corner) {
    _Corner.topLeft => _crop.topLeft,
    _Corner.topRight => _crop.topRight,
    _Corner.bottomLeft => _crop.bottomLeft,
    _Corner.bottomRight => _crop.bottomRight,
    _Corner.move => _crop.center,
  };

  Widget _handle({
    required Rect rect,
    required Rect dst,
    required _Corner corner,
  }) {
    return Positioned.fromRect(
      rect: rect,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanUpdate: (d) => _dragCorner(
          corner,
          Offset(d.delta.dx / dst.width, d.delta.dy / dst.height),
        ),
        onPanEnd: (_) => _gridController.reverse(),
      ),
    );
  }

  Widget _controls(ColorScheme scheme) {
    return SafeArea(
      top: false,
      child: ColoredBox(
        color: scheme.surface,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 6),
                children: [
                  for (var i = 0; i < kCropAspects.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _pickAspect(i),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 140),
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                          decoration: ProSurface.pill(
                            scheme,
                            selected: _aspectIndex == i,
                          ),
                          child: Center(
                            child: Text(
                              kCropAspects[i].$1,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _aspectIndex == i
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _aspectIndex == i
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                IconButton(
                  tooltip: 'Rotate left',
                  onPressed: () => _rotate(-1),
                  icon: const Icon(Icons.rotate_90_degrees_ccw),
                ),
                IconButton(
                  tooltip: 'Rotate right',
                  onPressed: () => _rotate(1),
                  icon: const Icon(Icons.rotate_90_degrees_cw),
                ),
                IconButton(
                  tooltip: 'Flip',
                  onPressed: _flip,
                  icon: const Icon(Icons.flip),
                ),
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      _guide = CropGuideOverlay.values[
                          (_guide.index + 1) % CropGuideOverlay.values.length];
                    });
                  },
                  icon: const Icon(Icons.grid_on_rounded, size: 16),
                  label: Text(
                    _guide.label,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Rect _contain(Size content, Size bounds) {
    if (content.isEmpty || bounds.isEmpty) return Offset.zero & bounds;
    final fit = applyBoxFit(BoxFit.contain, content, bounds);
    return Alignment.center.inscribe(fit.destination, Offset.zero & bounds);
  }
}

class _HandleDot extends StatelessWidget {
  const _HandleDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.black26),
      ),
    );
  }
}

/// Dims everything outside the crop, draws the border + selectable composition guide.
/// Grid fades in/out based on [gridOpacity] (0 = hidden, 1 = visible).
class _CropPainter extends CustomPainter {
  _CropPainter({
    required this.crop,
    required this.dst,
    required this.guide,
    this.gridOpacity = 0.0,
  });

  final Rect crop;
  final Rect dst;
  final CropGuideOverlay guide;
  final double gridOpacity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTRB(
      dst.left + crop.left * dst.width,
      dst.top + crop.top * dst.height,
      dst.left + crop.right * dst.width,
      dst.top + crop.bottom * dst.height,
    );

    final dim = Paint()..color = const Color(0x99000000);
    // Four bands around the crop.
    canvas
      ..drawRect(Rect.fromLTRB(0, 0, size.width, rect.top), dim)
      ..drawRect(Rect.fromLTRB(0, rect.bottom, size.width, size.height), dim)
      ..drawRect(Rect.fromLTRB(0, rect.top, rect.left, rect.bottom), dim)
      ..drawRect(
        Rect.fromLTRB(rect.right, rect.top, size.width, rect.bottom),
        dim,
      );

    canvas.drawRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );

    final grid = Paint()
      ..color = Colors.white54.withValues(alpha: gridOpacity.clamp(0.25, 1.0))
      ..strokeWidth = 1;

    switch (guide) {
      case CropGuideOverlay.thirds:
        for (var i = 1; i < 3; i++) {
          final x = rect.left + rect.width * i / 3;
          final y = rect.top + rect.height * i / 3;
          canvas
            ..drawLine(Offset(x, rect.top), Offset(x, rect.bottom), grid)
            ..drawLine(Offset(rect.left, y), Offset(rect.right, y), grid);
        }
      case CropGuideOverlay.golden:
        const phi = 0.381966; // 1 - 1/φ
        for (final f in [phi, 1.0 - phi]) {
          final x = rect.left + rect.width * f;
          final y = rect.top + rect.height * f;
          canvas
            ..drawLine(Offset(x, rect.top), Offset(x, rect.bottom), grid)
            ..drawLine(Offset(rect.left, y), Offset(rect.right, y), grid);
        }
      case CropGuideOverlay.goldenTriangle:
        final w = rect.width;
        final h = rect.height;
        final denom = w * w + h * h;
        if (denom > 0) {
          final p1 = rect.bottomLeft;
          final p2 = rect.topRight;
          final t1 = (h * h) / denom;
          final t2 = (w * w) / denom;
          final foot1 = Offset(p1.dx + w * t1, p1.dy - h * t1);
          final foot2 = Offset(p1.dx + w * t2, p1.dy - h * t2);
          canvas
            ..drawLine(p1, p2, grid)
            ..drawLine(rect.topLeft, foot1, grid)
            ..drawLine(rect.bottomRight, foot2, grid);
        }
      case CropGuideOverlay.fibonacci:
        // Golden spiral approximation across nested golden rectangles.
        const phi = 0.618034;
        final w = rect.width;
        final h = rect.height;
        final r1 = w * phi;
        final r2 = h * phi;
        final path = Path()
          ..moveTo(rect.left, rect.bottom)
          ..quadraticBezierTo(rect.left, rect.top, rect.left + r1, rect.top)
          ..quadraticBezierTo(rect.right, rect.top, rect.right, rect.top + r2)
          ..quadraticBezierTo(
              rect.right, rect.bottom, rect.left + r1 * phi, rect.bottom);
        canvas.drawPath(path, grid);
      case CropGuideOverlay.diagonal:
        canvas
          ..drawLine(rect.topLeft, rect.bottomRight, grid)
          ..drawLine(rect.topRight, rect.bottomLeft, grid);
      case CropGuideOverlay.grid:
        for (var i = 1; i < 6; i++) {
          final x = rect.left + rect.width * i / 6;
          final y = rect.top + rect.height * i / 6;
          canvas
            ..drawLine(Offset(x, rect.top), Offset(x, rect.bottom), grid)
            ..drawLine(Offset(rect.left, y), Offset(rect.right, y), grid);
        }
      case CropGuideOverlay.igPortrait:
        // Centered 4:5 portrait safe-zone inside crop rect.
        const targetRatio = 4 / 5;
        final safeW = rect.width / rect.height > targetRatio
            ? rect.height * targetRatio
            : rect.width * 0.92;
        final safeH = safeW / targetRatio;
        final safeRect = Rect.fromCenter(
          center: rect.center,
          width: safeW.clamp(0.0, rect.width),
          height: safeH.clamp(0.0, rect.height),
        );
        canvas.drawRect(safeRect, grid);
      case CropGuideOverlay.reels:
        // 9:16 Reels/Shorts UI safe-zone (top 14% header, bottom 24% caption, right 15% actions).
        final safeRect = Rect.fromLTRB(
          rect.left + rect.width * 0.05,
          rect.top + rect.height * 0.14,
          rect.right - rect.width * 0.15,
          rect.bottom - rect.height * 0.24,
        );
        canvas.drawRect(safeRect, grid);
      case CropGuideOverlay.printSafe:
        // Print 3:2 5% trim/bleed safe-zone margin.
        final safeRect = Rect.fromLTRB(
          rect.left + rect.width * 0.05,
          rect.top + rect.height * 0.05,
          rect.right - rect.width * 0.05,
          rect.bottom - rect.height * 0.05,
        );
        canvas.drawRect(safeRect, grid);
    }
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.crop != crop ||
      old.dst != dst ||
      old.guide != guide ||
      old.gridOpacity != gridOpacity;
}
