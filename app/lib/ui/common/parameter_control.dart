import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../core/theme/design_tokens.dart';
import '../../edit/muted_parameters.dart';
import '../../edit/parameter.dart';
import '../../edit/pinned_tools_provider.dart';
import '../../edit/recipe_controller.dart';
import '../../features/ai_plugins/ai_plugin_model.dart';
import '../../features/ai_plugins/ai_plugin_store.dart';
import '../../features/ai_plugins/ai_plugins_screen.dart';
import '../../viewport/mask_peek.dart';
import '../edit_activity.dart';
import '../precision_gear.dart';
import 'rotary_jog_dial.dart';
import 'slider_math.dart';

/// The single parameter control shared by **both** shells (P2 Slice B) — the
/// shells must never fork it. Reads/writes the one [recipeControllerProvider].
///
/// Lightroom mechanics: bidirectional vs unidirectional center-fill track,
/// double-tap to reset, tap the value to type an exact number.
class ParameterControl extends ConsumerWidget {
  const ParameterControl({
    super.key,
    required this.parameter,
    this.showLabel = true,
  });

  final Parameter parameter;
  final bool showLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final spec = specOf(parameter);
    final value = ref.watch(
      recipeControllerProvider.select((s) => valueOf(s.recipe, parameter)),
    );
    final notifier = ref.read(recipeControllerProvider.notifier);
    final math = SliderMath(spec);
    final isNeutral = value == spec.neutral;
    final muted = ref.watch(
      mutedParametersProvider.select((s) => s.contains(parameter)),
    );
    // Precision gear (#71): while two fingers are on screen every readout
    // gains a decimal and the track shows its fine-mode badge.
    final precise = ref.watch(precisionGearProvider.select(precisionEngaged));
    final isPinned = ref.watch(
      pinnedToolsProvider.select((list) => list.contains(parameter)),
    );

    final isAiDenoise = parameter == Parameter.aiDenoise;
    final aiDenoiseModelAvailable = isAiDenoise
        ? ref.watch(aiDenoiseAvailableProvider)
        : true;
    final aiGated = isAiDenoise && !aiDenoiseModelAvailable;
    final activeAiDenoisePluginName = isAiDenoise
        ? ref.watch(
            aiPluginProvider.select(
              (s) => s.activePluginForTask(AiTask.denoise)?.name,
            ),
          )
        : null;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Insets.lg,
        vertical: Insets.xs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (showLabel)
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: GestureDetector(
                          key: Key('param-label-${parameter.name}'),
                          behavior: HitTestBehavior.opaque,
                          onLongPress: aiGated
                              ? null
                              : () => ref
                                  .read(mutedParametersProvider.notifier)
                                  .toggle(parameter),
                          onDoubleTap: aiGated
                              ? null
                              : () => ref
                                  .read(mutedParametersProvider.notifier)
                                  .toggle(parameter),
                          child: Semantics(
                            button: !aiGated,
                            excludeSemantics: true,
                            label: muted
                                ? '${spec.label}, muted. Double-tap to unmute'
                                : '${spec.label}. Long-press or double-tap to mute',
                            child: Opacity(
                              // Bypassed, not deleted: dim instead of striking
                              // through (pro audio/video mute semantics).
                              opacity: muted ? 0.3 : 1.0,
                              child: Text(
                                activeAiDenoisePluginName != null
                                    ? '${spec.label} · $activeAiDenoisePluginName'
                                    : spec.label,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: activeAiDenoisePluginName != null
                                        ? scheme.primary
                                        : (isNeutral
                                            ? scheme.onSurfaceVariant
                                            : scheme.onSurface),
                                    fontWeight: isNeutral
                                        ? FontWeight.w500
                                        : FontWeight.w600,
                                  ),
                                ),
                            ),
                          ),
                        ),
                      ),
                      if (aiGated) ...[
                        const SizedBox(width: 6),
                        GestureDetector(
                          key: const Key('ai-denoise-install-badge'),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const AiPluginsScreen()),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: scheme.outlineVariant.withValues(alpha: 0.5),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.download_rounded, size: 11, color: scheme.primary),
                                const SizedBox(width: 3),
                                Text(
                                  'Install Model',
                                  style: TextStyle(
                                    fontSize: 10,
                                    color: scheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              else
                const Spacer(),
              _ValueField(
                key: Key('param-value-${parameter.name}'),
                label: spec.label,
                min: spec.min,
                max: spec.max,
                defaultValue: spec.neutral,
                value: value,
                isNeutral: isNeutral,
                muted: muted || aiGated,
                precise: precise,
                onReset: aiGated
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        notifier.reset(parameter);
                      },
                onType: (v) {
                  if (aiGated) {
                    ScaffoldMessenger.of(context).hideCurrentSnackBar();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: const Text('AI Denoise requires NAFNet or SCUNet neural weights.'),
                        action: SnackBarAction(
                          label: 'Install',
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const AiPluginsScreen()),
                            );
                          },
                        ),
                      ),
                    );
                    return;
                  }
                  notifier.update(parameter, v);
                },
              ),
              IconButton(
                key: Key('param-pin-${parameter.name}'),
                tooltip: isPinned ? 'Unpin from My Dock' : 'Pin to My Dock',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(28, 28),
                ),
                onPressed: aiGated
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        ref
                            .read(pinnedToolsProvider.notifier)
                            .togglePin(parameter);
                      },
                icon: Icon(
                  isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                  size: 13,
                  color: isPinned
                      ? scheme.primary
                      : scheme.onSurfaceVariant.withValues(alpha: 0.45),
                ),
              ),
              IconButton(
                key: Key('param-jog-dial-${parameter.name}'),
                tooltip: 'Jog Dial (${spec.label})',
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(32, 32),
                ),
                onPressed: aiGated
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        showRotaryJogDial(context, parameter: parameter);
                      },
                icon: Icon(
                  Icons.album_outlined,
                  size: 16,
                  color: aiGated
                      ? scheme.onSurfaceVariant.withValues(alpha: 0.35)
                      : (isNeutral ? scheme.onSurfaceVariant : scheme.primary),
                ),
              ),
              if (precise)
                Padding(
                  padding: const EdgeInsets.only(left: Insets.xs),
                  child: Semantics(
                    label: 'Precision gear engaged',
                    excludeSemantics: true,
                    child: Icon(
                      Icons.zoom_in,
                      key: Key('param-precision-${parameter.name}'),
                      size: 18,
                      color: scheme.primary,
                    ),
                  ),
                ),
            ],
          ),
          _Track(
            key: Key('param-track-${parameter.name}'),
            parameter: parameter,
            math: math,
            value: value,
            scheme: scheme,
            muted: muted || aiGated,
            precise: precise,
            onChanged: (v) {
              if (aiGated) {
                ScaffoldMessenger.of(context).hideCurrentSnackBar();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: const Text('AI Denoise requires NAFNet or SCUNet neural weights.'),
                    action: SnackBarAction(
                      label: 'Install',
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const AiPluginsScreen()),
                        );
                      },
                    ),
                  ),
                );
                return;
              }
              final previous = valueOf(
                ref.read(recipeControllerProvider).recipe,
                parameter,
              );
              notifier.update(parameter, v);
              fireHaptic(
                hapticFor(
                  previous,
                  clampParameter(parameter, v),
                  spec.min,
                  spec.max,
                ),
              );
            },
            onReset: () {
              if (aiGated) return;
              notifier.reset(parameter);
            },
            onCommit: () {
              if (aiGated) return;
              notifier.commit(label: spec.label);
            },
          ),
          if (aiGated)
            Padding(
              padding: const EdgeInsets.only(top: Insets.xs, left: Insets.lg),
              child: Text(
                'Install a neural denoise model (NAFNet or SCUNet) from Plugins → Community Hub to enable AI Denoise.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [decimals] rises to 3 while the precision gear (#71) is engaged so the
/// fine scrub shows its extra digit.
String _format(double v, {int decimals = 2}) =>
    '${v >= 0 ? '+' : ''}${v.toStringAsFixed(decimals)}';

/// Tappable numeric readout → type an exact value, long-press to reset.
class _ValueField extends StatelessWidget {
  const _ValueField({
    super.key,
    required this.label,
    required this.min,
    required this.max,
    required this.defaultValue,
    required this.value,
    required this.isNeutral,
    required this.muted,
    required this.precise,
    required this.onType,
    this.onReset,
  });

  final String label;
  final double min;
  final double max;
  final double defaultValue;
  final double value;
  final bool isNeutral;
  final bool muted;
  final bool precise;
  final ValueChanged<double> onType;
  final VoidCallback? onReset;

  /// Bottom-sheet numeric entry (thumb zone, not a centred dialog). The
  /// existing number is **selected** so the first keystroke replaces it.
  Future<void> _prompt(BuildContext context) async {
    final result = await showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _ValueSheet(
        label: label,
        min: min,
        max: max,
        defaultValue: defaultValue,
        isNeutral: isNeutral,
        initial: value.toStringAsFixed(2),
      ),
    );
    if (result != null) onType(result);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      hint: isNeutral ? 'Tap to enter exact value' : 'Tap to type, long-press to reset',
      child: TextButton(
        onPressed: () => _prompt(context),
        onLongPress: isNeutral ? null : onReset,
        style: TextButton.styleFrom(
          minimumSize: const Size(56, 32),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: Insets.sm),
          backgroundColor: isNeutral
              ? null
              : scheme.primaryContainer.withValues(alpha: 0.28),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          foregroundColor: isNeutral ? scheme.onSurfaceVariant : scheme.primary,
        ),
        child: Opacity(
          opacity: muted ? 0.3 : 1.0,
          child: Text(
            _format(value, decimals: precise ? 3 : 2),
            style: TextStyle(
              fontFeatures: const [FontFeature.tabularFigures()],
              fontWeight: isNeutral ? FontWeight.w600 : FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

/// The sheet body: owns its [TextEditingController] so it is disposed with
/// the route element (after the exit animation), never under the field.
class _ValueSheet extends StatefulWidget {
  const _ValueSheet({
    required this.label,
    required this.min,
    required this.max,
    required this.defaultValue,
    required this.isNeutral,
    required this.initial,
  });

  final String label;
  final double min;
  final double max;
  final double defaultValue;
  final bool isNeutral;
  final String initial;

  @override
  State<_ValueSheet> createState() => _ValueSheetState();
}

class _ValueSheetState extends State<_ValueSheet> {
  late final TextEditingController _controller;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial)
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: widget.initial.length,
      );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _pop(double? value) {
    if (_popped || !mounted) return;
    _popped = true;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rangeLabel =
        '${_format(widget.min)} to ${_format(widget.max)}';
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Padding(
        padding: Insets.sheet,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.label,
                    style: theme.textTheme.titleLarge,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: Insets.sm),
                Text(
                  rangeLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: Insets.md),
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                signed: true,
                decimal: true,
              ),
              decoration: InputDecoration(
                helperText: 'Default ${_format(widget.defaultValue)}',
                isDense: true,
              ),
              onSubmitted: (t) => _pop(double.tryParse(t)),
            ),
            const SizedBox(height: Insets.md),
            Row(
              children: [
                if (!widget.isNeutral)
                  TextButton(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      _pop(widget.defaultValue);
                    },
                    child: const Text('Reset'),
                  ),
                const Spacer(),
                TextButton(
                  onPressed: () => _pop(null),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: Insets.sm),
                FilledButton(
                  onPressed: () => _pop(double.tryParse(_controller.text)),
                  child: const Text('Set'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Custom center-fill track with pro micro-interactions: relative drag for
/// precision, tap beside the thumb to nudge by 5% of the range, double-tap to
/// reset, and a commit to history when the drag ends.
class _Track extends ConsumerStatefulWidget {
  const _Track({
    super.key,
    required this.parameter,
    required this.math,
    required this.value,
    required this.scheme,
    required this.muted,
    required this.precise,
    required this.onChanged,
    required this.onReset,
    required this.onCommit,
  });

  final Parameter parameter;
  final SliderMath math;
  final double value;
  final ColorScheme scheme;
  final bool muted;
  final bool precise;
  final ValueChanged<double> onChanged;
  final VoidCallback onReset;
  final VoidCallback onCommit;

  @override
  ConsumerState<_Track> createState() => _TrackState();
}

class _TrackState extends ConsumerState<_Track> {
  double _dragValue = 0;
  final Stopwatch _sw = Stopwatch()..start();
  final HapticGradientPacer _gradient = HapticGradientPacer();

  /// True while this track holds the [activeTrackProvider] lease. A rejected
  /// drag start (another track is already scrubbing) sets [_rejected] instead
  /// so its updates/end can be ignored without unbalancing edit-activity.
  bool _dragging = false;
  bool _rejected = false;

  /// Whether the press currently resolving on this track was made under the
  /// precision gear (issue #71). Refreshed at pointer-down and raised by an
  /// engage transition, so it is correct no matter which finger lands first
  /// (order-independent); a resting second finger must never turn its lift
  /// into a 5% tap nudge.
  bool _pressSawPrecision = false;

  EditActivity? _activeEditNotifier;
  MaskPeek? _activeMaskPeekNotifier;
  ActiveTrack? _activeTrackNotifier;

  void _clearDragNotifiers() {
    _activeEditNotifier?.end();
    _activeMaskPeekNotifier?.set(false);
    _activeTrackNotifier?.release(widget.parameter);
    _activeEditNotifier = null;
    _activeMaskPeekNotifier = null;
    _activeTrackNotifier = null;
  }

  @override
  void dispose() {
    if (_dragging) {
      _dragging = false;
      _clearDragNotifiers();
    }
    super.dispose();
  }

  void _nudge(double direction) {
    final step = widget.math.span * 0.05;
    widget.onChanged(widget.value + direction * step);
    widget.onCommit();
  }

  void _pulse() {
    final spec = widget.math.spec;
    final elapsed = _sw.elapsed;
    _sw.reset();
    if (_gradient.tick(elapsed, value: _dragValue, min: spec.min, max: spec.max)) {
      HapticFeedback.selectionClick();
    }
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.math.spec;
    // Gear engage transition (#71): announce once — only the track that is
    // actually scrubbing ticks, so a second finger landing anywhere feels
    // like one click — and raise nudge suppression on every track so a
    // resting finger's lift never counts as a tap.
    ref.listen(precisionGearProvider, (previous, next) {
      if (!precisionEngaged(next) || precisionEngaged(previous ?? 0)) return;
      _pressSawPrecision = true;
      if (_dragging) HapticFeedback.selectionClick();
    });
    return Listener(
      // Refreshed at down (before the gear can see this pointer): the press
      // either starts under an already-engaged gear or never does.
      onPointerDown: (_) {
        _pressSawPrecision = precisionEngaged(
          ref.read(precisionGearProvider),
        );
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onDoubleTap: widget.onReset,
            onTapUp: (d) {
              // Precision mode: a tap beside the thumb must not jump the
              // value while the other hand is holding the screen (#71).
              if (_pressSawPrecision ||
                  precisionEngaged(ref.read(precisionGearProvider))) {
                return;
              }
              final thumb = widget.math.fractionOf(widget.value) * width;
              _nudge(d.localPosition.dx < thumb ? -1 : 1);
            },
            onHorizontalDragStart: (_) {
              // Single-scrub lease: only one track may be dragging at a
              // time, or a second finger doubles two values at once (#71).
              final activeTrack = ref.read(activeTrackProvider.notifier);
              if (!activeTrack.claim(widget.parameter)) {
                _rejected = true;
                return;
              }
              _rejected = false;
              setState(() => _dragging = true);
              _dragValue = widget.value;
              _gradient.reset();
              _sw
                ..reset()
                ..start();
              _activeTrackNotifier = activeTrack;
              final editNotifier = ref.read(editActivityProvider.notifier);
              editNotifier.begin();
              _activeEditNotifier = editNotifier;
              // Detail sliders auto-peek their mask view while held (#27),
              // but only when Ruby Peeks is enabled.
              if (maskPeekParameters.contains(widget.parameter) &&
                  ref.read(rubyPeeksEnabledProvider)) {
                final peekNotifier = ref.read(maskPeekProvider.notifier);
                peekNotifier.set(true);
                _activeMaskPeekNotifier = peekNotifier;
              }
            },
            onHorizontalDragUpdate: (d) {
              if (_rejected) return;
              // Precision gear (#71): engaged fingers divide the scrub so
              // long drags land on exact numbers instead of overshooting.
              final isPrecision =
                  precisionEngaged(ref.read(precisionGearProvider));
              final scale = isPrecision ? 1 / kPrecisionDivisor : 1.0;
              final nextRaw = (_dragValue +
                      d.delta.dx / width * widget.math.span * scale)
                  .clamp(spec.min, spec.max);
              _dragValue = nextRaw;

              // Pro tactile magnetic detent: snap cleanly to neutral if within micro threshold,
              // but never during precision gear mode where exact micro-adjustments are required.
              final span = widget.math.span;
              final snapThreshold = isPrecision ? 0.0 : span * 0.004;
              final effective = snapThreshold > 0 &&
                      (nextRaw - spec.neutral).abs() < snapThreshold
                  ? spec.neutral
                  : nextRaw;

              widget.onChanged(effective);
              _pulse();
            },
            onHorizontalDragEnd: (_) {
              if (_rejected) {
                _rejected = false;
                return;
              }
              setState(() => _dragging = false);
              widget.onCommit();
              _clearDragNotifiers();
            },
            onHorizontalDragCancel: () {
              if (_rejected) {
                _rejected = false;
                return;
              }
              setState(() => _dragging = false);
              _clearDragNotifiers();
            },
            child: Semantics(
              slider: true,
              label: '${spec.label} value',
              value: _format(widget.value, decimals: widget.precise ? 3 : 2),
              child: SizedBox(
                height: 36,
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size(width, 36),
                    painter: _TrackPainter(
                      parameter: widget.parameter,
                      math: widget.math,
                      value: widget.value,
                      scheme: widget.scheme,
                      muted: widget.muted,
                      isDragging: _dragging,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  _TrackPainter({
    required this.parameter,
    required this.math,
    required this.value,
    required this.scheme,
    required this.muted,
    this.isDragging = false,
  });

  final Parameter parameter;
  final SliderMath math;
  final double value;
  final ColorScheme scheme;

  /// A muted (bypassed) parameter paints its fill in the surface colour so
  /// the track reads as inactive without looking deleted.
  final bool muted;
  final bool isDragging;

  Gradient? _semanticGradient() {
    if (muted) return null;
    return switch (parameter) {
      Parameter.temperature => const LinearGradient(
          colors: [Color(0xFF4C8DFF), Color(0xFF7A7D85), Color(0xFFFFB247)],
        ),
      Parameter.tint => const LinearGradient(
          colors: [Color(0xFF4CD97B), Color(0xFF7A7D85), Color(0xFFE95FD5)],
        ),
      Parameter.vibrance || Parameter.saturation => const LinearGradient(
          colors: [
            Color(0xFF6B6B70),
            Color(0xFF6096FF),
            Color(0xFF4CD97B),
            Color(0xFFFFB247),
            Color(0xFFFF5E73),
          ],
        ),
      Parameter.exposure ||
      Parameter.shadows ||
      Parameter.highlights ||
      Parameter.whites ||
      Parameter.blacks =>
        const LinearGradient(
          colors: [Color(0xFF232327), Color(0xFF56565E), Color(0xFFDAD7CE)],
        ),
      _ => null,
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    const trackH = 3.0;
    final railRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, cy - trackH / 2, size.width, trackH),
      const Radius.circular(1.5),
    );

    final gradient = _semanticGradient();
    if (gradient != null) {
      canvas.drawRRect(
        railRect,
        Paint()..shader = gradient.createShader(railRect.outerRect),
      );
    } else {
      canvas.drawRRect(
        railRect,
        Paint()..color = scheme.onSurface.withValues(alpha: 0.14),
      );
    }

    // Graduated darkroom tick ruler along the lower edge of the rail
    const tickCount = 20;
    final tickPaint = Paint()
      ..color = scheme.onSurfaceVariant.withValues(alpha: 0.28)
      ..strokeWidth = 1.0;
    for (var i = 0; i <= tickCount; i++) {
      final tx = (i / tickCount) * size.width;
      final isMajor = i % 5 == 0;
      canvas.drawLine(
        Offset(tx, cy + 4.5),
        Offset(tx, cy + (isMajor ? 9.5 : 7.0)),
        tickPaint,
      );
    }

    // Neutral graduation notch / center detent marker
    final nx = math.neutralFraction * size.width;
    canvas.drawLine(
      Offset(nx, cy - 7.0),
      Offset(nx, cy + 9.5),
      Paint()
        ..color = scheme.onSurfaceVariant.withValues(alpha: 0.72)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
    );

    // Active fill between neutral and the current value (dimmed while muted).
    // Hue-spectrum controls (temperature, tint, vibrance, saturation) rely on
    // their full-spectrum gradient rail + playhead needle instead of an overlay fill.
    final accent = muted ? scheme.surfaceContainerHighest : scheme.primary;
    final isSpectrumControl = !muted &&
        (parameter == Parameter.temperature ||
            parameter == Parameter.tint ||
            parameter == Parameter.vibrance ||
            parameter == Parameter.saturation);
    if (!isSpectrumControl) {
      final (start, end) = math.fillRange(value);
      canvas.drawLine(
        Offset(start * size.width, cy),
        Offset(end * size.width, cy),
        Paint()
          ..color = accent
          ..strokeWidth = trackH
          ..strokeCap = StrokeCap.round,
      );
    }

    // Precision vertical darkroom playhead needle
    final thumbX = (math.fractionOf(value) * size.width)
        .clamp(4.0, size.width - 4.0);
    final isModified = value != math.spec.neutral;
    final needleW = isDragging ? 4.5 : 3.5;
    final needleH = isDragging ? 20.0 : 16.0;

    if (isDragging && !muted) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(thumbX, cy), width: 12, height: 24),
          const Radius.circular(4),
        ),
        Paint()..color = accent.withValues(alpha: 0.16),
      );
    }

    // Dark casing behind playhead needle for contrast over tonal gradients
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(thumbX, cy),
          width: needleW + 3,
          height: needleH + 2,
        ),
        const Radius.circular(2.5),
      ),
      Paint()..color = scheme.surfaceContainerLowest,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(thumbX, cy),
          width: needleW,
          height: needleH,
        ),
        const Radius.circular(2),
      ),
      Paint()
        ..color = muted
            ? scheme.outline
            : (isModified || isDragging ? accent : scheme.onSurface),
    );
  }

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.parameter != parameter ||
      old.value != value ||
      old.scheme != scheme ||
      old.muted != muted ||
      old.isDragging != isDragging;
}
