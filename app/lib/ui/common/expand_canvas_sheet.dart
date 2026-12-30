import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../engine/engine.dart';
import 'pro_controls.dart';

enum _ExpandAspectPreset {
  uniform('Uniform', null),
  square('1:1', 1.0),
  portrait45('4:5', 4.0 / 5.0),
  landscape169('16:9', 16.0 / 9.0),
  story916('9:16', 9.0 / 16.0),
  classic32('3:2', 3.0 / 2.0),
  classic43('4:3', 4.0 / 3.0),
  cinema219('21:9', 21.0 / 9.0);

  const _ExpandAspectPreset(this.label, this.ratio);
  final String label;
  final double? ratio;
}

/// Interactive bottom sheet for content-aware canvas expansion with aspect
/// ratio targeting, anchor alignment, per-side margins, and border clarity.
class ExpandCanvasSheet extends ConsumerStatefulWidget {
  const ExpandCanvasSheet({
    super.key,
    required this.rgba,
    required this.width,
    required this.height,
    this.onExpanded,
  });

  final Uint8List rgba;
  final int width;
  final int height;
  final void Function(Uint8List expandedRgba, int newWidth, int newHeight)?
      onExpanded;

  @override
  ConsumerState<ExpandCanvasSheet> createState() => _ExpandCanvasSheetState();
}

class _ExpandCanvasSheetState extends ConsumerState<ExpandCanvasSheet> {
  int _modeIndex = 0; // 0: Smart, 1: White, 2: Black, 3: Reflect
  _ExpandAspectPreset _aspect = _ExpandAspectPreset.uniform;
  double _paddingPercent = 15.0; // 0..50% for Uniform / extra margin
  double _clarity = 0.65; // 0.0 (soft diffusion) .. 1.0 (crisp detail)
  int _anchor = 1; // 0: Start (Top/Left), 1: Center, 2: End (Bottom/Right)
  bool _perSideMode = false;
  double _leftPct = 15.0;
  double _topPct = 15.0;
  double _rightPct = 15.0;
  double _bottomPct = 15.0;
  bool _isProcessing = false;
  String? _errorMessage;

  ({int left, int top, int right, int bottom}) _computePadding() {
    if (_perSideMode) {
      return (
        left: (widget.width * (_leftPct / 100.0)).round(),
        top: (widget.height * (_topPct / 100.0)).round(),
        right: (widget.width * (_rightPct / 100.0)).round(),
        bottom: (widget.height * (_bottomPct / 100.0)).round(),
      );
    }

    final targetRatio = _aspect.ratio;
    if (targetRatio == null) {
      final padW = (widget.width * (_paddingPercent / 100.0)).round();
      final padH = (widget.height * (_paddingPercent / 100.0)).round();
      return (left: padW, top: padH, right: padW, bottom: padH);
    }

    final w = widget.width.toDouble();
    final h = widget.height.toDouble();
    final currentRatio = w / h;
    int totalPadW = 0;
    int totalPadH = 0;
    if (targetRatio > currentRatio) {
      totalPadW = ((h * targetRatio) - w).round().clamp(0, widget.width * 4);
    } else if (targetRatio < currentRatio) {
      totalPadH = ((w / targetRatio) - h).round().clamp(0, widget.height * 4);
    }

    final left = switch (_anchor) {
      0 => 0,
      2 => totalPadW,
      _ => totalPadW ~/ 2,
    };
    final right = totalPadW - left;
    final top = switch (_anchor) {
      0 => 0,
      2 => totalPadH,
      _ => totalPadH ~/ 2,
    };
    final bottom = totalPadH - top;
    return (left: left, top: top, right: right, bottom: bottom);
  }

  Future<void> _apply() async {
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      final pad = _computePadding();

      final out = await AxEngine.expandCanvas(
        rgba: widget.rgba,
        width: widget.width,
        height: widget.height,
        padLeft: pad.left,
        padTop: pad.top,
        padRight: pad.right,
        padBottom: pad.bottom,
        mode: _modeIndex,
        clarity: _clarity,
      );

      final newW = widget.width + pad.left + pad.right;
      final newH = widget.height + pad.top + pad.bottom;

      if (mounted) {
        widget.onExpanded?.call(out, newW, newH);
        Navigator.of(context).pop();
      }
    } catch (e, st) {
      axLog(
        LogDomain.engine,
        'Expand canvas failed: $e',
        level: LogLevel.error,
        error: e.toString(),
        stack: st.toString(),
      );
      if (mounted) {
        setState(() {
          _errorMessage = e.toString();
          _isProcessing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pad = _computePadding();
    final newW = widget.width + pad.left + pad.right;
    final newH = widget.height + pad.top + pad.bottom;

    return Container(
      padding: const EdgeInsets.all(Insets.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Expand Canvas',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '${widget.width} × ${widget.height} → $newW × $newH',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Insets.md),
              Text(
                'Target Aspect Ratio',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: Insets.xs),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final preset in _ExpandAspectPreset.values) ...[
                      ChoiceChip(
                        label: Text(preset.label),
                        selected: !_perSideMode && _aspect == preset,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          setState(() {
                            _perSideMode = false;
                            _aspect = preset;
                          });
                        },
                      ),
                      const SizedBox(width: Insets.xs),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: Insets.md),
              Text(
                'Expansion Mode',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: Insets.xs),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Smart')),
                  ButtonSegment(value: 1, label: Text('White')),
                  ButtonSegment(value: 2, label: Text('Black')),
                  ButtonSegment(value: 3, label: Text('Reflect')),
                ],
                selected: {_modeIndex},
                onSelectionChanged: (selected) {
                  setState(() => _modeIndex = selected.first);
                },
              ),
              const SizedBox(height: Insets.md),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Per-side Margins',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Switch.adaptive(
                    value: _perSideMode,
                    onChanged: (v) => setState(() => _perSideMode = v),
                  ),
                ],
              ),
              if (_perSideMode) ...[
                _MarginSliderRow(
                  label: 'Left (${_leftPct.round()}%)',
                  value: _leftPct,
                  onChanged: (v) => setState(() => _leftPct = v),
                ),
                _MarginSliderRow(
                  label: 'Top (${_topPct.round()}%)',
                  value: _topPct,
                  onChanged: (v) => setState(() => _topPct = v),
                ),
                _MarginSliderRow(
                  label: 'Right (${_rightPct.round()}%)',
                  value: _rightPct,
                  onChanged: (v) => setState(() => _rightPct = v),
                ),
                _MarginSliderRow(
                  label: 'Bottom (${_bottomPct.round()}%)',
                  value: _bottomPct,
                  onChanged: (v) => setState(() => _bottomPct = v),
                ),
              ] else if (_aspect == _ExpandAspectPreset.uniform) ...[
                _MarginSliderRow(
                  label: 'Margin Size (${_paddingPercent.round()}%)',
                  value: _paddingPercent,
                  min: 5.0,
                  max: 50.0,
                  defaultValue: 15.0,
                  onChanged: (v) =>
                      setState(() => _paddingPercent = (v / 5).round() * 5.0),
                ),
              ] else ...[
                const SizedBox(height: Insets.xs),
                Text(
                  'Subject Anchor',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: Insets.xs),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Top / Left')),
                    ButtonSegment(value: 1, label: Text('Center')),
                    ButtonSegment(value: 2, label: Text('Bottom / Right')),
                  ],
                  selected: {_anchor},
                  onSelectionChanged: (s) => setState(() => _anchor = s.first),
                ),
              ],
              if (_modeIndex == 0) ...[
                const SizedBox(height: Insets.sm),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Border Clarity (${(_clarity * 100).round()}%)',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: ProScrubTrack(
                        value: _clarity * 100.0,
                        min: 0.0,
                        max: 100.0,
                        defaultValue: 65.0,
                        onChanged: (v) =>
                            setState(() => _clarity = (v / 100.0).clamp(0.0, 1.0)),
                      ),
                    ),
                  ],
                ),
              ],
              if (_errorMessage != null) ...[
                const SizedBox(height: Insets.sm),
                Text(
                  _errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ],
              const SizedBox(height: Insets.md),
              FilledButton.icon(
                onPressed: _isProcessing ? null : _apply,
                icon: _isProcessing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.aspect_ratio_outlined),
                label: Text(_isProcessing ? 'Expanding…' : 'Expand Canvas'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MarginSliderRow extends StatelessWidget {
  const _MarginSliderRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0.0,
    this.max = 50.0,
    this.defaultValue = 15.0,
  });

  final String label;
  final double value;
  final ValueChanged<double> onChanged;
  final double min;
  final double max;
  final double defaultValue;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        Expanded(
          flex: 2,
          child: ProScrubTrack(
            value: value.clamp(min, max),
            min: min,
            max: max,
            defaultValue: defaultValue,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}
