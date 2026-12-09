import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/adjustment_layer.dart';
import '../../edit/mask_effect.dart';
import '../../edit/mask_effects_provider.dart';
import '../../edit/recipe_controller.dart';
import '../common/app_sheet.dart';

/// The saved mask effects (Phase 12).
///
/// The list is the engine's `mask.effects` store; every mutation goes back
/// through the engine commands, so the Rust session stays authoritative.
class MaskEffectsSheet extends ConsumerStatefulWidget {
  const MaskEffectsSheet({super.key, this.layer});

  /// The mask layer the "Save current" action captures.
  final AdjustmentLayer? layer;

  static Future<void> show(BuildContext context, {AdjustmentLayer? layer}) {
    return showAppSheet<void>(
      context,
      MaskEffectsSheet(layer: layer),
    );
  }

  @override
  ConsumerState<MaskEffectsSheet> createState() => _MaskEffectsSheetState();
}

class _MaskEffectsSheetState extends ConsumerState<MaskEffectsSheet> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() => ref.read(maskEffectsProvider.notifier).refresh());
  }

  Future<void> _saveCurrent() async {
    final layer = widget.layer;
    if (layer == null) return;
    final controller = ref.read(recipeControllerProvider.notifier);
    final name = await _askName(context, title: 'Save effect');
    if (name == null || name.trim().isEmpty) return;
    final effect = MaskEffect(
      name: name.trim(),
      group: 'General',
      adjust: MaskEffectAdjust(
        exposure: layer.exposure,
        contrast: layer.contrast,
        highlights: layer.highlights,
        shadows: layer.shadows,
        saturation: layer.saturation,
        temperature: layer.temperature,
      ),
      fields: const <String>[
        'exposure',
        'contrast',
        'highlights',
        'shadows',
        'saturation',
        'temperature',
      ],
    );
    await ref.read(maskEffectsProvider.notifier).save(effect);
    if (!mounted) return;
    controller.commit(label: 'Save mask effect');
    HapticFeedback.selectionClick();
  }

  Future<void> _rename(MaskEffect effect) async {
    final name = await _askName(context, title: 'Rename effect', initial: effect.name);
    if (name == null || name.trim().isEmpty) return;
    await ref.read(maskEffectsProvider.notifier).rename(effect.name, name.trim());
  }

  Future<void> _export(MaskEffect effect) async {
    final json = await ref.read(maskEffectsProvider.notifier).export(effect.name);
    if (json == null) return;
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Effect copied as .lceffect JSON')),
    );
  }

  Future<String?> _askName(
    BuildContext context, {
    required String title,
    String initial = '',
  }) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const Key('mask-effect-name-field'),
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('mask-effect-name-confirm'),
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effects = ref.watch(maskEffectsProvider);
    final scheme = Theme.of(context).colorScheme;

    return AppSheet(
      title: 'Mask Effects',
      subtitle: '${effects.length} saved',
      children: [
        Row(
          children: [
            OutlinedButton.icon(
              key: const Key('mask-effects-save-current'),
              icon: const Icon(Icons.bookmark_add_outlined, size: 16),
              label: const Text('Save current'),
              onPressed: widget.layer == null ? null : _saveCurrent,
            ),
            const SizedBox(width: Insets.sm),
            OutlinedButton.icon(
              key: const Key('mask-effects-refresh'),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Refresh'),
              onPressed: () => ref.read(maskEffectsProvider.notifier).refresh(),
            ),
          ],
        ),
        const SizedBox(height: Insets.sm),
        if (effects.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: Insets.lg),
            child: Center(child: Text('No saved effects yet')),
          )
        else
          for (final effect in effects)
            ListTile(
              key: Key('mask-effect-row-${effect.name}'),
              dense: true,
              leading: IconButton(
                key: Key('mask-effect-favorite-${effect.name}'),
                tooltip: effect.favorite ? 'Unfavorite' : 'Favorite',
                iconSize: 18,
                icon: Icon(
                  effect.favorite ? Icons.star : Icons.star_border,
                  color: effect.favorite ? scheme.primary : null,
                ),
                onPressed: () => ref
                    .read(maskEffectsProvider.notifier)
                    .setFavorite(effect.name, !effect.favorite),
              ),
              title: Text(effect.name),
              subtitle: Text(effect.group),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: Key('mask-effect-rename-${effect.name}'),
                    tooltip: 'Rename',
                    iconSize: 18,
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _rename(effect),
                  ),
                  IconButton(
                    key: Key('mask-effect-duplicate-${effect.name}'),
                    tooltip: 'Duplicate',
                    iconSize: 18,
                    icon: const Icon(Icons.copy_outlined),
                    onPressed: () =>
                        ref.read(maskEffectsProvider.notifier).duplicate(effect.name),
                  ),
                  IconButton(
                    key: Key('mask-effect-export-${effect.name}'),
                    tooltip: 'Export .lceffect',
                    iconSize: 18,
                    icon: const Icon(Icons.upload_file_outlined),
                    onPressed: () => _export(effect),
                  ),
                  IconButton(
                    key: Key('mask-effect-delete-${effect.name}'),
                    tooltip: 'Delete',
                    iconSize: 18,
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () =>
                        ref.read(maskEffectsProvider.notifier).delete(effect.name),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}
