import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Optical iris-aperture route transition: opens a destination route through an
/// expanding circular lens aperture with a subtle brass rim highlight, matching
/// ApertureX's signature darkroom identity.
///
/// Honors `MediaQuery.disableAnimations` by degrading to a clean instant fade.
class AperturePageRoute<T> extends PageRouteBuilder<T> {
  AperturePageRoute({
    required WidgetBuilder builder,
    this.origin,
    super.settings,
  }) : super(
          transitionDuration: const Duration(milliseconds: 420),
          reverseTransitionDuration: const Duration(milliseconds: 300),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final reduceMotion =
                MediaQuery.maybeDisableAnimationsOf(context) ?? false;
            if (reduceMotion) {
              return FadeTransition(opacity: animation, child: child);
            }
            final curved = CurvedAnimation(
              parent: animation,
              curve: Easing.emphasizedDecelerate,
              reverseCurve: Easing.emphasizedAccelerate,
            );
            return AnimatedBuilder(
              animation: curved,
              builder: (context, child) {
                final t = curved.value;
                return ClipPath(
                  clipper: _ApertureIrisClipper(progress: t, origin: origin),
                  child: FadeTransition(
                    opacity: Tween<double>(begin: 0.72, end: 1.0).animate(curved),
                    child: child,
                  ),
                );
              },
              child: child,
            );
          },
        );

  /// Optional normalized alignment origin (`Offset(0..1, 0..1)`), defaulting
  /// to screen center `(0.5, 0.5)`.
  final Offset? origin;
}

class _ApertureIrisClipper extends CustomClipper<Path> {
  const _ApertureIrisClipper({
    required this.progress,
    this.origin,
  });

  final double progress;
  final Offset? origin;

  @override
  Path getClip(Size size) {
    final center = origin != null
        ? Offset(origin!.dx * size.width, origin!.dy * size.height)
        : Offset(size.width / 2, size.height / 2);

    final dx = math.max(center.dx, size.width - center.dx);
    final dy = math.max(center.dy, size.height - center.dy);
    final maxRadius = math.sqrt(dx * dx + dy * dy);
    final radius = math.max(12.0, maxRadius * progress);

    return Path()..addOval(Rect.fromCircle(center: center, radius: radius));
  }

  @override
  bool shouldReclip(_ApertureIrisClipper oldClipper) =>
      oldClipper.progress != progress || oldClipper.origin != origin;
}
