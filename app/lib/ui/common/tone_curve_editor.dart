import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../color/histogram_view.dart';
import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../edit/curve_math.dart';
import '../../edit/recipe.dart';
import '../../edit/recipe_controller.dart';
import '../../edit/tone_curve.dart';
import '../../engine/engine.dart' show AxEngine, Histogram;
import '../edit_activity.dart';

/// A Lightroom-style tone-curve editor (P2): pick a channel, tap to add a
/// control point, drag to shape it, double-tap an interior point to remove it.
/// The curve writes straight to the shared recipe; the live histogram sits
/// behind it.
class ToneCurveEditor extends ConsumerStatefulWidget {
  const ToneCurveEditor({super.key});

  /// Hit tolerance for select/remove (issue #50). Control-point distances are
  /// in normalized [0,1] value space, so the tolerance is a fraction of the
  /// editor, not a pixel count — one shared function so the two call sites
  /// can't drift apart. [size] is accepted for future per-density tuning.
  static double toleranceFor(Size size) {
    assert(size.shortestSide > 0);
    return 0.09;
  }

  @override
  ConsumerState<ToneCurveEditor> createState() => _ToneCurveEditorState();
}

class _ToneCurveEditorState extends ConsumerState<ToneCurveEditor> {
  ToneCurveChannel _channel = ToneCurveChannel.master;
  int? _active;
  final EditActivityHandle _activity = EditActivityHandle();

  @override
  void dispose() {
    _activity.end();
    super.dispose();
  }

  static Color _channelColor(ToneCurveChannel ch, ColorScheme scheme) =>
      switch (ch) {
        ToneCurveChannel.master => scheme.onSurface,
        ToneCurveChannel.red => const Color(0xFFEF5350),
        ToneCurveChannel.green => const Color(0xFF66BB6A),
        ToneCurveChannel.blue => const Color(0xFF42A5F5),
      };

  ToneCurve _curveOf(EditRecipe recipe) => switch (_channel) {
    ToneCurveChannel.master => recipe.masterCurve,
    ToneCurveChannel.red => recipe.redCurve,
    ToneCurveChannel.green => recipe.greenCurve,
    ToneCurveChannel.blue => recipe.blueCurve,
  };

  static List<Offset> _toPoints(ToneCurve curve) => [
    for (var i = 0; i + 1 < curve.points.length; i += 2)
      Offset(curve.points[i], curve.points[i + 1]),
  ];

  static ToneCurve _fromPoints(List<Offset> pts) {
    final flat = <double>[];
    for (final p in pts) {
      flat
        ..add(p.dx)
        ..add(p.dy);
    }
    return ToneCurve(flat);
  }

  Offset _toValue(Offset local, double side) => Offset(
    (local.dx / side).clamp(0.0, 1.0),
    (1.0 - local.dy / side).clamp(0.0, 1.0),
  );

  void _selectOrAdd(Offset value, List<Offset> pts, double tolerance) {
    var best = -1;
    var bestD = tolerance;
    for (var i = 0; i < pts.length; i++) {
      final d = (pts[i] - value).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    if (best >= 0) {
      _active = best;
      return;
    }
    pts
      ..add(value)
      ..sort((a, b) => a.dx.compareTo(b.dx));
    _active = pts.indexOf(value);
  }

  void _move(Offset value, List<Offset> pts) {
    final i = _active;
    if (i == null || i < 0 || i >= pts.length) return;
    final lo = i == 0 ? 0.0 : pts[i - 1].dx + 0.01;
    final hi = i == pts.length - 1 ? 1.0 : pts[i + 1].dx - 0.01;
    pts[i] = Offset(value.dx.clamp(lo, hi), value.dy);
  }

  bool _removeNearest(Offset value, List<Offset> pts, double tolerance) {
    if (pts.length <= 2) return false;
    var best = -1;
    var bestD = tolerance;
    for (var i = 1; i < pts.length - 1; i++) {
      final d = (pts[i] - value).distance;
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    if (best > 0) {
      pts.removeAt(best);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final curve = ref.watch(
      recipeControllerProvider.select((s) => _curveOf(s.recipe)),
    );
    final pts = _toPoints(curve);
    final histogram = ref.watch(histogramProvider);
    final notifier = ref.read(recipeControllerProvider.notifier);
    final currentColor = _channelColor(_channel, scheme);

    void apply(void Function(List<Offset>) change) {
      final pts = _toPoints(_curveOf(ref.read(recipeControllerProvider).recipe));
      change(pts);
      notifier.setCurve(_channel, _fromPoints(pts));
    }

    final Offset? activePoint = (_active != null && _active! >= 0 && _active! < pts.length)
        ? pts[_active!]
        : null;
    final recipe = ref.watch(recipeControllerProvider.select((s) => s.recipe));

    const presets = <(String, ToneCurve)>[
      ('Linear', ToneCurve.identity),
      ('Soft S', ToneCurve([0.0, 0.0, 0.25, 0.22, 0.75, 0.78, 1.0, 1.0])),
      ('Punch', ToneCurve([0.0, 0.0, 0.22, 0.16, 0.78, 0.84, 1.0, 1.0])),
      ('Matte Fade', ToneCurve([0.0, 0.08, 0.25, 0.24, 0.75, 0.78, 1.0, 0.96])),
      ('Film', ToneCurve([0.0, 0.04, 0.25, 0.21, 0.5, 0.52, 0.75, 0.80, 1.0, 0.98])),
    ];

    return Column(
      children: [
        // Channel Selection Bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Row(
            children: [
              for (final channel in ToneCurveChannel.values)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _channel = channel;
                        _active = null;
                      });
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 140),
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      decoration: BoxDecoration(
                        color: channel == _channel
                            ? _channelColor(channel, scheme).withValues(alpha: 0.14)
                            : Colors.transparent,
                        borderRadius: Radii.smAll,
                        border: Border.all(
                          color: channel == _channel
                              ? _channelColor(channel, scheme).withValues(alpha: 0.6)
                              : scheme.outlineVariant.withValues(alpha: 0.25),
                          width: 0.75,
                        ),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: _channelColor(channel, scheme),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              channel.name.toUpperCase(),
                              style: TextStyle(
                                color: channel == _channel
                                    ? _channelColor(channel, scheme)
                                    : scheme.onSurfaceVariant,
                                fontSize: 10.5,
                                letterSpacing: 0.7,
                                fontWeight: channel == _channel
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                            if (!(switch (channel) {
                              ToneCurveChannel.master => recipe.masterCurve,
                              ToneCurveChannel.red => recipe.redCurve,
                              ToneCurveChannel.green => recipe.greenCurve,
                              ToneCurveChannel.blue => recipe.blueCurve,
                            })
                                .isIdentity) ...[
                              const SizedBox(width: 3),
                              Container(
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: _channelColor(channel, scheme),
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 4),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                tooltip: 'Reset Curve',
                onPressed: curve.isIdentity
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        notifier.setCurve(_channel, ToneCurve.identity);
                        notifier.commit(label: 'Reset ${_channel.name} Curve');
                        setState(() => _active = null);
                      },
                icon: Icon(
                  Icons.refresh,
                  size: 16,
                  color: curve.isIdentity
                      ? scheme.onSurfaceVariant.withValues(alpha: 0.35)
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),

        // Quick Curve Presets Strip
        SizedBox(
          height: 28,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: [
              for (final (label, presetCurve) in presets)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      notifier.setCurve(_channel, presetCurve);
                      notifier.commit(label: '$label Curve');
                      setState(() => _active = null);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: ProSurface.pill(
                        scheme,
                        selected: curve == presetCurve,
                      ),
                      child: Center(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: curve == presetCurve
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: curve == presetCurve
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

        // Live Coordinate Readout / Pro Hint
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          child: SizedBox(
            height: 18,
            child: activePoint != null
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'In: ${(activePoint.dx * 255).round()}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        'Out: ${(activePoint.dy * 255).round()}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: currentColor,
                        ),
                      ),
                    ],
                  )
                : Text(
                    'Tap to add · Drag to shape · Double-tap to remove',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.0,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                  ),
          ),
        ),

        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final side = constraints.biggest.shortestSide.clamp(0.0, double.infinity);
                final tolerance = side > 0
                    ? ToneCurveEditor.toleranceFor(Size(side, side))
                    : 0.09;
                return Center(
                  child: Container(
                    width: side,
                    height: side,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLowest,
                      borderRadius: Radii.smAll,
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.45),
                        width: 0.75,
                      ),
                    ),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => apply(
                        (pts) => _selectOrAdd(
                          _toValue(d.localPosition, side),
                          pts,
                          tolerance,
                        ),
                      ),
                      onPanStart: (d) {
                        _activity.begin(context);
                        apply(
                          (pts) => _selectOrAdd(
                            _toValue(d.localPosition, side),
                            pts,
                            tolerance,
                          ),
                        );
                      },
                      onPanUpdate: (d) => apply(
                        (pts) => _move(_toValue(d.localPosition, side), pts),
                      ),
                      onPanEnd: (_) {
                        _activity.end();
                        notifier.commit();
                        if (AxEngine.isNativeInitialized) {
                          final pts = _toPoints(_curveOf(ref.read(recipeControllerProvider).recipe));
                          AxEngine.pointCurve([for (final p in pts) (p.dx, p.dy)])
                              .then(
                                (_) {},
                                onError: (Object e, StackTrace st) {
                                  axLog(
                                    LogDomain.engine,
                                    'pointCurve sync failed',
                                    level: LogLevel.warning,
                                    error: e.toString(),
                                    stack: st.toString(),
                                  );
                                },
                              );
                        }
                        setState(() => _active = null);
                      },
                      onPanCancel: () {
                        _activity.end();
                        setState(() => _active = null);
                      },
                      onDoubleTapDown: (d) {
                        final pts = _toPoints(
                          _curveOf(ref.read(recipeControllerProvider).recipe),
                        );
                        if (_removeNearest(
                          _toValue(d.localPosition, side),
                          pts,
                          tolerance,
                        )) {
                          HapticFeedback.selectionClick();
                          notifier.setCurve(_channel, _fromPoints(pts));
                          notifier.commit(label: 'Remove curve point');
                          setState(() => _active = null);
                        }
                      },
                      child: CustomPaint(
                        painter: _CurvePainter(
                          points: _toPoints(curve),
                          histogram: histogram,
                          scheme: scheme,
                          channelColor: currentColor,
                          activeIndex: _active,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.points,
    required this.histogram,
    required this.scheme,
    required this.channelColor,
    this.activeIndex,
  });

  final List<Offset> points;
  final Histogram? histogram;
  final ColorScheme scheme;
  final Color channelColor;
  final int? activeIndex;

  static List<double> _toFlat(List<Offset> pts) => [
    for (final p in pts) ...[p.dx, p.dy],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = scheme.surfaceContainerLowest,
    );

    // 1. 4x4 Zone Grid (Blacks, Shadows, Midtones, Highlights, Whites)
    final gridPaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.35)
      ..strokeWidth = 1.0;
    for (final frac in const [0.25, 0.50, 0.75]) {
      final p = frac * side;
      canvas.drawLine(Offset(p, 0), Offset(p, side), gridPaint);
      canvas.drawLine(Offset(0, p), Offset(side, p), gridPaint);
    }

    // 2. Histogram luma backdrop.
    final hist = histogram;
    if (hist != null) {
      final n = hist.luma.length;
      var maxBin = 1;
      for (var i = 1; i < n - 1; i++) {
        if (hist.luma[i] > maxBin) maxBin = hist.luma[i];
      }
      final path = Path()..moveTo(0, side);
      for (var i = 0; i < n; i++) {
        final x = i / (n - 1) * side;
        final h = (hist.luma[i] / maxBin).clamp(0.0, 1.0) * side;
        path.lineTo(x, side - h);
      }
      path
        ..lineTo(side, side)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = scheme.onSurface.withValues(alpha: 0.12),
      );
    }

    // 3. Diagonal neutral reference line.
    canvas.drawLine(
      Offset(0, side),
      Offset(side, 0),
      Paint()
        ..color = scheme.outline.withValues(alpha: 0.25)
        ..strokeWidth = 1.0,
    );

    // 4. Outer border
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..color = scheme.outlineVariant
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // 5. Curve: per-column monotone-cubic sampling of the same Fritsch–Carlson
    // LUT Rust bakes.
    final lut = curveLut(_toFlat(points));
    final curve = Path();
    final fillPath = Path()..moveTo(0, side);

    for (var px = 0; px <= side; px++) {
      final y = evalCurveLut(lut, px / side);
      final s = Offset(px.toDouble(), (1 - y) * side);
      if (px == 0) {
        curve.moveTo(s.dx, s.dy);
      } else {
        curve.lineTo(s.dx, s.dy);
      }
      fillPath.lineTo(s.dx, s.dy);
    }
    fillPath
      ..lineTo(side, side)
      ..close();

    // Subtle area gradient fill under curve
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          channelColor.withValues(alpha: 0.14),
          channelColor.withValues(alpha: 0.02),
        ],
      ).createShader(Offset.zero & size);
    canvas.drawPath(fillPath, fillPaint);

    // Stroke the curve line
    canvas.drawPath(
      curve,
      Paint()
        ..color = channelColor
        ..strokeWidth = 2.2
        ..style = PaintingStyle.stroke,
    );

    // 6. Control points with glow & active halo
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final pos = Offset(p.dx * side, (1 - p.dy) * side);
      final isActive = i == activeIndex;

      if (isActive) {
        // Outer glowing halo on active point
        canvas.drawCircle(
          pos,
          9,
          Paint()..color = channelColor.withValues(alpha: 0.3),
        );
        canvas.drawCircle(
          pos,
          6,
          Paint()..color = const Color(0xFFFFFFFF),
        );
        canvas.drawCircle(
          pos,
          4,
          Paint()..color = channelColor,
        );
      } else {
        // Normal point
        canvas.drawCircle(
          pos,
          5.5,
          Paint()..color = scheme.surface,
        );
        canvas.drawCircle(
          pos,
          4.5,
          Paint()..color = channelColor,
        );
        canvas.drawCircle(
          pos,
          5.5,
          Paint()
            ..color = scheme.outline
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.0,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      old.histogram != histogram ||
      old.scheme != scheme ||
      old.channelColor != channelColor ||
      old.activeIndex != activeIndex ||
      !_samePoints(old.points, points);

  static bool _samePoints(List<Offset> a, List<Offset> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
