import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/haptics.dart';
import '../edit/parameter.dart';
import '../edit/recipe_controller.dart';
import '../ui/edit_activity.dart';
import 'histogram_view.dart';
import 'scopes_view.dart';

/// The live histogram, made interactive (ADR 0011): dragging the left third
/// adjusts Blacks, the middle Exposure, the right third Whites — desktop-
/// Lightroom ergonomics on a phone, without opening a panel.
class InteractiveHistogram extends ConsumerWidget {
  const InteractiveHistogram({super.key, this.height = 72});

  final double height;

  Parameter _parameterFor(double fraction) {
    if (fraction < 1 / 3) return Parameter.blacks;
    if (fraction > 2 / 3) return Parameter.whites;
    return Parameter.exposure;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final histogram = ref.watch(histogramProvider);
    final scopes = ref.watch(scopesProvider);
    final mode = ref.watch(scopeModeProvider);
    if (histogram == null) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return Stack(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragEnd: (details) {
                final v = details.primaryVelocity ?? 0;
                if (v.abs() > 80) {
                  ref.read(scopeModeProvider.notifier).cycle();
                }
              },
              onHorizontalDragStart: (_) {
                ref.read(editActivityProvider.notifier).begin();
              },
              onHorizontalDragUpdate: (details) {
                final fraction = (details.localPosition.dx / width).clamp(0.0, 1.0);
                final parameter = _parameterFor(fraction);
                final spec = specOf(parameter);
                final delta = details.delta.dx / width;
                final previous = valueOf(
                  ref.read(recipeControllerProvider).recipe,
                  parameter,
                );
                ref.read(recipeControllerProvider.notifier).applyDelta(
                  parameter,
                  delta,
                );
                final next = clampParameter(
                  parameter,
                  previous + delta * spec.scale,
                );
                fireHaptic(hapticFor(previous, next, spec.min, spec.max));
              },
              onHorizontalDragEnd: (_) {
                ref.read(editActivityProvider.notifier).end();
                ref.read(recipeControllerProvider.notifier).commit();
              },
              onHorizontalDragCancel: () {
                ref.read(editActivityProvider.notifier).end();
              },
              child: (mode != ScopeMode.histogram && scopes != null)
                  ? ScopesView(scopes: scopes, mode: mode, height: height)
                  : HistogramView(histogram: histogram, height: height),
            ),
            if (scopes != null)
              Positioned(
                right: 4,
                bottom: 4,
                child: GestureDetector(
                  key: const Key('scope-mode-cycle'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref.read(scopeModeProvider.notifier).cycle();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: Colors.white24, width: 0.75),
                    ),
                    child: Text(
                      mode.shortLabel,
                      style: const TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: Colors.white,
                      ),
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
