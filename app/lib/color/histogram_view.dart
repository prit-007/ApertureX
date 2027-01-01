import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/engine.dart';
import '../src/rust/api/histogram.dart' show BroadcastScopes;
import '../viewport/exposure_assist.dart';
import 'scopes_view.dart';

/// Display mode for [HistogramView].
enum HistogramDisplayMode { histogram, lumaWaveform, rgbParade }

class HistogramDisplayModeNotifier extends Notifier<HistogramDisplayMode> {
  @override
  HistogramDisplayMode build() => HistogramDisplayMode.histogram;

  void cycle() {
    state = switch (state) {
      HistogramDisplayMode.histogram => HistogramDisplayMode.lumaWaveform,
      HistogramDisplayMode.lumaWaveform => HistogramDisplayMode.rgbParade,
      HistogramDisplayMode.rgbParade => HistogramDisplayMode.histogram,
    };
  }
}

final histogramDisplayModeProvider =
    NotifierProvider<HistogramDisplayModeNotifier, HistogramDisplayMode>(
  HistogramDisplayModeNotifier.new,
);

/// The current graded histogram, published by the canvas after each bake.
class HistogramController extends Notifier<Histogram?> {
  @override
  Histogram? build() => null;

  void publish(Histogram? value) => state = value;
}

final histogramProvider = NotifierProvider<HistogramController, Histogram?>(
  HistogramController.new,
);

/// Draws an additive RGB histogram with a luma outline and Lightroom-style
/// highlight & shadow clipping warnings (Gap 14 Pro tool).
class HistogramView extends ConsumerWidget {
  const HistogramView({super.key, required this.histogram, this.height = 64});

  final Histogram histogram;
  final double height;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final assist = ref.watch(exposureAssistProvider);
    final displayMode = ref.watch(histogramDisplayModeProvider);
    final scopes = ref.watch(scopesProvider);
    final isShadowActive =
        assist.showShadowClipping || assist.mode == ExposureAssistMode.zebras;
    final isHighlightActive =
        assist.showHighlightClipping || assist.mode == ExposureAssistMode.zebras;
    final hasShadowClip =
        histogram.luma.isNotEmpty && histogram.luma.first > 0;
    final hasHighlightClip =
        histogram.luma.isNotEmpty && histogram.luma.last > 0;

    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        children: [
          Positioned.fill(
            child: switch (displayMode) {
              HistogramDisplayMode.histogram =>
                CustomPaint(painter: _HistogramPainter(histogram)),
              HistogramDisplayMode.lumaWaveform => scopes != null
                  ? CustomPaint(
                      painter: _MiniWaveformPainter(scopes, parade: false),
                    )
                  : CustomPaint(painter: _HistogramPainter(histogram)),
              HistogramDisplayMode.rgbParade => scopes != null
                  ? CustomPaint(
                      painter: _MiniWaveformPainter(scopes, parade: true),
                    )
                  : CustomPaint(painter: _HistogramPainter(histogram)),
            },
          ),
          // Shadow clipping indicator (top-left)
          Positioned(
            left: 4,
            top: 4,
            child: GestureDetector(
              key: const Key('histogram-shadow-clipping-toggle'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                ref.read(exposureAssistProvider.notifier).toggleShadowClipping();
              },
              child: Tooltip(
                message: 'Shadow Clipping Warning (Blue)',
                child: Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isShadowActive && hasShadowClip
                        ? const Color(0xFF0288D1).withValues(alpha: 0.85)
                        : Colors.black45,
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(
                      color: isShadowActive
                          ? const Color(0xFF03A9F4)
                          : hasShadowClip
                              ? const Color(0xFF0288D1).withValues(alpha: 0.6)
                              : Colors.white24,
                      width: 1,
                    ),
                  ),
                  child: Icon(
                    Icons.arrow_drop_down,
                    size: 16,
                    color: isShadowActive || hasShadowClip
                        ? const Color(0xFF4FC3F7)
                        : Colors.white54,
                  ),
                ),
              ),
            ),
          ),
          // Scope mode cycle pill (top-center)
          Positioned(
            top: 4,
            left: 0,
            right: 0,
            child: Center(
              child: GestureDetector(
                key: const Key('histogram-scope-mode-toggle'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  HapticFeedback.selectionClick();
                  ref.read(histogramDisplayModeProvider.notifier).cycle();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.white24, width: 0.8),
                  ),
                  child: Text(
                    switch (displayMode) {
                      HistogramDisplayMode.histogram => 'HIST',
                      HistogramDisplayMode.lumaWaveform => 'LUMA',
                      HistogramDisplayMode.rgbParade => 'RGB',
                    },
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: Colors.white70,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Highlight clipping indicator (top-right)
          Positioned(
            right: 4,
            top: 4,
            child: GestureDetector(
              key: const Key('histogram-highlight-clipping-toggle'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                ref.read(exposureAssistProvider.notifier).toggleHighlightClipping();
              },
              child: Tooltip(
                message: 'Highlight Clipping Warning (Red)',
                child: Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isHighlightActive && hasHighlightClip
                        ? const Color(0xFFD32F2F).withValues(alpha: 0.85)
                        : Colors.black45,
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(
                      color: isHighlightActive
                          ? const Color(0xFFF44336)
                          : hasHighlightClip
                              ? const Color(0xFFD32F2F).withValues(alpha: 0.6)
                              : Colors.white24,
                      width: 1,
                    ),
                  ),
                  child: Icon(
                    Icons.arrow_drop_up,
                    size: 16,
                    color: isHighlightActive || hasHighlightClip
                        ? const Color(0xFFEF5350)
                        : Colors.white54,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HistogramPainter extends CustomPainter {
  _HistogramPainter(this.histogram);

  final Histogram histogram;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0A0A0B),
    );

    // Calibrated Exposure Zone graticule (Blacks / Shadows / Exposure / Highlights / Whites)
    final gridPaint = Paint()
      ..color = const Color(0x14FFFFFF)
      ..strokeWidth = 0.75;
    for (var i = 1; i <= 4; i++) {
      final gx = (i / 5) * size.width;
      canvas.drawLine(Offset(gx, 0), Offset(gx, size.height), gridPaint);
    }

    final n = histogram.luma.length;
    // Normalise by the tallest interior bin (the extreme bins are often huge
    // clipping piles and would flatten the curve).
    var maxBin = 1;
    for (final channel in [histogram.r, histogram.g, histogram.b]) {
      for (var i = 1; i < n - 1; i++) {
        if (channel[i] > maxBin) maxBin = channel[i];
      }
    }

    void channelFill(Uint32List channel, Color color) {
      final path = Path()..moveTo(0, size.height);
      for (var i = 0; i < n; i++) {
        final x = i / (n - 1) * size.width;
        final h = (channel[i] / maxBin).clamp(0.0, 1.0) * size.height;
        path.lineTo(x, size.height - h);
      }
      path
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..blendMode = BlendMode.plus,
      );
    }

    channelFill(histogram.r, const Color(0x40FF4D4D));
    channelFill(histogram.g, const Color(0x4040FF6E));
    channelFill(histogram.b, const Color(0x404D8DFF));

    // Luma outline.
    final outline = Path();
    for (var i = 0; i < n; i++) {
      final x = i / (n - 1) * size.width;
      final h = (histogram.luma[i] / maxBin).clamp(0.0, 1.0) * size.height;
      if (i == 0) {
        outline.moveTo(x, size.height - h);
      } else {
        outline.lineTo(x, size.height - h);
      }
    }
    canvas.drawPath(
      outline,
      Paint()
        ..color = const Color(0xAAFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_HistogramPainter old) => old.histogram != histogram;
}

class _MiniWaveformPainter extends CustomPainter {
  const _MiniWaveformPainter(this.scopes, {required this.parade});

  final BroadcastScopes scopes;
  final bool parade;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF0A0A0B));
    final int cols = scopes.cols;
    final int rows = scopes.rows;
    if (cols <= 0 || rows <= 0) return;

    void drawChannel(List<int> data, Color color, double xStart, double xWidth) {
      if (data.length < cols * rows) return;
      final cellW = xWidth / cols;
      final cellH = size.height / rows;
      var maxV = 1;
      for (final v in data) {
        if (v > maxV) maxV = v;
      }
      final paint = Paint();
      for (var r = 0; r < rows; r++) {
        final y = size.height - (r + 1) * cellH;
        for (var c = 0; c < cols; c++) {
          final v = data[r * cols + c];
          if (v <= 0) continue;
          final alpha = (v / maxV).clamp(0.15, 1.0);
          paint.color = color.withValues(alpha: alpha);
          canvas.drawRect(
            Rect.fromLTWH(xStart + c * cellW, y, cellW, cellH),
            paint,
          );
        }
      }
    }

    if (!parade) {
      drawChannel(scopes.lumaWaveform, const Color(0xFFE0E0E0), 0, size.width);
    } else {
      final third = size.width / 3.0;
      drawChannel(scopes.rParade, const Color(0xFFEF5350), 0, third);
      drawChannel(scopes.gParade, const Color(0xFF66BB6A), third, third);
      drawChannel(scopes.bParade, const Color(0xFF42A5F5), third * 2.0, third);
    }
  }

  @override
  bool shouldRepaint(covariant _MiniWaveformPainter old) =>
      old.scopes != scopes || old.parade != parade;
}
