import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';

/// A sleek, darkroom-native pill toggle (36x20dp) with crisp hairline border
/// and zero Material switch bloat.
class ProSwitch extends StatelessWidget {
  const ProSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;

  /// Accessible name of the switch. The visible label lives outside the
  /// widget, so screen readers need it passed in.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = enabled && onChanged != null;
    final dur = AppMotion.responsive(context, Durations.short3);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: active
          ? () {
              HapticFeedback.selectionClick();
              onChanged!(!value);
            }
          : null,
      child: Semantics(
        toggled: value,
        enabled: active,
        label: semanticLabel,
        child: Opacity(
          opacity: active ? 1.0 : 0.4,
          child: AnimatedContainer(
            duration: dur,
            curve: Easing.standard,
            width: 38,
            height: 22,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              borderRadius: Radii.pillAll,
              color: value
                  ? scheme.primary
                  : scheme.surfaceContainerHighest,
              border: Border.all(
                color: value
                    ? scheme.primary
                    : scheme.outlineVariant.withValues(alpha: 0.7),
                width: 0.75,
              ),
            ),
            child: AnimatedAlign(
              duration: dur,
              curve: Easing.emphasizedDecelerate,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: 15,
                height: 15,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: value ? scheme.onPrimary : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tactile darkroom toggle row replacing stock `SwitchListTile` / `CheckboxListTile`.
class ProToggleRow extends StatelessWidget {
  const ProToggleRow({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.icon,
    this.enabled = true,
    this.compact = false,
  });

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool enabled;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = enabled && onChanged != null;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? 2 : 4),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: Radii.mdAll,
          onTap: active
              ? () {
                  HapticFeedback.selectionClick();
                  onChanged!(!value);
                }
              : null,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 10 : 12,
              vertical: compact ? 7 : 10,
            ),
            decoration: ProSurface.panel(
              scheme,
              borderRadius: Radii.mdAll,
              highlighted: value && active,
              color: value && active
                  ? scheme.primary.withValues(alpha: 0.08)
                  : scheme.surfaceContainerHigh.withValues(alpha: 0.45),
            ),
            child: Row(
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: compact ? 16 : 18,
                    color: value && active
                        ? scheme.primary
                        : scheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: compact ? 12 : 13,
                          fontWeight: FontWeight.w600,
                          color: active
                              ? scheme.onSurface
                              : scheme.onSurfaceVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant.withValues(
                              alpha: active ? 0.85 : 0.45,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                ProSwitch(
                  value: value,
                  onChanged: onChanged,
                  enabled: enabled,
                  semanticLabel: title,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lightroom-style segmented pill selector replacing stock `DropdownButton`
/// and bulky `SegmentedButton`.
class ProSegmentBar<T> extends StatelessWidget {
  const ProSegmentBar({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.enabled = true,
  });

  final List<(T value, String label)> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dur = AppMotion.responsive(context, Durations.short2);

    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: Radii.mdAll,
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.55),
            width: 0.75,
          ),
        ),
        child: Row(
          children: [
            for (final (val, label) in options)
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: enabled
                      ? () {
                          if (val != selected) {
                            HapticFeedback.selectionClick();
                            onSelected(val);
                          }
                        }
                      : null,
                  child: AnimatedContainer(
                    duration: dur,
                    curve: Easing.standard,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: val == selected
                          ? scheme.primary.withValues(alpha: 0.18)
                          : Colors.transparent,
                      borderRadius: Radii.smAll,
                      border: Border.all(
                        color: val == selected
                            ? scheme.primary.withValues(alpha: 0.75)
                            : Colors.transparent,
                        width: 0.75,
                      ),
                    ),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            val == selected ? FontWeight.w700 : FontWeight.w500,
                        color: val == selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bespoke, GPU-friendly precision scrub track (no software blur overhead),
/// with center neutral detent, optional gradient rail, and double-tap reset.
class ProScrubTrack extends StatefulWidget {
  const ProScrubTrack({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.defaultValue = 0.0,
    this.onChangeStart,
    this.onChangeEnd,
    this.onReset,
    this.trackGradient,
    this.accentColor,
    this.height = 30,
    this.semanticLabel,
  });

  final double value;
  final double min;
  final double max;
  final double defaultValue;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeStart;
  final ValueChanged<double>? onChangeEnd;
  final VoidCallback? onReset;
  final Gradient? trackGradient;
  final Color? accentColor;
  final double height;

  /// Accessible name of the track. The visible label lives outside the
  /// widget, so screen readers need it passed in.
  final String? semanticLabel;

  @override
  State<ProScrubTrack> createState() => _ProScrubTrackState();
}

class _ProScrubTrackState extends State<ProScrubTrack> {
  bool _dragging = false;
  double _dragValue = 0.0;

  double get _span => (widget.max - widget.min).abs() < 1e-9
      ? 1.0
      : (widget.max - widget.min);

  double _fraction(double v) =>
      ((v - widget.min) / _span).clamp(0.0, 1.0);

  /// Step used by the accessibility increase/decrease actions. It matches the
  /// tap-to-nudge step so the gesture and the screen reader agree.
  double get _step => _span * 0.04;

  void _nudge(double direction) {
    final next = (widget.value + direction * _step).clamp(widget.min, widget.max);
    HapticFeedback.selectionClick();
    widget.onChanged(next);
    widget.onChangeEnd?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final clamped = widget.value.clamp(widget.min, widget.max);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.clamp(1.0, double.infinity);
        return Semantics(
          slider: true,
          label: widget.semanticLabel,
          value: _formatValue(clamped),
          onIncrease: () => _nudge(1),
          onDecrease: () => _nudge(-1),
          increasedValue: _formatValue(
            (clamped + _step).clamp(widget.min, widget.max),
          ),
          decreasedValue: _formatValue(
            (clamped - _step).clamp(widget.min, widget.max),
          ),
          child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: () {
            HapticFeedback.selectionClick();
            if (widget.onReset != null) {
              widget.onReset!();
            } else {
              widget.onChanged(widget.defaultValue);
              widget.onChangeEnd?.call(widget.defaultValue);
            }
          },
          onTapUp: (d) {
            final thumbX = _fraction(clamped) * width;
            final step = _span * 0.04;
            final next = (clamped + (d.localPosition.dx < thumbX ? -step : step))
                .clamp(widget.min, widget.max);
            HapticFeedback.selectionClick();
            widget.onChanged(next);
            widget.onChangeEnd?.call(next);
          },
          onHorizontalDragStart: (_) {
            setState(() => _dragging = true);
            _dragValue = clamped;
            widget.onChangeStart?.call(clamped);
          },
          onHorizontalDragUpdate: (d) {
            final nextRaw = (_dragValue + (d.delta.dx / width) * _span)
                .clamp(widget.min, widget.max);
            _dragValue = nextRaw;
            final snapThreshold = _span * 0.006;
            final effective =
                (nextRaw - widget.defaultValue).abs() < snapThreshold
                    ? widget.defaultValue
                    : nextRaw;
            widget.onChanged(effective);
          },
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onChangeEnd?.call(_dragValue);
          },
          onHorizontalDragCancel: () {
            setState(() => _dragging = false);
            widget.onChangeEnd?.call(_dragValue);
          },
          child: SizedBox(
            height: widget.height,
            child: RepaintBoundary(
              child: CustomPaint(
                size: Size(width, widget.height),
                painter: _ProScrubPainter(
                  fraction: _fraction(clamped),
                  neutralFraction: _fraction(widget.defaultValue),
                  hasNeutralDetent:
                      widget.defaultValue > widget.min &&
                      widget.defaultValue < widget.max,
                  isModified: (clamped - widget.defaultValue).abs() > 1e-4,
                  isDragging: _dragging,
                  scheme: scheme,
                  accent: widget.accentColor ?? scheme.primary,
                  gradient: widget.trackGradient,
                ),
              ),
            ),
          ),
          ),
        );
      },
    );
  }
}

/// Formats a scrub value the way the visible readout does.
String _formatValue(double v) => '${v >= 0 ? '+' : ''}${v.toStringAsFixed(2)}';

class _ProScrubPainter extends CustomPainter {
  const _ProScrubPainter({
    required this.fraction,
    required this.neutralFraction,
    required this.hasNeutralDetent,
    required this.isModified,
    required this.isDragging,
    required this.scheme,
    required this.accent,
    this.gradient,
  });

  final double fraction;
  final double neutralFraction;
  final bool hasNeutralDetent;
  final bool isModified;
  final bool isDragging;
  final ColorScheme scheme;
  final Color accent;
  final Gradient? gradient;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const trackH = 3.0;
    final railRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, cy - trackH / 2, size.width, trackH),
      const Radius.circular(trackH / 2),
    );

    if (gradient != null) {
      canvas.drawRRect(
        railRect,
        Paint()..shader = gradient!.createShader(railRect.outerRect),
      );
    } else {
      canvas.drawRRect(
        railRect,
        Paint()..color = scheme.onSurface.withValues(alpha: 0.14),
      );
    }

    if (hasNeutralDetent) {
      final nx = neutralFraction * size.width;
      canvas.drawLine(
        Offset(nx, cy - 6),
        Offset(nx, cy + 6),
        Paint()
          ..color = scheme.onSurfaceVariant.withValues(alpha: 0.65)
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round,
      );
    }

    if (gradient == null) {
      final start = hasNeutralDetent
          ? (fraction < neutralFraction ? fraction : neutralFraction)
          : 0.0;
      final end = hasNeutralDetent
          ? (fraction > neutralFraction ? fraction : neutralFraction)
          : fraction;
      if ((end - start).abs() > 0.001) {
        canvas.drawLine(
          Offset(start * size.width, cy),
          Offset(end * size.width, cy),
          Paint()
            ..color = accent
            ..strokeWidth = trackH
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    final thumbX = (fraction * size.width).clamp(6.0, size.width - 6.0);
    final radius = isDragging ? 8.5 : 6.5;

    if (isDragging) {
      canvas.drawCircle(
        Offset(thumbX, cy),
        14.0,
        Paint()..color = accent.withValues(alpha: 0.18),
      );
    }

    // Crisp studio thumb (zero expensive MaskFilter.blur)
    canvas.drawCircle(
      Offset(thumbX, cy),
      radius,
      Paint()..color = scheme.surfaceContainerLowest,
    );
    canvas.drawCircle(
      Offset(thumbX, cy),
      radius,
      Paint()
        ..color = isModified ? accent : scheme.onSurface
        ..style = PaintingStyle.stroke
        ..strokeWidth = isDragging ? 2.2 : 1.75,
    );
    if (isModified) {
      canvas.drawCircle(
        Offset(thumbX, cy),
        2.2,
        Paint()..color = accent,
      );
    }
  }

  @override
  bool shouldRepaint(_ProScrubPainter old) =>
      old.fraction != fraction ||
      old.neutralFraction != neutralFraction ||
      old.isModified != isModified ||
      old.isDragging != isDragging ||
      old.accent != accent ||
      old.scheme != scheme;
}
