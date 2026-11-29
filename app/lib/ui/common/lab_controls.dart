import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe_controller.dart';
import 'app_primitives.dart';
import 'parameter_control.dart';

/// Supported community/pro shader & optical cinema FX lab presets.
enum ShaderLabPreset {
  none(0, 'None'),
  vhs(1, 'VHS Retro'),
  prism(2, 'Prism Dispersion'),
  crt(3, 'CRT Scanlines'),
  pixelate(4, 'Pixelate'),
  proMist(5, 'Black Pro-Mist'),
  halation(6, '800T Halation'),
  anamorphic(7, 'Anamorphic Streak'),
  orton(8, 'Orton Glow');

  const ShaderLabPreset(this.id, this.label);
  final int id;
  final String label;

  static ShaderLabPreset fromId(int id) {
    return ShaderLabPreset.values.firstWhere(
      (p) => p.id == id,
      orElse: () => ShaderLabPreset.none,
    );
  }
}

/// Optical & Cinema FX Lab: Black Pro-Mist diffusion, 800T halation,
/// anamorphic streak flare, prism dispersion, VHS, CRT, and pixelation.
class LabControls extends ConsumerWidget {
  const LabControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shaderLabPreset = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.shaderLabPreset),
    );
    final notifier = ref.read(recipeControllerProvider.notifier);
    final activePreset = ShaderLabPreset.fromId(shaderLabPreset);
    final scheme = Theme.of(context).colorScheme;

    return ListView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        const SectionHeader('Optical & Cinema FX Lab'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in ShaderLabPreset.values)
                GestureDetector(
                  key: Key('lab-preset-${preset.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    notifier.setShaderLabPreset(preset.id);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 130),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: ProSurface.pill(
                      scheme,
                      selected: preset == activePreset,
                    ),
                    child: Text(
                      preset.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: preset == activePreset
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: preset == activePreset
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (activePreset != ShaderLabPreset.none) ...[
          const SectionHeader('Shader Parameters'),
          const ParameterControl(parameter: Parameter.shaderParam1),
          const ParameterControl(parameter: Parameter.shaderParam2),
          const ParameterControl(parameter: Parameter.shaderParam3),
        ],
      ],
    );
  }
}
