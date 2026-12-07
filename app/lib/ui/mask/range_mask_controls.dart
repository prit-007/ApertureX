import 'package:material_ui/material_ui.dart';

import '../../edit/mask_range.dart';

/// UI controls for luminance and depth range masks.
class RangeMaskControls extends StatelessWidget {
  const RangeMaskControls({
    super.key,
    required this.isDepth,
    required this.lo,
    required this.hi,
    required this.feather,
    this.useDepthMap = true,
    required this.onRangeChanged,
    this.onUseDepthMapChanged,
  });

  final bool isDepth;
  final double lo;
  final double hi;
  final double feather;
  final bool useDepthMap;
  final void Function(double lo, double hi) onRangeChanged;
  final ValueChanged<bool>? onUseDepthMapChanged;

  @override
  Widget build(BuildContext context) {
    final safeLo = lo.clamp(0.0, 1.0);
    final safeHi = hi.clamp(safeLo, 1.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isDepth)
          SwitchListTile(
            key: const Key('range-mask-depth-toggle'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Use Depth Map'),
            value: useDepthMap,
            onChanged: onUseDepthMapChanged,
          ),
        Text(
          isDepth
              ? 'Depth Range (${safeLo.toStringAsFixed(2)} – ${safeHi.toStringAsFixed(2)})'
              : 'Luminance Range (${safeLo.toStringAsFixed(2)} – ${safeHi.toStringAsFixed(2)})',
        ),
        RangeSlider(
          key: const Key('range-mask-slider'),
          values: RangeValues(safeLo, safeHi),
          onChanged: (v) => onRangeChanged(v.start, v.end),
        ),
      ],
    );
  }
}

/// Helper converting [LuminanceRangeMask] / [DepthRangeMask] range state.
extension DepthRangeMaskExt on DepthRangeMask {
  RangeValues get rangeValues => RangeValues(min, max);
}
