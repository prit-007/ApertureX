import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import '../../core/theme/design_tokens.dart';

/// Available gesture demonstration types for ApertureX Academy and Pro Guide.
enum GestureDemoType {
  /// Demonstrates vertical dragging across the image to cycle active parameters.
  verticalDrag,

  /// Demonstrates horizontal scrubbing to dial parameter values up/down with haptic ticks.
  horizontalScrub,

  /// Demonstrates dropping a second finger to engage the 10x precision gear ratio.
  twoFingerPrecisionGear,

  /// Demonstrates the split curtain wiper sweeping to compare before and after.
  splitWiper,

  /// Lightroom-style precision panel mockup: live photo + histogram + moving slider + reset badge.
  lightroomPanelScrub,

  /// Tone curve spline + 3-way color wheel mockup shifting photo mood in real time.
  toneCurveAndWheels,

  /// AI Subject/Sky rubylith mask sweep + local exposure adjustment mockup.
  aiMaskRubylith,

  /// 3-finger Speed Editor macro swipe (Copy / Paste / Next Photo) mockup.
  speedEditorMacros,
}

/// Smooth, lightweight animated looping visual mockups demonstrating ApertureX gestures.
///
/// Automatically plays in a smooth loop during runtime, and renders a stable preview
/// frame in test environments to allow tests to settle without timing out.
class GestureAnimationPlayer extends StatefulWidget {
  const GestureAnimationPlayer({
    super.key,
    required this.type,
    this.height = 130,
    this.isAnimating,
  });

  /// The gesture demo to render.
  final GestureDemoType type;

  /// Height of the mockup container.
  final double height;

  /// Optional override for animation playback. If null, automatically loops unless
  /// in a test environment.
  final bool? isAnimating;

  @override
  State<GestureAnimationPlayer> createState() => _GestureAnimationPlayerState();
}

/// Returns a plain-language, phase-aware caption explaining what the
/// animated [GestureDemoType] mockup is demonstrating at [progress] (`0..1`).
String captionForDemoProgress(GestureDemoType type, double progress) =>
    switch (type) {
      GestureDemoType.verticalDrag => progress < 0.5
          ? 'Drag vertically on the canvas to pick a tool'
          : 'Release on Exposure, Contrast, or Saturation',
      GestureDemoType.horizontalScrub => progress < 0.5
          ? 'Slide horizontally anywhere to adjust intensity'
          : 'Feel subtle haptic detents as values cross neutral',
      GestureDemoType.twoFingerPrecisionGear => progress < 0.4
          ? 'Start scrubbing with one finger'
          : 'Hold a second finger anywhere for 10× fine control',
      GestureDemoType.splitWiper => progress < 0.5
          ? 'Drag the split curtain to inspect unedited Before'
          : 'Sweep across to compare live 3D LUT After',
      GestureDemoType.lightroomPanelScrub => progress < 0.5
          ? 'Scrub the graduated tick-ruler track with live histogram'
          : 'Double-tap a track or long-press the readout to reset',
      GestureDemoType.toneCurveAndWheels => progress < 0.5
          ? 'Shape S-curves for crisp shadow-to-highlight contrast'
          : 'Shift 3-way color wheels for Shadows, Mids & Highlights',
      GestureDemoType.aiMaskRubylith => progress < 0.45
          ? 'On-device AI detects subject boundaries automatically'
          : 'Refine mask opacity & adjust local tone inside the overlay',
      GestureDemoType.speedEditorMacros => progress < 0.5
          ? 'Three-finger swipe left/right to jump between photos'
          : 'Three-finger swipe down/up to copy & paste recipes',
    };

class _GestureAnimationPlayerState extends State<GestureAnimationPlayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _userPaused = false;

  bool get _isTestEnvironment =>
      WidgetsBinding.instance.runtimeType.toString().contains('Test');

  bool get _shouldAnimate {
    if (AppMotion.reduceMotion) return false;
    return widget.isAnimating ?? !_isTestEnvironment;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _durationForType(widget.type),
    );

    if (_shouldAnimate) {
      _controller.repeat();
    } else {
      _controller.value = 0.5;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disable = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if ((disable || AppMotion.reduceMotion) && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0.5;
    } else if (!disable && !AppMotion.reduceMotion && _shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(GestureAnimationPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.type != widget.type) {
      _controller.duration = _durationForType(widget.type);
    }
    if (_shouldAnimate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!_shouldAnimate && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0.5;
    }
  }

  Duration _durationForType(GestureDemoType type) {
    switch (type) {
      case GestureDemoType.verticalDrag:
        return const Duration(milliseconds: 2800);
      case GestureDemoType.horizontalScrub:
        return const Duration(milliseconds: 2600);
      case GestureDemoType.twoFingerPrecisionGear:
        return const Duration(milliseconds: 3200);
      case GestureDemoType.splitWiper:
        return const Duration(milliseconds: 3000);
      case GestureDemoType.lightroomPanelScrub:
        return const Duration(milliseconds: 3400);
      case GestureDemoType.toneCurveAndWheels:
        return const Duration(milliseconds: 3600);
      case GestureDemoType.aiMaskRubylith:
        return const Duration(milliseconds: 3200);
      case GestureDemoType.speedEditorMacros:
        return const Duration(milliseconds: 3000);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      height: widget.height,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: Radii.smAll,
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.6),
          width: 0.75,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final p = _controller.value;
          final Widget stage = switch (widget.type) {
            GestureDemoType.verticalDrag => _VerticalDragPlayer(
                progress: p,
                scheme: scheme,
                theme: theme,
              ),
            GestureDemoType.horizontalScrub => _HorizontalScrubPlayer(
                progress: p,
                scheme: scheme,
                theme: theme,
              ),
            GestureDemoType.twoFingerPrecisionGear =>
              _TwoFingerPrecisionGearPlayer(
                progress: p,
                scheme: scheme,
                theme: theme,
              ),
            GestureDemoType.splitWiper => _SplitWiperPlayer(
                progress: p,
                scheme: scheme,
                theme: theme,
              ),
            GestureDemoType.lightroomPanelScrub => _LightroomPanelScrubPlayer(
                progress: p,
                scheme: scheme,
              ),
            GestureDemoType.toneCurveAndWheels => _ToneCurveAndWheelsPlayer(
                progress: p,
                scheme: scheme,
              ),
            GestureDemoType.aiMaskRubylith => _AiMaskRubylithPlayer(
                progress: p,
                scheme: scheme,
              ),
            GestureDemoType.speedEditorMacros => _SpeedEditorMacrosPlayer(
                progress: p,
                scheme: scheme,
              ),
          };
          return Column(
            children: [
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: stage),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: GestureDetector(
                        key: const Key('demo-play-pause-btn'),
                        onTap: () {
                          setState(() {
                            _userPaused = !_userPaused;
                            if (_userPaused) {
                              _controller.stop();
                            } else if (_shouldAnimate) {
                              _controller.repeat();
                            }
                          });
                        },
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: Radii.xsAll,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                              width: 0.75,
                            ),
                          ),
                          child: Icon(
                            _userPaused ? Icons.play_arrow : Icons.pause,
                            size: 14,
                            color: Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: Insets.sm,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainer,
                  border: Border(
                    top: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.45),
                      width: 0.75,
                    ),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        captionForDemoProgress(widget.type, p),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: Insets.sm),
                    SizedBox(
                      width: 36,
                      height: 2,
                      child: LinearProgressIndicator(
                        value: p,
                        backgroundColor:
                            scheme.outlineVariant.withValues(alpha: 0.3),
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Vertical Drag Demo
// ---------------------------------------------------------------------------

class _VerticalDragPlayer extends StatelessWidget {
  const _VerticalDragPlayer({
    required this.progress,
    required this.scheme,
    required this.theme,
  });

  final double progress;
  final ColorScheme scheme;
  final ThemeData theme;

  static const _labels = [
    (name: 'Exposure', icon: Icons.wb_sunny_outlined),
    (name: 'Contrast', icon: Icons.contrast),
    (name: 'Highlights', icon: Icons.brightness_high_outlined),
  ];

  @override
  Widget build(BuildContext context) {
    // Oscillate progress 0.0 -> 1.0 -> 0.0 smoothly
    final t = (math.sin((progress * 2 * math.pi) - (math.pi / 2)) + 1) / 2;

    final int activeIndex;
    if (t < 0.33) {
      activeIndex = 0;
    } else if (t < 0.67) {
      activeIndex = 1;
    } else {
      activeIndex = 2;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.xs + 2),
      child: Row(
        children: [
          // Left side: Cycling parameter labels
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < _labels.length; i++) ...[
                  _ParameterPill(
                    label: _labels[i].name,
                    icon: _labels[i].icon,
                    isActive: i == activeIndex,
                    scheme: scheme,
                    theme: theme,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: Insets.md),

          // Right side: Vertical drag track and finger touch beacon
          SizedBox(
            width: 50,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final trackHeight = constraints.maxHeight - 24;
                final beaconY = 12 + (t * trackHeight);

                return Stack(
                  alignment: Alignment.topCenter,
                  children: [
                    // Vertical guideline
                    Positioned.fill(
                      child: Center(
                        child: Container(
                          width: 2,
                          margin: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color: scheme.outlineVariant.withValues(alpha: 0.5),
                            borderRadius: Radii.pillAll,
                          ),
                        ),
                      ),
                    ),
                    // Direction arrows
                    Positioned(
                      top: 0,
                      child: Icon(
                        Icons.arrow_drop_up,
                        size: 16,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      child: Icon(
                        Icons.arrow_drop_down,
                        size: 16,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                      ),
                    ),
                    // Animated finger touch (GPU translated)
                    Positioned(
                      top: 0,
                      child: Transform.translate(
                        offset: Offset(0, beaconY - 15),
                        child: _TouchPoint(
                          scheme: scheme,
                          showRipple: true,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ParameterPill extends StatelessWidget {
  const _ParameterPill({
    required this.label,
    required this.icon,
    required this.isActive,
    required this.scheme,
    required this.theme,
  });

  final String label;
  final IconData icon;
  final bool isActive;
  final ColorScheme scheme;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 4),
      decoration: BoxDecoration(
        color: isActive
            ? scheme.primaryContainer
            : scheme.surface.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isActive
              ? scheme.primary
              : scheme.outlineVariant.withValues(alpha: 0.3),
          width: isActive ? 1.5 : 1.0,
        ),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: 14,
            color: isActive ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: Insets.xs + 2),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                color: isActive ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
              ),
            ),
          ),
          if (isActive)
            Icon(
              Icons.check_circle,
              size: 13,
              color: scheme.primary,
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Horizontal Scrub Demo
// ---------------------------------------------------------------------------

class _HorizontalScrubPlayer extends StatelessWidget {
  const _HorizontalScrubPlayer({
    required this.progress,
    required this.scheme,
    required this.theme,
  });

  final double progress;
  final ColorScheme scheme;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    // Smooth oscillation between -1.0 and +1.0
    final scrubRatio = math.sin(progress * 2 * math.pi);
    // Value: ranges between -1.2 EV and +1.2 EV
    final evValue = scrubRatio * 1.2;
    final evString = '${evValue > 0 ? '+' : ''}${evValue.toStringAsFixed(1)} EV';
    // Expanding dial indicator scale
    final dialScale = 1.0 + (scrubRatio.abs() * 0.14);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final scrubX = (width / 2) + (scrubRatio * (width * 0.32));

        return Stack(
          alignment: Alignment.center,
          children: [
            // Top: Expanding numeric dial indicator badge (+1.2 EV)
            Positioned(
              top: Insets.sm,
              child: Transform.scale(
                scale: dialScale,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: Radii.pillAll,
                    border: Border.all(color: scheme.primary, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.3),
                        blurRadius: 8,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.tune, size: 13, color: scheme.primary),
                      const SizedBox(width: Insets.xs),
                      Text(
                        evString,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: scheme.onPrimaryContainer,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Middle: Horizontal dial ruler track with ticks
            Positioned(
              top: height * 0.44,
              left: Insets.md,
              right: Insets.md,
              child: CustomPaint(
                size: Size(width - (Insets.md * 2), 24),
                painter: _RulerTrackPainter(
                  scheme: scheme,
                  scrubX: scrubX - Insets.md,
                ),
              ),
            ),

            // Animated finger touch and haptic visual ripples (GPU translated)
            Positioned(
              top: (height * 0.44) - 2,
              left: 0,
              child: Transform.translate(
                offset: Offset(scrubX - 16, 0),
                child: _TouchPoint(
                  scheme: scheme,
                  showRipple: true,
                  rippleProgress: (progress * 5) % 1.0,
                ),
              ),
            ),

            // Bottom caption
            Positioned(
              bottom: 6,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.swap_horiz, size: 13, color: scheme.primary),
                  const SizedBox(width: 4),
                  Text(
                    'Scrub horizontally • Haptic ticks & dynamic dial',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RulerTrackPainter extends CustomPainter {
  const _RulerTrackPainter({
    required this.scheme,
    required this.scrubX,
  });

  final ColorScheme scheme;
  final double scrubX;

  @override
  void paint(Canvas canvas, Size size) {
    final baseLinePaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.4)
      ..strokeWidth = 1.0;

    final tickPaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: 0.6)
      ..strokeWidth = 1.0;

    final activeTickPaint = Paint()
      ..color = scheme.primary
      ..strokeWidth = 2.0;

    final centerTickPaint = Paint()
      ..color = scheme.onSurface
      ..strokeWidth = 2.0;

    final midY = size.height / 2;
    canvas.drawLine(Offset(0, midY), Offset(size.width, midY), baseLinePaint);

    final centerX = size.width / 2;
    const step = 10.0;
    final tickCount = (size.width / step).floor();

    for (var i = 0; i <= tickCount; i++) {
      final x = i * step;
      final isCenter = (x - centerX).abs() < (step / 2);
      final isNearScrub = (x - scrubX).abs() < (step * 1.2);

      final double tickHeight;
      final Paint p;
      if (isCenter) {
        tickHeight = 14;
        p = centerTickPaint;
      } else if (isNearScrub) {
        tickHeight = 11;
        p = activeTickPaint;
      } else {
        tickHeight = (i % 5 == 0) ? 8 : 4;
        p = tickPaint;
      }

      canvas.drawLine(
        Offset(x, midY - (tickHeight / 2)),
        Offset(x, midY + (tickHeight / 2)),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_RulerTrackPainter oldDelegate) =>
      oldDelegate.scrubX != scrubX || oldDelegate.scheme != scheme;
}

// ---------------------------------------------------------------------------
// 3. Two-Finger Precision Gear Demo
// ---------------------------------------------------------------------------

class _TwoFingerPrecisionGearPlayer extends StatelessWidget {
  const _TwoFingerPrecisionGearPlayer({
    required this.progress,
    required this.scheme,
    required this.theme,
  });

  final double progress;
  final ColorScheme scheme;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    // Phases:
    // 0.00 .. 0.25: Finger 1 scrubs; Finger 2 is up/invisible; gear inactive.
    // 0.25 .. 0.40: Finger 2 lands next to Finger 1.
    // 0.40 .. 0.85: Both fingers on screen -> Glowing 10x Gear badge active!
    // 0.85 .. 1.00: Finger 2 lifts and gear fades.
    final bool isGearActive = progress >= 0.38 && progress <= 0.88;
    final double finger2Opacity;
    final double finger2DropY;

    if (progress < 0.22) {
      finger2Opacity = 0.0;
      finger2DropY = -24.0;
    } else if (progress < 0.38) {
      final t = (progress - 0.22) / 0.16;
      finger2Opacity = t;
      finger2DropY = -24.0 * (1 - t);
    } else if (progress <= 0.85) {
      finger2Opacity = 1.0;
      finger2DropY = 0.0;
    } else {
      final t = (progress - 0.85) / 0.15;
      finger2Opacity = (1 - t).clamp(0.0, 1.0);
      finger2DropY = -24.0 * t;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final centerX = width / 2;

        return Stack(
          alignment: Alignment.center,
          children: [
            // Top: Glowing "10x Gear" badge
            Positioned(
              top: Insets.sm,
              child: AnimatedOpacity(
                duration: const Duration(milliseconds: 160),
                opacity: isGearActive ? 1.0 : 0.2,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: isGearActive
                        ? scheme.primaryContainer
                        : scheme.surfaceContainerHigh,
                    borderRadius: Radii.pillAll,
                    border: Border.all(
                      color: isGearActive ? scheme.primary : scheme.outlineVariant,
                      width: isGearActive ? 1.5 : 1.0,
                    ),
                    boxShadow: isGearActive
                        ? [
                            BoxShadow(
                              color: scheme.primary.withValues(alpha: 0.6),
                              blurRadius: 14,
                              spreadRadius: 2,
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.settings,
                        size: 14,
                        color: isGearActive ? scheme.primary : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '10x Gear',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: isGearActive
                              ? scheme.onPrimaryContainer
                              : scheme.onSurfaceVariant,
                          letterSpacing: 0.4,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '• 0.01 Micro-Precision',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          color: isGearActive
                              ? scheme.onPrimaryContainer.withValues(alpha: 0.8)
                              : scheme.onSurfaceVariant.withValues(alpha: 0.6),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Canvas touch connection beam when gear is active
            if (isGearActive)
              Positioned(
                top: (height * 0.52) - 1,
                left: centerX - 28,
                width: 56,
                child: Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.6),
                    borderRadius: Radii.pillAll,
                    boxShadow: [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.8),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
              ),

            // Finger 1 (Primary contact)
            Positioned(
              top: (height * 0.52) - 15,
              left: centerX - 42,
              child: _TouchPoint(
                scheme: scheme,
                label: '1',
                showRipple: true,
              ),
            ),

            // Finger 2 (Precision contact meeting on canvas, GPU translated)
            Positioned(
              top: (height * 0.52) - 15,
              left: centerX + 12,
              child: Transform.translate(
                offset: Offset(0, finger2DropY),
                child: Opacity(
                  opacity: finger2Opacity,
                  child: _TouchPoint(
                    scheme: scheme,
                    label: '2',
                    showRipple: isGearActive,
                  ),
                ),
              ),
            ),

            // Bottom caption
            Positioned(
              bottom: 6,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.speed, size: 13, color: scheme.primary),
                  const SizedBox(width: 4),
                  Text(
                    'Touch 2nd finger while scrubbing for 10x gear ratio',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Split Wiper Demo
// ---------------------------------------------------------------------------

class _SplitWiperPlayer extends StatelessWidget {
  const _SplitWiperPlayer({
    required this.progress,
    required this.scheme,
    required this.theme,
  });

  final double progress;
  final ColorScheme scheme;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    // Smooth oscillation across the canvas (0.22 to 0.78 width fraction)
    final fraction = 0.50 + (0.28 * math.sin(progress * 2 * math.pi));

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = constraints.maxHeight;
        final wiperX = width * fraction;

        return Stack(
          children: [
            // Layer 1: Edited / Graded half (Right canvas)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      scheme.primaryContainer,
                      scheme.tertiaryContainer,
                      scheme.primary.withValues(alpha: 0.6),
                    ],
                  ),
                ),
                alignment: Alignment.topRight,
                padding: const EdgeInsets.only(top: 8, right: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: scheme.surface.withValues(alpha: 0.75),
                    borderRadius: Radii.pillAll,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.auto_awesome, size: 10, color: scheme.primary),
                      const SizedBox(width: 3),
                      Text(
                        'EDITED',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 12.0,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Layer 2: Unedited / Original half (Left canvas, clipped to wiperX)
            Positioned.fill(
              child: ClipRect(
                clipper: _FractionClipper(fraction: fraction),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        scheme.surfaceContainerHighest,
                        scheme.outlineVariant.withValues(alpha: 0.4),
                        scheme.surfaceContainerHigh,
                      ],
                    ),
                  ),
                  alignment: Alignment.topLeft,
                  padding: const EdgeInsets.only(top: 8, left: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.75),
                      borderRadius: Radii.pillAll,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.image_outlined, size: 10, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 3),
                        Text(
                          'ORIGINAL',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontSize: 12.0,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Layer 3: Split curtain divider bar & wiper handle (GPU translated)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              child: Transform.translate(
                offset: Offset(wiperX - 1.5, 0),
                child: Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: scheme.onSurface,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.35),
                        blurRadius: 4,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Wiper Thumb Handle (GPU translated)
            Positioned(
              left: 0,
              top: (height / 2) - 15,
              child: Transform.translate(
                offset: Offset(wiperX - 15, 0),
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: scheme.surface,
                    border: Border.all(color: scheme.primary, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.3),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                  child: Icon(
                    Icons.compare_arrows,
                    size: 16,
                    color: scheme.primary,
                  ),
                ),
              ),
            ),

            // Bottom caption
            Positioned(
              bottom: 6,
              left: Insets.sm,
              right: Insets.sm,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: scheme.surface.withValues(alpha: 0.8),
                    borderRadius: Radii.pillAll,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.compare, size: 12, color: scheme.primary),
                      const SizedBox(width: 4),
                      Text(
                        'Split wiper sweeps across canvas to compare',
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontSize: 10,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FractionClipper extends CustomClipper<Rect> {
  const _FractionClipper({required this.fraction});

  final double fraction;

  @override
  Rect getClip(Size size) {
    return Rect.fromLTWH(0, 0, size.width * fraction, size.height);
  }

  @override
  bool shouldReclip(_FractionClipper oldClipper) => oldClipper.fraction != fraction;
}

// ---------------------------------------------------------------------------
// Shared Reusable Touch Point Beacon
// ---------------------------------------------------------------------------

class _TouchPoint extends StatelessWidget {
  const _TouchPoint({
    required this.scheme,
    this.label,
    this.showRipple = false,
    this.rippleProgress,
  });

  final ColorScheme scheme;
  final String? label;
  final bool showRipple;
  final double? rippleProgress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 32,
      height: 32,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (showRipple) ...[
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.primary.withValues(alpha: 0.18),
              ),
            ),
          ],
          Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.primary,
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.4),
                  blurRadius: 6,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Center(
              child: label != null
                  ? Text(
                      label!,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: scheme.onPrimary,
                      ),
                    )
                  : Icon(
                      Icons.touch_app,
                      size: 13,
                      color: scheme.onPrimary,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 5. Lightroom Panel Scrub & Live Histogram Mockup
// ---------------------------------------------------------------------------

class _LightroomPanelScrubPlayer extends StatelessWidget {
  const _LightroomPanelScrubPlayer({
    required this.progress,
    required this.scheme,
  });

  final double progress;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final t = (math.sin((progress * 2 * math.pi) - (math.pi / 2)) + 1) / 2;
    final ev = (t - 0.35) * 1.8;
    final evText = '${ev >= 0 ? '+' : ''}${ev.toStringAsFixed(2)} EV';

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          // Left: Miniature darkroom canvas with live tonal response
          Expanded(
            flex: 5,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: Radii.smAll,
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.45),
                  width: 0.75,
                ),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(
                      const Color(0xFF141E30),
                      const Color(0xFF4CA1AF),
                      t.clamp(0.0, 1.0),
                    )!,
                    Color.lerp(
                      const Color(0xFF243B55),
                      const Color(0xFFFFB86C),
                      t.clamp(0.0, 1.0),
                    )!,
                  ],
                ),
              ),
              child: Stack(
                children: [
                  // Mini landscape silhouette
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _MiniScenePainter(
                        warmth: t,
                        maskOpacity: 0.0,
                        accent: scheme.primary,
                      ),
                    ),
                  ),
                  // Mini histogram overlay top-left
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      width: 46,
                      height: 20,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: Radii.xsAll,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.14),
                          width: 0.5,
                        ),
                      ),
                      child: CustomPaint(
                        painter: _MiniHistogramPainter(shift: t),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 5,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: Radii.xsAll,
                      ),
                      child: Text(
                        evText,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Right: Lightroom-style panel sliders & touch beacon
          Expanded(
            flex: 6,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.center,
              child: SizedBox(
                width: 210,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MockSliderRow(
                      label: 'Exposure',
                      fraction: t,
                      active: true,
                      scheme: scheme,
                      showBeacon: true,
                    ),
                    const SizedBox(height: 4),
                    _MockSliderRow(
                      label: 'Contrast',
                      fraction: (0.45 + 0.35 * (1 - t)).clamp(0.0, 1.0),
                      active: false,
                      scheme: scheme,
                    ),
                    const SizedBox(height: 4),
                    _MockSliderRow(
                      label: 'Highlights',
                      fraction: (0.25 + 0.4 * t).clamp(0.0, 1.0),
                      active: false,
                      scheme: scheme,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MockSliderRow extends StatelessWidget {
  const _MockSliderRow({
    required this.label,
    required this.fraction,
    required this.active,
    required this.scheme,
    this.showBeacon = false,
  });

  final String label;
  final double fraction;
  final bool active;
  final ColorScheme scheme;
  final bool showBeacon;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? scheme.onSurface : scheme.onSurfaceVariant,
              ),
            ),
            if (active)
              Text(
                '2× Tap Reset',
                style: TextStyle(
                  fontSize: 8.5,
                  color: scheme.primary.withValues(alpha: 0.85),
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            final thumbX = (fraction * w).clamp(6.0, w - 6.0);
            return SizedBox(
              height: 12,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  Container(
                    height: 3,
                    decoration: BoxDecoration(
                      color: scheme.onSurface.withValues(alpha: 0.15),
                      borderRadius: Radii.pillAll,
                    ),
                  ),
                  Positioned(
                    left: w * 0.5 - 0.75,
                    child: Container(
                      width: 1.5,
                      height: 8,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  Positioned(
                    left: math.min(w * 0.5, thumbX),
                    width: (thumbX - w * 0.5).abs(),
                    child: Container(
                      height: 3,
                      color: active
                          ? scheme.primary
                          : scheme.onSurfaceVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  Positioned(
                    left: thumbX - 5,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: scheme.surfaceContainerLowest,
                        border: Border.all(
                          color: active ? scheme.primary : scheme.onSurfaceVariant,
                          width: 1.75,
                        ),
                      ),
                    ),
                  ),
                  if (showBeacon)
                    Positioned(
                      left: thumbX - 8,
                      top: 2,
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: scheme.primary.withValues(alpha: 0.22),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 6. Tone Curve & Color Grading Wheels Mockup
// ---------------------------------------------------------------------------

class _ToneCurveAndWheelsPlayer extends StatelessWidget {
  const _ToneCurveAndWheelsPlayer({
    required this.progress,
    required this.scheme,
  });

  final double progress;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final angle = progress * 2 * math.pi;
    final bend = math.sin(angle) * 0.22;

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          // Left: Animated Cubic Tone Curve
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: Radii.smAll,
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.45),
                  width: 0.75,
                ),
              ),
              child: CustomPaint(
                painter: _MockCurvePainter(
                  bend: bend,
                  accent: scheme.primary,
                  gridColor: scheme.onSurface,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Right: Animated Color Grading Wheel
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: CustomPaint(
                      painter: _MockWheelPainter(
                        angle: angle,
                        scheme: scheme,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Spline + 3-Way Wheels',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 7. AI Mask & Rubylith Overlay Mockup
// ---------------------------------------------------------------------------

class _AiMaskRubylithPlayer extends StatelessWidget {
  const _AiMaskRubylithPlayer({
    required this.progress,
    required this.scheme,
  });

  final double progress;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final t = (math.sin((progress * 2 * math.pi) - (math.pi / 2)) + 1) / 2;

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          Expanded(
            flex: 6,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: Radii.smAll,
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.45),
                  width: 0.75,
                ),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF1A2A3A), Color(0xFF2B3A42)],
                ),
              ),
              child: ClipRRect(
                borderRadius: Radii.smAll,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _MiniScenePainter(
                          warmth: 0.5,
                          maskOpacity: (0.25 + 0.45 * t).clamp(0.0, 0.7),
                          accent: const Color(0xFFE53935),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE53935).withValues(alpha: 0.85),
                          borderRadius: Radii.xsAll,
                        ),
                        child: const Text(
                          'RUBYLITH MASK',
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome, size: 13, color: scheme.primary),
                    const SizedBox(width: 4),
                    Text(
                      'Subject + Sky',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                _MockSliderRow(
                  label: 'Local Exp',
                  fraction: (0.5 + 0.35 * t).clamp(0.0, 1.0),
                  active: true,
                  scheme: scheme,
                ),
                const SizedBox(height: 4),
                Text(
                  'Tap Subject · Paint · Feather',
                  style: TextStyle(
                    fontSize: 9,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 8. 3-Finger Speed Editor Macros Mockup
// ---------------------------------------------------------------------------

class _SpeedEditorMacrosPlayer extends StatelessWidget {
  const _SpeedEditorMacrosPlayer({
    required this.progress,
    required this.scheme,
  });

  final double progress;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final isCopyPhase = progress < 0.5;
    final phaseT = isCopyPhase ? progress * 2 : (progress - 0.5) * 2;
    final dy = isCopyPhase ? (1 - phaseT) * 26 - 13 : 0.0;
    final dx = isCopyPhase ? 0.0 : (1 - phaseT) * 32 - 16;

    return Padding(
      padding: const EdgeInsets.all(8),
      child: Row(
        children: [
          Expanded(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Transform.translate(
                  offset: Offset(dx, dy),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _TouchPoint(scheme: scheme, label: '1'),
                      const SizedBox(width: 4),
                      _TouchPoint(scheme: scheme, label: '2'),
                      const SizedBox(width: 4),
                      _TouchPoint(scheme: scheme, label: '3'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            width: 132,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.16),
              borderRadius: Radii.pillAll,
              border: Border.all(
                color: scheme.primary.withValues(alpha: 0.85),
                width: 1.0,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isCopyPhase ? Icons.copy_rounded : Icons.skip_next_rounded,
                  size: 15,
                  color: scheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isCopyPhase ? '3-Finger ↑ Copy' : '3-Finger ← Next',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: scheme.primary,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniScenePainter extends CustomPainter {
  const _MiniScenePainter({
    required this.warmth,
    required this.maskOpacity,
    required this.accent,
  });

  final double warmth;
  final double maskOpacity;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    // Horizon hills
    final path = Path()
      ..moveTo(0, size.height * 0.72)
      ..quadraticBezierTo(
        size.width * 0.28,
        size.height * 0.45,
        size.width * 0.56,
        size.height * 0.65,
      )
      ..quadraticBezierTo(
        size.width * 0.8,
        size.height * 0.5,
        size.width,
        size.height * 0.68,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = Color.lerp(
          const Color(0xFF0E1520),
          const Color(0xFF283C4F),
          warmth,
        )!,
    );

    // Subject circle / sun
    final sunCenter = Offset(size.width * 0.68, size.height * 0.34);
    canvas.drawCircle(
      sunCenter,
      12,
      Paint()
        ..color = Color.lerp(
          const Color(0xFF6B8BAE),
          const Color(0xFFFFCF70),
          warmth,
        )!,
    );

    if (maskOpacity > 0) {
      canvas.drawCircle(
        sunCenter,
        18,
        Paint()..color = accent.withValues(alpha: maskOpacity),
      );
      canvas.drawPath(
        path,
        Paint()..color = accent.withValues(alpha: maskOpacity * 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(_MiniScenePainter old) =>
      old.warmth != warmth || old.maskOpacity != maskOpacity;
}

class _MiniHistogramPainter extends CustomPainter {
  const _MiniHistogramPainter({required this.shift});
  final double shift;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(0, size.height);
    for (int i = 0; i <= 16; i++) {
      final x = (i / 16) * size.width;
      final norm = (i / 16) - (0.25 + shift * 0.45);
      final h = math.exp(-norm * norm * 16) * size.height * 0.85;
      path.lineTo(x, size.height - h);
    }
    path.lineTo(size.width, size.height);
    path.close();
    canvas.drawPath(
      path,
      Paint()..color = Colors.white.withValues(alpha: 0.72),
    );
  }

  @override
  bool shouldRepaint(_MiniHistogramPainter old) => old.shift != shift;
}

class _MockCurvePainter extends CustomPainter {
  const _MockCurvePainter({
    required this.bend,
    required this.accent,
    this.gridColor = Colors.white,
  });
  final double bend;
  final Color accent;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.12)
      ..strokeWidth = 0.75;
    for (final f in [0.25, 0.5, 0.75]) {
      canvas.drawLine(
        Offset(size.width * f, 0),
        Offset(size.width * f, size.height),
        gridPaint,
      );
      canvas.drawLine(
        Offset(0, size.height * f),
        Offset(size.width, size.height * f),
        gridPaint,
      );
    }
    // Diagonal reference
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, 0),
      Paint()
        ..color = gridColor.withValues(alpha: 0.22)
        ..strokeWidth = 1,
    );

    final path = Path()..moveTo(0, size.height);
    final p1 = Offset(
      size.width * 0.3,
      size.height * (0.7 + bend * 0.5).clamp(0.1, 0.9),
    );
    final p2 = Offset(
      size.width * 0.7,
      size.height * (0.3 - bend * 0.5).clamp(0.1, 0.9),
    );
    path.cubicTo(
      p1.dx,
      p1.dy,
      p2.dx,
      p2.dy,
      size.width,
      0,
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    for (final p in [p1, p2]) {
      canvas.drawCircle(p, 3.5, Paint()..color = gridColor);
      canvas.drawCircle(
        p,
        3.5,
        Paint()
          ..color = accent
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_MockCurvePainter old) =>
      old.bend != bend || old.accent != accent;
}

class _MockWheelPainter extends CustomPainter {
  const _MockWheelPainter({required this.angle, required this.scheme});
  final double angle;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) / 2 - 4;

    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = const SweepGradient(
          colors: [
            Color(0xFFFF5E73),
            Color(0xFFFFB247),
            Color(0xFF4CD97B),
            Color(0xFF3898FF),
            Color(0xFFE95FD5),
            Color(0xFFFF5E73),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: r))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.0,
    );
    canvas.drawCircle(
      center,
      r - 4,
      Paint()..color = scheme.surfaceContainerLowest,
    );

    final puck = center + Offset(math.cos(angle) * r * 0.45, math.sin(angle) * r * 0.45);
    canvas.drawLine(
      center,
      puck,
      Paint()
        ..color = scheme.primary.withValues(alpha: 0.5)
        ..strokeWidth = 1.2,
    );
    canvas.drawCircle(puck, 4.5, Paint()..color = scheme.primary);
    canvas.drawCircle(
      puck,
      4.5,
      Paint()
        ..color = scheme.onSurface
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(_MockWheelPainter old) => old.angle != angle;
}
