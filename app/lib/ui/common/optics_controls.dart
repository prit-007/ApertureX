import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../edit/parameter.dart';
import '../../edit/recipe_controller.dart';
import '../../l10n/app_strings.dart';
import 'app_primitives.dart';
import 'parameter_control.dart';
import 'pro_controls.dart';

/// Optics controls: chromatic aberration removal, defringe, and lens profile corrections.
class OpticsControls extends ConsumerWidget {
  const OpticsControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final removeCA = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.removeChromaticAberration),
    );
    final profileCorrections = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.profileCorrections),
    );
    final notifier = ref.read(recipeControllerProvider.notifier);

    return ListView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      children: [
        SectionHeader(AppStrings.of(context).opticsRemoveCA),
        ProToggleRow(
          icon: Icons.blur_circular_outlined,
          title: AppStrings.of(context).opticsRemoveCA,
          subtitle: AppStrings.of(context).opticsRemoveCASubtitle,
          value: removeCA,
          onChanged: (val) => notifier.setRemoveChromaticAberration(val),
        ),
        const SectionHeader('Defringe (Axial CA)'),
        const ParameterControl(parameter: Parameter.defringePurpleAmount),
        const ParameterControl(parameter: Parameter.defringeGreenAmount),
        SectionHeader(AppStrings.of(context).opticsEnableProfile),
        ProToggleRow(
          icon: Icons.camera_outlined,
          title: AppStrings.of(context).opticsEnableProfile,
          subtitle: AppStrings.of(context).opticsProfileSubtitle,
          value: profileCorrections,
          onChanged: (val) => notifier.setProfileCorrections(val),
        ),
        if (profileCorrections) ...[
          const ParameterControl(parameter: Parameter.profileDistortion),
          const ParameterControl(parameter: Parameter.profileVignetting),
        ],
      ],
    );
  }
}
