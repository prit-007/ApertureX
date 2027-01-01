import 'dart:async';

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/mask_algebra.dart';
import '../common/pro_controls.dart';

enum RubylithColor {
  red(Color(0xFFE53935), 'Red'),
  green(Color(0xFF43A047), 'Green'),
  blue(Color(0xFF1E88E5), 'Blue'),
  white(Color(0xFFFFFFFF), 'White');

  const RubylithColor(this.color, this.label);
  final Color color;
  final String label;
}

/// Settings for persistent Rubylith overlay bar (ADR 0013 / pro parity).
class RubylithOverlaySettings {
  const RubylithOverlaySettings({
    this.showOverlay = true,
    this.color = RubylithColor.red,
    this.opacity = 0.5,
    this.viewMode = MaskOverlayView.color,
    this.autoPeekOnScrub = true,
    this.isPeeking = false,
    this.whiteOnBlackPeek = false,
  });

  final bool showOverlay;
  final RubylithColor color;
  final double opacity;
  final MaskOverlayView viewMode;
  final bool autoPeekOnScrub;
  final bool isPeeking;
  final bool whiteOnBlackPeek;

  bool get effectiveVisible =>
      showOverlay || whiteOnBlackPeek || (autoPeekOnScrub && isPeeking);

  MaskOverlayView get effectiveViewMode =>
      whiteOnBlackPeek ? MaskOverlayView.whiteOnBlack : viewMode;

  RubylithOverlaySettings copyWith({
    bool? showOverlay,
    RubylithColor? color,
    double? opacity,
    MaskOverlayView? viewMode,
    bool? autoPeekOnScrub,
    bool? isPeeking,
    bool? whiteOnBlackPeek,
  }) => RubylithOverlaySettings(
    showOverlay: showOverlay ?? this.showOverlay,
    color: color ?? this.color,
    opacity: opacity ?? this.opacity,
    viewMode: viewMode ?? this.viewMode,
    autoPeekOnScrub: autoPeekOnScrub ?? this.autoPeekOnScrub,
    isPeeking: isPeeking ?? this.isPeeking,
    whiteOnBlackPeek: whiteOnBlackPeek ?? this.whiteOnBlackPeek,
  );
}

class RubylithOverlayNotifier extends Notifier<RubylithOverlaySettings> {
  Timer? _peekTimer;

  @override
  RubylithOverlaySettings build() {
    ref.onDispose(() => _peekTimer?.cancel());
    return const RubylithOverlaySettings();
  }

  void toggleShowOverlay() => state = state.copyWith(showOverlay: !state.showOverlay);
  void setShowOverlay(bool value) => state = state.copyWith(showOverlay: value);
  void setColor(RubylithColor color) => state = state.copyWith(color: color);

  void cycleColor() {
    const values = RubylithColor.values;
    final next = values[(state.color.index + 1) % values.length];
    state = state.copyWith(color: next);
  }

  void setOpacity(double opacity) => state = state.copyWith(opacity: opacity);
  void setViewMode(MaskOverlayView viewMode) => state = state.copyWith(viewMode: viewMode);
  void setAutoPeekOnScrub(bool value) => state = state.copyWith(autoPeekOnScrub: value);
  void setWhiteOnBlackPeek(bool value) =>
      state = state.copyWith(whiteOnBlackPeek: value);

  void setPeeking(bool value) {
    _peekTimer?.cancel();
    if (state.isPeeking == value) return;
    state = state.copyWith(isPeeking: value);
  }

  /// Brief 600ms flash when selecting a MaskGroup row.
  void flashOverlay() {
    if (state.showOverlay || !state.autoPeekOnScrub) return;
    _peekTimer?.cancel();
    state = state.copyWith(isPeeking: true);
    _peekTimer = Timer(const Duration(milliseconds: 600), () {
      state = state.copyWith(isPeeking: false);
    });
  }

  /// Auto-OFF after 250ms on pointer release after range/gradient scrub.
  void scheduleAutoHide() {
    _peekTimer?.cancel();
    _peekTimer = Timer(const Duration(milliseconds: 250), () {
      state = state.copyWith(isPeeking: false);
    });
  }

  /// Immediately hides transient overlay when dragging adjustment sliders.
  void onAdjustmentDragStart() {
    _peekTimer?.cancel();
    if (state.isPeeking) {
      state = state.copyWith(isPeeking: false);
    }
  }
}

final rubylithOverlayProvider =
    NotifierProvider<RubylithOverlayNotifier, RubylithOverlaySettings>(
  RubylithOverlayNotifier.new,
);

/// Persistent Rubylith Overlay Bar docked at the top of masking controls.
class RubylithOverlayBar extends ConsumerWidget {
  const RubylithOverlayBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final rubylith = ref.watch(rubylithOverlayProvider);
    final notifier = ref.read(rubylithOverlayProvider.notifier);

    return Material(
      type: MaterialType.transparency,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: Insets.xs),
        padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 6),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh.withValues(alpha: 0.45),
          borderRadius: Radii.mdAll,
          border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.35)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                InkWell(
                  key: const Key('mask-overlay-toggle'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    notifier.toggleShowOverlay();
                  },
                  borderRadius: Radii.smAll,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          rubylith.showOverlay ? Icons.visibility : Icons.visibility_off,
                          size: 16,
                          color: rubylith.showOverlay ? scheme.primary : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Overlay [O]',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: rubylith.showOverlay ? scheme.onSurface : scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                GestureDetector(
                  key: const Key('mask-overlay-peek'),
                  onTapDown: (_) => notifier.setWhiteOnBlackPeek(true),
                  onTapUp: (_) => notifier.setWhiteOnBlackPeek(false),
                  onTapCancel: () => notifier.setWhiteOnBlackPeek(false),
                  child: Tooltip(
                    message: 'Hold to peek White-on-Black matte',
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: rubylith.whiteOnBlackPeek
                            ? scheme.primary.withValues(alpha: 0.25)
                            : Colors.transparent,
                        borderRadius: Radii.smAll,
                        border: Border.all(
                          color: rubylith.whiteOnBlackPeek
                              ? scheme.primary
                              : scheme.outlineVariant.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        'Peek B&W',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: rubylith.whiteOnBlackPeek
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final rc in RubylithColor.values)
                      GestureDetector(
                        key: Key('mask-rubylith-${rc.name}'),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          notifier.setColor(rc);
                        },
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: rc.color,
                            border: Border.all(
                              color: rubylith.color == rc ? scheme.onSurface : scheme.outlineVariant,
                              width: rubylith.color == rc ? 2 : 1,
                            ),
                            boxShadow: rubylith.color == rc
                                ? [BoxShadow(color: rc.color.withValues(alpha: 0.6), blurRadius: 4)]
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                SizedBox(
                  width: 52,
                  child: Text(
                    'Opacity',
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                Expanded(
                  child: ProScrubTrack(
                    key: const Key('mask-rubylith-opacity'),
                    value: rubylith.opacity,
                    min: 0.0,
                    max: 1.0,
                    defaultValue: 0.5,
                    accentColor: rubylith.color.color,
                    onChanged: (v) => notifier.setOpacity(v),
                    onReset: () => notifier.setOpacity(0.5),
                  ),
                ),
                SizedBox(
                  width: 36,
                  child: Text(
                    '${(rubylith.opacity * 100).round()}%',
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final mode in MaskOverlayView.values)
                  ChoiceChip(
                    key: Key('mask-overlay-mode-${mode.name}'),
                    label: Text(
                      switch (mode) {
                        MaskOverlayView.color => 'Color',
                        MaskOverlayView.colorOnBw => 'Color/B&W',
                        MaskOverlayView.imageOnBw => 'Img/B&W',
                        MaskOverlayView.imageOnBlack => 'Img/Black',
                        MaskOverlayView.imageOnWhite => 'Img/White',
                        MaskOverlayView.whiteOnBlack => 'W/B',
                      },
                      style: const TextStyle(fontSize: 10),
                    ),
                    selected: rubylith.viewMode == mode,
                    visualDensity: VisualDensity.compact,
                    onSelected: (sel) {
                      if (sel) {
                        HapticFeedback.selectionClick();
                        notifier.setViewMode(mode);
                      }
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
