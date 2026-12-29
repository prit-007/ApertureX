import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import 'tool_guide_model.dart';

/// Procedural Before/After visual darkroom plate for `AppGuideScreen` so each
/// tool demonstrates its real optical or tonal effect instead of a generic bar.
class ToolVisualSimulator extends StatefulWidget {
  const ToolVisualSimulator({
    super.key,
    required this.guide,
    required this.value,
  });

  final ToolGuideModel guide;
  final double value;

  @override
  State<ToolVisualSimulator> createState() => _ToolVisualSimulatorState();
}

class _ToolVisualSimulatorState extends State<ToolVisualSimulator> {
  double _split = 0.38;

  double get _normalizedDelta {
    final min = widget.guide.demoMin ?? -1.0;
    final max = widget.guide.demoMax ?? 1.0;
    final def = widget.guide.demoDefault ?? 0.0;
    final span = (max - min).abs();
    if (span < 1e-6) return 0.0;
    return ((widget.value - def) / (span * 0.5)).clamp(-1.0, 1.0);
  }

  double get _normalizedProgress {
    final min = widget.guide.demoMin ?? 0.0;
    final max = widget.guide.demoMax ?? 1.0;
    final span = (max - min).abs();
    if (span < 1e-6) return 0.5;
    return ((widget.value - min) / span).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: Radii.mdAll,
          child: GestureDetector(
            onHorizontalDragUpdate: (details) {
              final box = context.findRenderObject() as RenderBox?;
              if (box == null || box.size.width <= 0) return;
              setState(() {
                _split = (_split + details.delta.dx / box.size.width).clamp(
                  0.12,
                  0.88,
                );
              });
            },
            child: SizedBox(
              height: 118,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CustomPaint(
                    painter: _DarkroomPlatePainter(
                      guideId: widget.guide.id,
                      category: widget.guide.category,
                      delta: _normalizedDelta,
                      progress: _normalizedProgress,
                      split: _split,
                      accentColor: scheme.primary,
                      borderColor: scheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                  const Positioned(
                    left: 8,
                    top: 8,
                    child: _PlateBadge(label: 'Before'),
                  ),
                  const Positioned(
                    right: 8,
                    top: 8,
                    child: _PlateBadge(label: 'After'),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Drag the divider across the frame to compare Before & After',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

class _PlateBadge extends StatelessWidget {
  const _PlateBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.56),
        borderRadius: Radii.pillAll,
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.2),
          width: 0.75,
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

class _DarkroomPlatePainter extends CustomPainter {
  const _DarkroomPlatePainter({
    required this.guideId,
    required this.category,
    required this.delta,
    required this.progress,
    required this.split,
    required this.accentColor,
    required this.borderColor,
  });

  final String guideId;
  final ToolCategory category;
  final double delta;
  final double progress;
  final double split;
  final Color accentColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final splitX = (size.width * split).clamp(1.0, size.width - 1.0);

    // Left side: Before (neutral)
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, splitX, size.height));
    _paintScene(canvas, size, applyEffect: false);
    canvas.restore();

    // Right side: After (tool effect applied)
    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(splitX, 0, size.width - splitX, size.height),
    );
    _paintScene(canvas, size, applyEffect: true);
    canvas.restore();

    // Split divider + grab handle
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = 1.5;
    canvas.drawLine(
      Offset(splitX, 0),
      Offset(splitX, size.height),
      linePaint,
    );
    canvas.drawCircle(
      Offset(splitX, size.height * 0.5),
      9,
      Paint()..color = accentColor,
    );
    canvas.drawCircle(
      Offset(splitX, size.height * 0.5),
      9,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(Radii.md),
      ),
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  void _paintScene(Canvas canvas, Size size, {required bool applyEffect}) {
    final id = guideId.toLowerCase();
    final d = applyEffect ? delta : 0.0;
    final p = applyEffect ? progress : 0.0;

    // 1. Sky gradient (responds to exposure, highlights, temp, tint, dehaze)
    var skyTop = const Color(0xFF1F3C63);
    var skyHorizon = const Color(0xFF7CA7C9);
    if (applyEffect) {
      if (id.contains('temp') || id.contains('wb') || id.contains('white')) {
        skyTop = Color.lerp(skyTop, d >= 0 ? const Color(0xFF6B4E24) : const Color(0xFF10356B), d.abs() * 0.75)!;
        skyHorizon = Color.lerp(skyHorizon, d >= 0 ? const Color(0xFFE0B46C) : const Color(0xFF4C8DFF), d.abs() * 0.75)!;
      } else if (id.contains('tint')) {
        skyTop = Color.lerp(skyTop, d >= 0 ? const Color(0xFF5D2658) : const Color(0xFF1E5739), d.abs() * 0.65)!;
        skyHorizon = Color.lerp(skyHorizon, d >= 0 ? const Color(0xFFD68CC9) : const Color(0xFF7DD3A2), d.abs() * 0.65)!;
      } else if (id.contains('exposure') || id.contains('whites')) {
        skyTop = _shiftBrightness(skyTop, d * 0.42);
        skyHorizon = _shiftBrightness(skyHorizon, d * 0.42);
      } else if (id.contains('highlight')) {
        skyHorizon = _shiftBrightness(skyHorizon, d * 0.38);
      } else if (id.contains('dehaze')) {
        skyTop = Color.lerp(skyTop, d >= 0 ? const Color(0xFF0E274A) : const Color(0xFF9EB3C8), d.abs() * 0.7)!;
        skyHorizon = Color.lerp(skyHorizon, d >= 0 ? const Color(0xFF4C7FA8) : const Color(0xFFC8D4E0), d.abs() * 0.7)!;
      } else if (id.contains('contrast') || id.contains('clarity')) {
        skyTop = _shiftBrightness(skyTop, -d * 0.16);
        skyHorizon = _shiftBrightness(skyHorizon, d * 0.14);
      } else if (id.contains('vibrance') || id.contains('saturation')) {
        skyTop = _shiftSaturation(skyTop, d * 0.65);
        skyHorizon = _shiftSaturation(skyHorizon, d * 0.65);
      }
    }

    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [skyTop, skyHorizon],
        ).createShader(Offset.zero & size),
    );

    // 2. Sun / specular bokeh orbs (demonstrates Lens Blur bokeh & halation/bloom)
    final orbRadius = (applyEffect && (id.contains('blur') || id.contains('bokeh')))
        ? 6.0 + p * 14.0
        : 6.5;
    final orbAlpha = (applyEffect && (id.contains('blur') || id.contains('bokeh')))
        ? (0.9 - p * 0.48).clamp(0.32, 0.92)
        : 0.9;
    final orbPositions = [
      Offset(size.width * 0.24, size.height * 0.28),
      Offset(size.width * 0.36, size.height * 0.21),
      Offset(size.width * 0.76, size.height * 0.26),
      Offset(size.width * 0.86, size.height * 0.37),
    ];
    for (final pos in orbPositions) {
      if (applyEffect && (id.contains('halation') || id.contains('bloom'))) {
        canvas.drawCircle(
          pos,
          orbRadius + 10 * p,
          Paint()
            ..color = (id.contains('halation')
                    ? const Color(0xFFFF4D2E)
                    : const Color(0xFFFFE7B8))
                .withValues(alpha: 0.48 * p)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      }
      final orbPaint = Paint()
        ..color = const Color(0xFFFFE3A3).withValues(alpha: orbAlpha);
      if (applyEffect && (id.contains('blur') || id.contains('bokeh')) && p > 0.05) {
        orbPaint.maskFilter = MaskFilter.blur(BlurStyle.normal, p * 4.5);
      }
      canvas.drawCircle(pos, orbRadius, orbPaint);
    }

    // 3. Distant ridge + foreground shadow slope (demonstrates shadows/blacks/contrast)
    var ridgeColor = const Color(0xFF2D465E);
    var fgColor = const Color(0xFF141B24);
    if (applyEffect) {
      if (id.contains('shadow') || id.contains('black')) {
        fgColor = _shiftBrightness(fgColor, d * 0.34);
        ridgeColor = _shiftBrightness(ridgeColor, d * 0.20);
      } else if (id.contains('exposure')) {
        fgColor = _shiftBrightness(fgColor, d * 0.32);
        ridgeColor = _shiftBrightness(ridgeColor, d * 0.35);
      } else if (id.contains('contrast')) {
        fgColor = _shiftBrightness(fgColor, -d * 0.14);
      } else if (id.contains('temp')) {
        ridgeColor = Color.lerp(ridgeColor, d >= 0 ? const Color(0xFF5D462C) : const Color(0xFF223E66), d.abs() * 0.55)!;
      } else if (id.contains('vibrance') || id.contains('saturation')) {
        ridgeColor = _shiftSaturation(ridgeColor, d * 0.6);
      }
    }

    final ridgePath = Path()
      ..moveTo(0, size.height * 0.64)
      ..lineTo(size.width * 0.28, size.height * 0.44)
      ..lineTo(size.width * 0.54, size.height * 0.58)
      ..lineTo(size.width * 0.80, size.height * 0.40)
      ..lineTo(size.width, size.height * 0.55)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(ridgePath, Paint()..color = ridgeColor);

    final fgPath = Path()
      ..moveTo(0, size.height * 0.78)
      ..quadraticBezierTo(
        size.width * 0.45,
        size.height * 0.66,
        size.width,
        size.height * 0.75,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(fgPath, Paint()..color = fgColor);

    // 4. Crisp foreground subject silhouette (stays sharp during Lens Blur)
    final subjectCenter = Offset(size.width * 0.56, size.height * 0.76);
    final subjectColor = applyEffect && id.contains('exposure')
        ? _shiftBrightness(const Color(0xFFD49A6A), d * 0.25)
        : const Color(0xFFD49A6A);
    canvas.drawCircle(
      subjectCenter.translate(0, -18),
      10,
      Paint()..color = subjectColor,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: subjectCenter, width: 32, height: 22),
        const Radius.circular(11),
      ),
      Paint()..color = const Color(0xFF3A4D66),
    );

    // 5. Sharpen / Texture / Clarity micro-edge accent
    if (applyEffect &&
        (id.contains('sharpen') || id.contains('texture') || id.contains('clarity')) &&
        d.abs() > 0.05) {
      canvas.drawCircle(
        subjectCenter.translate(0, -18),
        10.5,
        Paint()
          ..color = Colors.white.withValues(alpha: (d.abs() * 0.35).clamp(0.0, 0.45))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }

    // 6. Vignette radial corner shading
    if (applyEffect && id.contains('vignette')) {
      final vigAlpha = (d.abs() * 0.72).clamp(0.0, 0.8);
      final vigColor = d <= 0
          ? Colors.black.withValues(alpha: vigAlpha)
          : Colors.white.withValues(alpha: vigAlpha * 0.6);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = RadialGradient(
            radius: 0.78,
            colors: [Colors.transparent, vigColor],
            stops: const [0.45, 1.0],
          ).createShader(Offset.zero & size),
      );
    }

    // 7. Film grain / denoise texture dots
    if (applyEffect && (id.contains('grain') || id.contains('denoise'))) {
      final strength = id.contains('grain') ? p : (1.0 - p) * 0.45;
      final dotPaint = Paint()
        ..color = Colors.white.withValues(alpha: (strength * 0.22).clamp(0.0, 0.28));
      final rng = math.Random(42);
      for (var i = 0; i < 65; i++) {
        canvas.drawCircle(
          Offset(rng.nextDouble() * size.width, rng.nextDouble() * size.height),
          0.9,
          dotPaint,
        );
      }
    }
  }

  Color _shiftBrightness(Color c, double delta) {
    if (delta >= 0) {
      return Color.lerp(c, Colors.white, delta.clamp(0.0, 0.85))!;
    }
    return Color.lerp(c, Colors.black, (-delta).clamp(0.0, 0.85))!;
  }

  Color _shiftSaturation(Color c, double delta) {
    final hsl = HSLColor.fromColor(c);
    final nextSat = (hsl.saturation + delta * 0.5).clamp(0.0, 1.0);
    return hsl.withSaturation(nextSat).toColor();
  }

  @override
  bool shouldRepaint(covariant _DarkroomPlatePainter old) =>
      old.guideId != guideId ||
      old.delta != delta ||
      old.progress != progress ||
      old.split != split;
}
