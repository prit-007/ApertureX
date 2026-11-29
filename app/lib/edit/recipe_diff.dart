import 'package:material_ui/material_ui.dart';

import '../core/theme/design_tokens.dart';
import 'recipe.dart';

/// A single changed scalar parameter between two [EditRecipe] instances.
class RecipeParamDelta {
  const RecipeParamDelta({
    required this.label,
    required this.before,
    required this.after,
  });

  final String label;
  final double before;
  final double after;

  double get delta => after - before;

  String get formattedDelta {
    final d = delta;
    final sign = d >= 0 ? '+' : '';
    return '$sign${d.toStringAsFixed(2)}';
  }
}

/// Computes human-readable parameter deltas between two [EditRecipe]s for
/// Snapshot A/B comparison, Paste Preview, and Preset Diff Inspection.
class RecipeDiff {
  const RecipeDiff._();

  static List<RecipeParamDelta> compute(EditRecipe before, EditRecipe after) {
    final candidates = <(String, double, double)>[
      ('Exposure', before.exposure, after.exposure),
      ('Contrast', before.contrast, after.contrast),
      ('Highlights', before.highlights, after.highlights),
      ('Shadows', before.shadows, after.shadows),
      ('Whites', before.whites, after.whites),
      ('Blacks', before.blacks, after.blacks),
      ('Clarity', before.clarity, after.clarity),
      ('Texture', before.texture, after.texture),
      ('Dehaze', before.dehaze, after.dehaze),
      ('Temperature', before.temperature, after.temperature),
      ('Tint', before.tint, after.tint),
      ('Vibrance', before.vibrance, after.vibrance),
      ('Saturation', before.saturation, after.saturation),
      ('Sharpen', before.sharpen, after.sharpen),
      ('Vignette', before.vignette, after.vignette),
      ('Grain', before.grain, after.grain),
      ('Shadow Hue', before.gradeShadowHue, after.gradeShadowHue),
      ('Shadow Sat', before.gradeShadowSat, after.gradeShadowSat),
      ('Midtone Hue', before.gradeMidHue, after.gradeMidHue),
      ('Midtone Sat', before.gradeMidSat, after.gradeMidSat),
      ('Highlight Hue', before.gradeHighlightHue, after.gradeHighlightHue),
      ('Highlight Sat', before.gradeHighlightSat, after.gradeHighlightSat),
      ('Blur Amount', before.blurAmount, after.blurAmount),
    ];
    return [
      for (final (label, a, b) in candidates)
        if ((b - a).abs() > 1e-4)
          RecipeParamDelta(label: label, before: a, after: b),
    ];
  }
}

/// Modal inspector showing parameter-by-parameter deltas between two recipes.
class RecipeDiffSheet extends StatelessWidget {
  const RecipeDiffSheet({
    super.key,
    required this.title,
    required this.before,
    required this.after,
  });

  final String title;
  final EditRecipe before;
  final EditRecipe after;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required EditRecipe before,
    required EditRecipe after,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => RecipeDiffSheet(title: title, before: before, after: after),
    );
  }

  @override
  Widget build(BuildContext context) {
    final deltas = RecipeDiff.compute(before, after);
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(Insets.lg),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.xl)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: Insets.sm),
          if (deltas.isEmpty)
            Text(
              'No parameter differences detected.',
              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: deltas.length,
                separatorBuilder: (_, _) => const SizedBox(height: 6),
                itemBuilder: (_, i) {
                  final d = deltas[i];
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: ProSurface.panel(scheme, borderRadius: Radii.mdAll),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(d.label, style: theme.textTheme.bodySmall),
                        ),
                        Text(
                          '${d.before.toStringAsFixed(2)} → ${d.after.toStringAsFixed(2)}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: ProSurface.pill(scheme, selected: true),
                          child: Text(
                            d.formattedDelta,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
