import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../src/rust/api/histogram.dart';

enum ScopeMode {
  histogram('HIST'),
  lumaWaveform('WAVE'),
  rgbParade('PARADE'),
  vectorscope('VEC');

  const ScopeMode(this.shortLabel);
  final String shortLabel;

  ScopeMode next() => ScopeMode.values[(index + 1) % ScopeMode.values.length];
}

class ScopeModeController extends Notifier<ScopeMode> {
  @override
  ScopeMode build() => ScopeMode.histogram;

  void cycle() => state = state.next();
  void setMode(ScopeMode mode) => state = mode;
}

final scopeModeProvider = NotifierProvider<ScopeModeController, ScopeMode>(
  ScopeModeController.new,
);

class ScopesController extends Notifier<BroadcastScopes?> {
  @override
  BroadcastScopes? build() => null;

  void publish(BroadcastScopes? value) => state = value;
}

final scopesProvider = NotifierProvider<ScopesController, BroadcastScopes?>(
  ScopesController.new,
);

/// Broadcast-grade Luma Waveform, RGB Parade, and Rec.709 Vectorscope widget.
class ScopesView extends StatelessWidget {
  const ScopesView({
    super.key,
    required this.scopes,
    required this.mode,
    this.height = 72,
  });

  final BroadcastScopes scopes;
  final ScopeMode mode;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: switch (mode) {
          ScopeMode.lumaWaveform => _GridScopePainter(
              cols: scopes.cols,
              rows: scopes.rows,
              planes: [(scopes.lumaWaveform, const Color(0xFFEAEFF7))],
              paradeSplit: false,
            ),
          ScopeMode.rgbParade => _GridScopePainter(
              cols: scopes.cols,
              rows: scopes.rows,
              planes: [
                (scopes.rParade, const Color(0xFFFF5252)),
                (scopes.gParade, const Color(0xFF69F0AE)),
                (scopes.bParade, const Color(0xFF448AFF)),
              ],
              paradeSplit: true,
            ),
          ScopeMode.vectorscope => _VectorscopePainter(
              data: scopes.vectorscope,
              dim: 32,
            ),
          ScopeMode.histogram => _GridScopePainter(
              cols: scopes.cols,
              rows: scopes.rows,
              planes: [(scopes.lumaWaveform, const Color(0xFFEAEFF7))],
              paradeSplit: false,
            ),
        },
      ),
    );
  }
}

class _GridScopePainter extends CustomPainter {
  const _GridScopePainter({
    required this.cols,
    required this.rows,
    required this.planes,
    required this.paradeSplit,
  });

  final int cols;
  final int rows;
  final List<(Uint8List, Color)> planes;
  final bool paradeSplit;

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle 25/50/75 IRE graticule
    final gridPaint = Paint()
      ..color = const Color(0x22FFFFFF)
      ..strokeWidth = 0.7;
    for (final f in [0.25, 0.5, 0.75]) {
      final y = size.height * f;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    if (cols <= 0 || rows <= 0) return;

    final bandW = paradeSplit ? size.width / planes.length : size.width;
    final cellW = bandW / cols;
    final cellH = size.height / rows;
    final paint = Paint()..style = PaintingStyle.fill;

    for (var pIdx = 0; pIdx < planes.length; pIdx++) {
      final (data, baseColor) = planes[pIdx];
      final xOffset = paradeSplit ? pIdx * bandW : 0.0;
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          final idx = r * cols + c;
          if (idx >= data.length) continue;
          final v = data[idx];
          if (v == 0) continue;
          paint.color = baseColor.withValues(alpha: (v / 255.0).clamp(0.12, 0.95));
          canvas.drawRect(
            Rect.fromLTWH(xOffset + c * cellW, r * cellH, cellW + 0.4, cellH + 0.4),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_GridScopePainter old) =>
      old.planes != planes || old.paradeSplit != paradeSplit;
}

class _VectorscopePainter extends CustomPainter {
  const _VectorscopePainter({required this.data, required this.dim});

  final Uint8List data;
  final int dim;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.min(size.width, size.height) * 0.46;
    final center = Offset(size.width / 2, size.height / 2);

    final ringPaint = Paint()
      ..color = const Color(0x30FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;
    canvas.drawCircle(center, radius, ringPaint);
    canvas.drawCircle(center, radius * 0.5, ringPaint);

    // Rec.709 skin-tone I-line (~123° in Cb/Cr plane)
    const skinAngle = -123.0 * math.pi / 180.0;
    canvas.drawLine(
      center,
      center + Offset(math.cos(skinAngle) * radius, math.sin(skinAngle) * radius),
      Paint()
        ..color = const Color(0x66FFB74D)
        ..strokeWidth = 1.0,
    );

    final cell = (radius * 2) / dim;
    final dotPaint = Paint()..style = PaintingStyle.fill;
    for (var y = 0; y < dim; y++) {
      for (var x = 0; x < dim; x++) {
        final idx = y * dim + x;
        if (idx >= data.length) continue;
        final v = data[idx];
        if (v == 0) continue;
        final nx = (x / (dim - 1)) * 2.0 - 1.0;
        final ny = (y / (dim - 1)) * 2.0 - 1.0;
        if (nx * nx + ny * ny > 1.05) continue;
        dotPaint.color = const Color(0xFF80CBC4).withValues(alpha: (v / 255.0).clamp(0.15, 0.95));
        canvas.drawCircle(
          Offset(center.dx + nx * radius, center.dy + ny * radius),
          math.max(1.2, cell * 0.55),
          dotPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_VectorscopePainter old) => old.data != data;
}
