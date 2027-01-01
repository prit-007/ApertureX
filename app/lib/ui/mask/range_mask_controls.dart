import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../edit/mask_range.dart';

enum _RangeHandle { minFeather, minCore, maxCore, maxFeather }

/// 4-handle smoothstep visual range bar overlaid on a mini-histogram
/// (`[minFeather, minCore, maxCore, maxFeather]`) for Luminance and Depth Range masks.
class RangeMaskControls extends StatefulWidget {
  const RangeMaskControls({
    super.key,
    required this.isDepth,
    required this.lo,
    required this.hi,
    required this.feather,
    this.useDepthMap = true,
    this.histogram,
    required this.onRangeChanged,
    this.onFeatherChanged,
    this.onScrubStart,
    this.onScrubEnd,
    this.onUseDepthMapChanged,
  });

  final bool isDepth;
  final double lo;
  final double hi;
  final double feather;
  final bool useDepthMap;
  final List<double>? histogram;
  final void Function(double lo, double hi) onRangeChanged;
  final ValueChanged<double>? onFeatherChanged;
  final VoidCallback? onScrubStart;
  final VoidCallback? onScrubEnd;
  final ValueChanged<bool>? onUseDepthMapChanged;

  @override
  State<RangeMaskControls> createState() => _RangeMaskControlsState();
}

class _RangeMaskControlsState extends State<RangeMaskControls> {
  _RangeHandle? _activeHandle;

  static const List<double> _defaultHistogram = <double>[
    0.15, 0.25, 0.35, 0.52, 0.70, 0.85, 0.92, 0.88,
    0.76, 0.64, 0.58, 0.68, 0.80, 0.72, 0.50, 0.34,
    0.26, 0.20, 0.14, 0.10,
  ];

  void _handleDrag(double localX, double width) {
    if (width <= 1.0 || _activeHandle == null) return;
    final x = (localX / width).clamp(0.0, 1.0);
    final safeLo = widget.lo.clamp(0.0, 1.0);
    final safeHi = widget.hi.clamp(safeLo, 1.0);
    final f = widget.feather.clamp(0.001, 0.5);

    switch (_activeHandle!) {
      case _RangeHandle.minCore:
        widget.onRangeChanged(x.clamp(0.0, safeHi), safeHi);
      case _RangeHandle.maxCore:
        widget.onRangeChanged(safeLo, x.clamp(safeLo, 1.0));
      case _RangeHandle.minFeather:
        final newF = (safeLo - x).clamp(0.005, 0.5);
        widget.onFeatherChanged?.call(newF);
      case _RangeHandle.maxFeather:
        final newF = (x - safeHi).clamp(0.005, 0.5);
        widget.onFeatherChanged?.call(newF);
    }
    if (f < 0) {} // keep analyzer clean
  }

  _RangeHandle _pickNearest(double localX, double width) {
    final safeLo = widget.lo.clamp(0.0, 1.0);
    final safeHi = widget.hi.clamp(safeLo, 1.0);
    final f = widget.feather.clamp(0.001, 0.5);
    final minF = (safeLo - f).clamp(0.0, safeLo);
    final maxF = (safeHi + f).clamp(safeHi, 1.0);
    final x = (localX / width).clamp(0.0, 1.0);

    final candidates = <(_RangeHandle, double)>[
      (_RangeHandle.minFeather, (x - minF).abs()),
      (_RangeHandle.minCore, (x - safeLo).abs()),
      (_RangeHandle.maxCore, (x - safeHi).abs()),
      (_RangeHandle.maxFeather, (x - maxF).abs()),
    ];
    candidates.sort((a, b) => a.$2.compareTo(b.$2));
    return candidates.first.$1;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final safeLo = widget.lo.clamp(0.0, 1.0);
    final safeHi = widget.hi.clamp(safeLo, 1.0);
    final f = widget.feather.clamp(0.001, 0.5);
    final minF = (safeLo - f).clamp(0.0, safeLo);
    final maxF = (safeHi + f).clamp(safeHi, 1.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.isDepth)
          SwitchListTile(
            key: const Key('range-mask-depth-toggle'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Use Depth Map'),
            value: widget.useDepthMap,
            onChanged: widget.onUseDepthMapChanged,
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                widget.isDepth
                    ? 'Depth Range (${safeLo.toStringAsFixed(2)} – ${safeHi.toStringAsFixed(2)})'
                    : 'Luminance Range (${safeLo.toStringAsFixed(2)} – ${safeHi.toStringAsFixed(2)})',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              'Feather ${(f * 100).round()}%',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = math.max(constraints.maxWidth, 60.0);
            const barH = 44.0;
            return GestureDetector(
              key: const Key('range-mask-slider'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) {
                widget.onScrubStart?.call();
                _activeHandle = _pickNearest(d.localPosition.dx, width);
                _handleDrag(d.localPosition.dx, width);
              },
              onHorizontalDragUpdate: (d) => _handleDrag(d.localPosition.dx, width),
              onHorizontalDragEnd: (_) {
                _activeHandle = null;
                widget.onScrubEnd?.call();
              },
              child: SizedBox(
                width: width,
                height: barH,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: CustomPaint(
                          painter: _RangeHistogramPainter(
                            bins: widget.histogram ?? _defaultHistogram,
                            minFeather: minF,
                            minCore: safeLo,
                            maxCore: safeHi,
                            maxFeather: maxF,
                            accent: scheme.primary,
                            surface: scheme.surfaceContainerHighest,
                          ),
                        ),
                      ),
                    ),
                    _buildHandle(
                      key: const Key('range-mask-min-feather'),
                      pos: minF * width,
                      color: scheme.primary.withValues(alpha: 0.7),
                      isCore: false,
                      barH: barH,
                    ),
                    _buildHandle(
                      key: const Key('range-mask-min-core'),
                      pos: safeLo * width,
                      color: scheme.primary,
                      isCore: true,
                      barH: barH,
                    ),
                    _buildHandle(
                      key: const Key('range-mask-max-core'),
                      pos: safeHi * width,
                      color: scheme.primary,
                      isCore: true,
                      barH: barH,
                    ),
                    _buildHandle(
                      key: const Key('range-mask-max-feather'),
                      pos: maxF * width,
                      color: scheme.primary.withValues(alpha: 0.7),
                      isCore: false,
                      barH: barH,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildHandle({
    required Key key,
    required double pos,
    required Color color,
    required bool isCore,
    required double barH,
  }) {
    final w = isCore ? 10.0 : 8.0;
    return Positioned(
      left: (pos - w / 2).clamp(0.0, double.infinity),
      top: isCore ? 4 : 10,
      height: isCore ? barH - 8 : barH - 20,
      width: w,
      child: Container(
        key: key,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: Colors.white, width: 1.2),
        ),
      ),
    );
  }
}

class _RangeHistogramPainter extends CustomPainter {
  const _RangeHistogramPainter({
    required this.bins,
    required this.minFeather,
    required this.minCore,
    required this.maxCore,
    required this.maxFeather,
    required this.accent,
    required this.surface,
  });

  final List<double> bins;
  final double minFeather;
  final double minCore;
  final double maxCore;
  final double maxFeather;
  final Color accent;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = surface.withValues(alpha: 0.65));

    // Mini-histogram bars
    if (bins.isNotEmpty) {
      final barW = size.width / bins.length;
      final barPaint = Paint()..color = Colors.white.withValues(alpha: 0.18);
      for (var i = 0; i < bins.length; i++) {
        final h = bins[i].clamp(0.0, 1.0) * (size.height - 6);
        canvas.drawRect(
          Rect.fromLTWH(i * barW + 1, size.height - h, math.max(1.0, barW - 2), h),
          barPaint,
        );
      }
    }

    // Feather + core smoothstep band overlay
    final path = Path()
      ..moveTo(minFeather * size.width, size.height)
      ..lineTo(minCore * size.width, 4)
      ..lineTo(maxCore * size.width, 4)
      ..lineTo(maxFeather * size.width, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = accent.withValues(alpha: 0.28));
    canvas.drawLine(
      Offset(minCore * size.width, 4),
      Offset(maxCore * size.width, 4),
      Paint()
        ..color = accent
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _RangeHistogramPainter old) =>
      old.minFeather != minFeather ||
      old.minCore != minCore ||
      old.maxCore != maxCore ||
      old.maxFeather != maxFeather ||
      old.bins != bins;
}

/// Helper converting [LuminanceRangeMask] / [DepthRangeMask] range state.
extension DepthRangeMaskExt on DepthRangeMask {
  RangeValues get rangeValues => RangeValues(min, max);
}
