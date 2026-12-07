import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../edit/parameter.dart';
import '../../edit/recipe_controller.dart';
import '../../features/lens/lens_database.dart';
import '../../l10n/app_strings.dart';
import 'app_primitives.dart';
import 'app_sheet.dart';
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
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('optics-match-lens-profile'),
          icon: const Icon(Icons.lens_outlined, size: 18),
          label: Text(AppStrings.of(context).opticsMatchLensProfile),
          onPressed: () {
            showAppSheet(
              context,
              SafeArea(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: LensDatabase.lenses.length,
                    itemBuilder: (sheetContext, index) {
                      final profile = LensDatabase.lenses[index];
                      return ListTile(
                        title: Text(profile.displayName),
                        subtitle: Text(
                          '${profile.mount} · ${profile.focalRangeLabel}',
                        ),
                        onTap: () {
                          notifier.setProfileCorrections(true);
                          notifier.update(
                            Parameter.profileDistortion,
                            profile.distortionCorrection / 100.0,
                          );
                          notifier.update(
                            Parameter.profileVignetting,
                            profile.vignetteCorrection / 100.0,
                          );
                          Navigator.of(sheetContext).maybePop();
                        },
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
