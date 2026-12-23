import 'dart:convert';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/log/activity_log.dart';
import '../../core/log/log_providers.dart';
import '../../core/theme/design_tokens.dart';
import '../../edit/recipe_controller.dart';
import '../../engine/engine.dart';
import 'pro_controls.dart';

/// Lightroom-style HSL color mixer: pick one of eight colour bands, then shift
/// its Hue / Saturation / Luminance. Writes to the shared recipe.
class HslMixer extends ConsumerStatefulWidget {
  const HslMixer({super.key});

  @override
  ConsumerState<HslMixer> createState() => _HslMixerState();
}

class _HslMixerState extends ConsumerState<HslMixer> {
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

  static const List<Color> _bands = [
    Color(0xFFE53935), // red (0°)
    Color(0xFFFB8C00), // orange (30°)
    Color(0xFFFDD835), // yellow (60°)
    Color(0xFF43A047), // green (120°)
    Color(0xFF00ACC1), // aqua (180°)
    Color(0xFF1E88E5), // blue (220°)
    Color(0xFF8E24AA), // purple (280°)
    Color(0xFFD81B60), // magenta (320°)
  ];

  int _band = 0;
  int _viewMode = 0; // 0: Band (H/S/L), 1: All Hue, 2: All Sat, 3: All Lum

  Color _prevBandColor(int index) {
    return _bands[(index - 1 + _bands.length) % _bands.length];
  }

  Color _nextBandColor(int index) {
    return _bands[(index + 1) % _bands.length];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hsl = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.hsl),
    );
    final notifier = ref.read(recipeControllerProvider.notifier);
    final activeColor = _bands[_band];
    final activeBandName = _bandNames[_band];

    bool isBandModified(int b) =>
        hsl[b * 3].abs() > 0.001 ||
        hsl[b * 3 + 1].abs() > 0.001 ||
        hsl[b * 3 + 2].abs() > 0.001;

    final activeBandModified = isBandModified(_band);
    final anyBandModified = List.generate(_bands.length, isBandModified).any((m) => m);

    Widget slider(String label, int offset, LinearGradient trackGradient) {
      final value = hsl[_band * 3 + offset];
      final isModified = value.abs() > 0.001;

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 80,
                  child: Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: isModified ? scheme.primary : scheme.onSurfaceVariant,
                      fontWeight: isModified ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onDoubleTap: () {
                    HapticFeedback.selectionClick();
                    switch (offset) {
                      case 0:
                        notifier.setHsl(_band, hue: 0.0);
                      case 1:
                        notifier.setHsl(_band, saturation: 0.0);
                      case _:
                        notifier.setHsl(_band, luminance: 0.0);
                    }
                    notifier.commit(label: 'Reset $label');
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: isModified
                          ? scheme.primary.withValues(alpha: 0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${value >= 0 ? '+' : ''}${value.toStringAsFixed(2)}',
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: isModified ? scheme.primary : scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            ProScrubTrack(
              value: value.clamp(-1.0, 1.0),
              min: -1.0,
              max: 1.0,
              defaultValue: 0.0,
              height: 28,
              trackGradient: trackGradient,
              accentColor: activeColor,
              onChanged: (v) => switch (offset) {
                0 => notifier.setHsl(_band, hue: v),
                1 => notifier.setHsl(_band, saturation: v),
                _ => notifier.setHsl(_band, luminance: v),
              },
              onChangeEnd: (_) => notifier.commit(label: 'HSL'),
            ),
          ],
        ),
      );
    }

    final hueGradient = LinearGradient(
      colors: [_prevBandColor(_band), activeColor, _nextBandColor(_band)],
    );

    final satGradient = LinearGradient(
      colors: [const Color(0xFF6E6E6E), activeColor],
    );

    final lumGradient = LinearGradient(
      colors: [const Color(0xFF141414), activeColor, const Color(0xFFF0F0F0)],
    );

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
        // Lightroom-style View Mode Selector (Band vs All Hue / Sat / Lum)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
          child: Row(
            children: [
              Expanded(
                child: ProSegmentBar<int>(
                  options: const [
                    (0, 'By Color'),
                    (1, 'Hue'),
                    (2, 'Sat'),
                    (3, 'Lum'),
                  ],
                  selected: _viewMode,
                  onSelected: (v) => setState(() => _viewMode = v),
                ),
              ),
              const SizedBox(width: 8),
              Builder(
                builder: (context) {
                  final isBw = ref.watch(
                    recipeControllerProvider.select((s) => s.recipe.saturation <= -0.999),
                  );
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilterChip(
                        key: const Key('hsl-treatment-bw'),
                        label: const Text('B&W', style: TextStyle(fontSize: 11)),
                        selected: isBw,
                        visualDensity: VisualDensity.compact,
                        onSelected: (bw) {
                          HapticFeedback.selectionClick();
                          ref.read(recipeControllerProvider.notifier).setTreatment(bw ? 'bw' : 'color');
                        },
                      ),
                      if (isBw) ...[
                        const SizedBox(width: 4),
                        ActionChip(
                          key: const Key('hsl-auto-bw-mix'),
                          label: const Text('Auto', style: TextStyle(fontSize: 11)),
                          visualDensity: VisualDensity.compact,
                          onPressed: () async {
                            HapticFeedback.selectionClick();
                            final notifier = ref.read(recipeControllerProvider.notifier);
                            var mix = const <double>[
                              0.18, 0.24, 0.12, -0.08, -0.14, -0.22, -0.1, 0.08,
                            ];
                            if (AxEngine.isNativeInitialized) {
                              try {
                                final raw = await AxEngine.engineExecute(
                                  'develop.autoBwMix',
                                );
                                final decoded = jsonDecode(raw);
                                if (decoded is Map && decoded['bwMix'] is List) {
                                  final bands = (decoded['bwMix'] as List)
                                      .map((v) => (v as num).toDouble())
                                      .toList();
                                  if (bands.length == 8) mix = bands;
                                }
                              } catch (e, st) {
                                axLog(
                                  LogDomain.editor,
                                  'auto B&W mix failed; using fallback',
                                  level: LogLevel.warning,
                                  error: e.toString(),
                                  stack: st.toString(),
                                );
                              }
                            }
                            notifier.setBwMix(mix);
                            for (var b = 0; b < 8; b++) {
                              notifier.setHsl(b, luminance: mix[b]);
                            }
                            notifier.commit(label: 'Auto B&W Mix');
                          },
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        if (_viewMode == 0) ...[
        // Swatch Bar
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            child: Row(
              key: const Key('hsl-swatch-bar'),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _bands.length; i++)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _band = i);
                    },
                    behavior: HitTestBehavior.opaque,
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: _bands[i],
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: i == _band
                                    ? scheme.onSurface
                                    : Colors.transparent,
                                width: 2.5,
                              ),
                              boxShadow: i == _band
                                  ? [
                                      BoxShadow(
                                        color: _bands[i].withValues(alpha: 0.5),
                                        blurRadius: 8,
                                        spreadRadius: 1,
                                      ),
                                    ]
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 3),
                          SizedBox(
                            width: 4,
                            height: 4,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: isBandModified(i)
                                    ? _bands[i]
                                    : Colors.transparent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // Active Band Header with Reset Action
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Insets.lg, vertical: 4),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: activeColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '$activeBandName Mixer',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
              ),
              const Spacer(),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: !activeBandModified
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        notifier.setHsl(_band, hue: 0.0, saturation: 0.0, luminance: 0.0);
                        notifier.commit(label: 'Reset $activeBandName');
                      },
                child: Text(
                  'Reset Band',
                  style: TextStyle(
                    fontSize: 11,
                    color: activeBandModified
                        ? scheme.onSurfaceVariant
                        : scheme.onSurfaceVariant.withValues(alpha: 0.35),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: !anyBandModified
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        for (var b = 0; b < _bands.length; b++) {
                          notifier.setHsl(b, hue: 0.0, saturation: 0.0, luminance: 0.0);
                        }
                        notifier.commit(label: 'Reset All HSL');
                      },
                child: Text(
                  'Reset All',
                  style: TextStyle(
                    fontSize: 11,
                    color: anyBandModified
                        ? scheme.onSurfaceVariant.withValues(alpha: 0.7)
                        : scheme.onSurfaceVariant.withValues(alpha: 0.35),
                  ),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 2),

        // Sliders with custom gradient tracks
        slider('Hue', 0, hueGradient),
        slider('Saturation', 1, satGradient),
        slider('Luminance', 2, lumGradient),
        ] else ...[
          const SizedBox(height: 4),
          for (var b = 0; b < _bands.length; b++)
            Builder(
              builder: (context) {
                final offset = _viewMode - 1;
                final bandColor = _bands[b];
                final value = hsl[b * 3 + offset];
                final isModified = value.abs() > 0.001;
                final grad = switch (offset) {
                  0 => LinearGradient(
                      colors: [_prevBandColor(b), bandColor, _nextBandColor(b)],
                    ),
                  1 => LinearGradient(
                      colors: [const Color(0xFF6E6E6E), bandColor],
                    ),
                  _ => LinearGradient(
                      colors: [
                        const Color(0xFF141414),
                        bandColor,
                        const Color(0xFFF0F0F0),
                      ],
                    ),
                };
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 2),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: bandColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 58,
                        child: Text(
                          _bandNames[b],
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isModified ? scheme.primary : scheme.onSurfaceVariant,
                            fontWeight: isModified ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ),
                      Expanded(
                        child: ProScrubTrack(
                          value: value.clamp(-1.0, 1.0),
                          min: -1.0,
                          max: 1.0,
                          defaultValue: 0.0,
                          height: 26,
                          trackGradient: grad,
                          accentColor: bandColor,
                          onChanged: (v) => switch (offset) {
                            0 => notifier.setHsl(b, hue: v),
                            1 => notifier.setHsl(b, saturation: v),
                            _ => notifier.setHsl(b, luminance: v),
                          },
                          onChangeEnd: (_) => notifier.commit(label: 'HSL'),
                        ),
                      ),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onDoubleTap: !isModified
                            ? null
                            : () {
                                HapticFeedback.selectionClick();
                                switch (offset) {
                                  case 0:
                                    notifier.setHsl(b, hue: 0.0);
                                  case 1:
                                    notifier.setHsl(b, saturation: 0.0);
                                  case _:
                                    notifier.setHsl(b, luminance: 0.0);
                                }
                                notifier.commit(label: 'Reset ${_bandNames[b]}');
                              },
                        child: SizedBox(
                          width: 44,
                          child: Text(
                            '${value >= 0 ? '+' : ''}${value.toStringAsFixed(2)}',
                            textAlign: TextAlign.end,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11,
                              color: isModified ? scheme.primary : scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
        const SizedBox(height: 6),
      ],
    ),
    );
  }
}
