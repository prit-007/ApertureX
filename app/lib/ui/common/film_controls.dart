import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../edit/active_image.dart';
import '../../edit/denoise_twin.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe_controller.dart';
import '../../engine/engine.dart';
import 'parameter_control.dart';

/// Film emulation controls: photochemical red halation, multi-pass optical bloom,
/// and physical archival emulsion dust & scratches.
///
/// Organized into collapsible ExpansionTile groups so users can focus on one
/// film effect at a time without cognitive overload.
class FilmControls extends ConsumerWidget {
  const FilmControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Theme(
      data: Theme.of(context).copyWith(
        dividerColor: Colors.transparent,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        expansionTileTheme: const ExpansionTileThemeData(
          shape: RoundedRectangleBorder(),
          collapsedShape: RoundedRectangleBorder(),
          tilePadding: EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        ),
      ),
      child: ListView(
        physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
        padding: const EdgeInsets.only(bottom: 12, top: 2),
        children: [
          const ExpansionTile(
            initiallyExpanded: true,
            title: _PanelTitle('Halation'),
            children: [
              _ParamPad(Parameter.filmHalation),
              _ParamPad(Parameter.filmHalationRadius),
              _ParamPad(Parameter.filmHalationThreshold),
            ],
          ),
          const ExpansionTile(
            initiallyExpanded: true,
            title: _PanelTitle('Optical Bloom'),
            children: [
              _ParamPad(Parameter.filmBloom),
              _ParamPad(Parameter.filmBloomRadius),
              _ParamPad(Parameter.filmBloomThreshold),
            ],
          ),
          const ExpansionTile(
            initiallyExpanded: true,
            title: _PanelTitle('Film Emulsion'),
            children: [
              _ParamPad(Parameter.filmDust),
              _ParamPad(Parameter.filmScratches),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  key: const Key('film-joint-colour-nr'),
                  avatar: const Icon(Icons.blur_on, size: 16),
                  label: const Text('Joint Colour NR'),
                  onPressed: () async {
                    final notifier = ref.read(recipeControllerProvider.notifier);
                    notifier.update(Parameter.denoiseChroma, 0.35);
                    notifier.commit(label: 'Joint Colour NR');
                    final bytes = ref.read(activeImageBytesProvider);
                    if (bytes != null && AxEngine.isNativeInitialized) {
                      final decoded = await AxEngine.decodeAnalysisProxy(bytes);
                      await applyJointColourNr(
                        decoded.rgba,
                        width: decoded.width,
                        height: decoded.height,
                        strength: 0.35,
                      );
                    }
                  },
                ),
                ActionChip(
                  key: const Key('film-hdr-edit'),
                  avatar: const Icon(Icons.hdr_on, size: 16),
                  label: const Text('HDR Headroom'),
                  onPressed: () {
                    final notifier = ref.read(recipeControllerProvider.notifier);
                    notifier.update(Parameter.highlights, -0.25);
                    notifier.commit(label: 'HDR Edit');
                    if (AxEngine.isNativeInitialized) {
                      AxEngine.engineExecute(
                        'develop.hdr',
                        paramsJson: '{"maxEv":2.0,"sdrHighlights":-0.25}',
                      ).catchError((_) => '{}');
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Uppercase section title used inside FilmControls ExpansionTiles.
class _PanelTitle extends StatelessWidget {
  const _PanelTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Text(
        title.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          letterSpacing: 1.2,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      );
}

/// Pads a ParameterControl with tight 12px horizontal, 2px vertical spacing.
class _ParamPad extends StatelessWidget {
  const _ParamPad(this.param);
  final Parameter param;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        child: ParameterControl(parameter: param),
      );
}
