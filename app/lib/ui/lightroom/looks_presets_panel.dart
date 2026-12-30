import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:universal_io/io.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/active_image.dart';
import '../../edit/color_match.dart';
import '../../edit/parameter.dart';
import '../../edit/recipe.dart';
import '../../edit/recipe_controller.dart';
import '../../edit/tool_definition.dart';
import '../../engine/engine.dart';
import '../../features/presets/community_preset_model.dart';
import '../../features/presets/community_presets_provider.dart';
import '../../features/presets/preset_catalog.dart';
import '../../features/presets/user_presets_provider.dart';
import '../common/app_sheet.dart';
import '../common/looks_sheet.dart';
import '../common/lut_export_sheet.dart';
import '../common/preset_preview_thumbnail.dart';
import '../common/pro_controls.dart';

/// Panel for applying built-in looks and community presets to the current image.
class LooksPresetsPanel extends ConsumerStatefulWidget {
  const LooksPresetsPanel({super.key});

  @override
  ConsumerState<LooksPresetsPanel> createState() => _LooksPresetsPanelState();
}

class _LooksPresetsPanelState extends ConsumerState<LooksPresetsPanel> {
  String _selectedCategory = 'All';
  String _searchQuery = '';
  bool _searchOpen = false;
  bool _gridView = false;
  bool _synced = false;
  ToolDefinition? _activePresetTool;
  double _activePresetAmount = 1.0;

  static const List<String> _categories = [
    'All',
    'My Looks',
    'Cinema',
    'Anime',
    'Film',
    'Nature',
    'Portraits',
    'Indian & Festive',
    'Travel',
    'Urban',
    'Community',
  ];

  String _mapCatalogCategory(PresetCategory cat) => switch (cat) {
    PresetCategory.all => 'All',
    PresetCategory.cinema => 'Cinema',
    PresetCategory.anime => 'Anime',
    PresetCategory.nature => 'Nature',
    PresetCategory.portrait => 'Portraits',
    PresetCategory.indian => 'Indian & Festive',
    PresetCategory.travel => 'Travel',
    PresetCategory.urban => 'Urban',
    PresetCategory.film => 'Film',
  };

  bool _matchesCategory(String itemCategory, String selectedCategory) {
    if (selectedCategory == 'All') return true;
    if (selectedCategory == itemCategory) return true;
    final s = selectedCategory.toLowerCase();
    final c = itemCategory.toLowerCase();
    return c.contains(s) || s.contains(c);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!_synced && mounted) {
        _synced = true;
        await ref.read(communityPresetsProvider.notifier).syncWithGitHub();
        if (mounted) setState(() {});
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final notifier = ref.read(recipeControllerProvider.notifier);
    final communityState = ref.watch(communityPresetsProvider);
    final userPresets = ref.watch(userPresetsProvider);

    // ---- Unified preset list: My Looks + Catalog + Community + Builtins ----
    final allItems = <_PresetItem>[];
    final seenNames = <String>{};

    // 0. User-saved custom presets ("My Looks")
    for (final tool in userPresets) {
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        if (!tool.name.toLowerCase().contains(q) &&
            !tool.description.toLowerCase().contains(q)) {
          continue;
        }
      }
      if (!_matchesCategory('My Looks', _selectedCategory)) continue;
      seenNames.add(tool.name.toLowerCase());
      allItems.add(_PresetItem.builtin(tool, 'My Looks', () {
        HapticFeedback.lightImpact();
        setState(() {
          _activePresetTool = tool;
          _activePresetAmount = 1.0;
        });
        notifier.applyTool(tool);
        notifier.commit(label: 'Applied ${tool.name}');
      }));
    }

    // 1. All rich catalog presets from LooksSheet (Movie looks, anime styles, nature, portrait, indian, film)
    for (final p in PresetCatalog.allPresets) {
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        if (!p.name.toLowerCase().contains(q) &&
            !p.description.toLowerCase().contains(q) &&
            !p.reference.toLowerCase().contains(q)) {
          continue;
        }
      }
      final catLabel = _mapCatalogCategory(p.category);
      if (!_matchesCategory(catLabel, _selectedCategory)) {
        continue;
      }
      seenNames.add(p.name.toLowerCase());
      allItems.add(_PresetItem.catalog(p, catLabel, () {
        HapticFeedback.lightImpact();
        setState(() {
          _activePresetTool = p.tool;
          _activePresetAmount = 1.0;
        });
        notifier.applyTool(p.tool);
        notifier.commit(label: 'Applied ${p.name}');
      }));
    }

    // 2. Community Hub presets
    final communityPresets = communityState.presets.where((preset) {
      if (_selectedCategory != 'All' &&
          _selectedCategory != 'Community' &&
          !_matchesCategory(preset.category, _selectedCategory)) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        return preset.name.toLowerCase().contains(q) ||
            preset.description.toLowerCase().contains(q) ||
            preset.author.toLowerCase().contains(q) ||
            preset.tags.any((t) => t.toLowerCase().contains(q));
      }
      return true;
    });
    for (final preset in communityPresets) {
      if (seenNames.contains(preset.name.toLowerCase())) continue;
      seenNames.add(preset.name.toLowerCase());
      final communityTool = ToolDefinition(
        name: preset.name,
        description: preset.description,
        params: preset.params ?? const {},
      );
      allItems.add(_PresetItem.community(preset, () {
        HapticFeedback.lightImpact();
        setState(() {
          _activePresetTool = communityTool;
          _activePresetAmount = 1.0;
        });
        ref.read(communityPresetsProvider.notifier).applyPreset(ref, preset);
      }));
    }

    // 3. Fallback Builtins (if any extra exist in ToolLibrary)
    for (final tool in ToolLibrary.builtins) {
      if (seenNames.contains(tool.name.toLowerCase())) continue;
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        if (!tool.name.toLowerCase().contains(q) &&
            !tool.description.toLowerCase().contains(q)) {
          continue;
        }
      }
      allItems.add(_PresetItem.builtin(tool, 'Film', () {
        HapticFeedback.lightImpact();
        setState(() {
          _activePresetTool = tool;
          _activePresetAmount = 1.0;
        });
        notifier.applyTool(tool);
        notifier.commit(label: 'Applied ${tool.name}');
      }));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top compact header & actions bar
        Padding(
          padding: const EdgeInsets.fromLTRB(Insets.md, Insets.xs, Insets.md, Insets.xs),
          child: Row(
            children: [
              Icon(Icons.movie_filter_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        'Looks & Presets',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: ProSurface.pill(scheme, selected: true),
                      child: Text(
                        '${allItems.length}',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('preset-layout-toggle'),
                icon: Icon(
                  _gridView ? Icons.view_carousel_outlined : Icons.grid_view_rounded,
                  size: 18,
                ),
                tooltip: _gridView ? 'Filmstrip View' : 'Grid View',
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onPressed: () => setState(() => _gridView = !_gridView),
              ),
              IconButton(
                key: const Key('preset-save-custom-btn'),
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                tooltip: 'Save Current Look',
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onPressed: () => _saveCurrentLook(context, ref),
              ),
              IconButton(
                key: const Key('preset-search-toggle'),
                icon: Icon(_searchOpen ? Icons.close : Icons.search, size: 18),
                tooltip: 'Search Presets',
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onPressed: () {
                  setState(() {
                    _searchOpen = !_searchOpen;
                    if (!_searchOpen) _searchQuery = '';
                  });
                },
              ),
              IconButton(
                key: const Key('preset-steal-look-btn'),
                icon: const Icon(Icons.colorize_outlined, size: 18),
                tooltip: 'Steal Look from Photo',
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onPressed: () => _stealLookFromPhoto(context, ref),
              ),
              IconButton(
                key: const Key('preset-scan-qr-btn'),
                icon: const Icon(Icons.qr_code_scanner, size: 18),
                tooltip: 'Scan QR Look',
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                onPressed: () => showAppSheet(context, const LooksSheet()),
              ),
            ],
          ),
        ),
        if (_searchOpen)
          Padding(
            padding: const EdgeInsets.fromLTRB(Insets.md, 0, Insets.md, Insets.xs),
            child: SizedBox(
              height: 36,
              child: TextField(
                key: const Key('preset-search-input'),
                autofocus: true,
                decoration: InputDecoration(
                  hintText: 'Search movie looks, anime, film…',
                  prefixIcon: const Icon(Icons.search, size: 16),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 14),
                          onPressed: () => setState(() => _searchQuery = ''),
                        )
                      : null,
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(Radii.sm)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                ),
                onChanged: (val) => setState(() => _searchQuery = val),
              ),
            ),
          ),
        // Horizontal category selector pills
        SizedBox(
          height: 34,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: 2),
            itemCount: _categories.length,
            itemBuilder: (context, idx) {
              final cat = _categories[idx];
              final selected = _selectedCategory == cat;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  key: Key('preset-cat-$cat'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedCategory = cat);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: ProSurface.pill(scheme, selected: selected),
                    child: Center(
                      child: Text(
                        cat,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: Insets.xs),
        if (_activePresetTool != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Insets.md, vertical: Insets.xs),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: Insets.sm, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(Radii.sm),
                border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
              ),
              child: Row(
                children: [
                  Icon(Icons.tune, size: 16, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    'Strength ${(_activePresetAmount * 100).round()}%',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: scheme.onSurface,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ProScrubTrack(
                      key: const Key('preset-strength-slider'),
                      value: _activePresetAmount,
                      min: 0.0,
                      max: 2.0,
                      defaultValue: 1.0,
                      height: 28,
                      onChanged: (val) {
                        setState(() => _activePresetAmount = val);
                        notifier.applyTool(_activePresetTool!, amount: val);
                      },
                      onChangeEnd: (_) {
                        notifier.commit(label: _activePresetTool!.name);
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.restart_alt_rounded, size: 15),
                    tooltip: 'Reset Strength (100%)',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() => _activePresetAmount = 1.0);
                      notifier.applyTool(_activePresetTool!, amount: 1.0);
                      notifier.commit(label: _activePresetTool!.name);
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 14),
                    tooltip: 'Dismiss',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _activePresetTool = null),
                  ),
                ],
              ),
            ),
          ),
        // Responsive film scroll view / desktop & foldable grid view
        Expanded(
          child: allItems.isNotEmpty
              ? LayoutBuilder(
                  builder: (context, constraints) {
                    if (_gridView) {
                      final maxExtent = constraints.maxWidth >= 840
                          ? 172.0
                          : (constraints.maxWidth >= 560 ? 152.0 : 138.0);
                      return GridView.builder(
                        key: const Key('preset-responsive-grid'),
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(
                          Insets.md,
                          Insets.xs,
                          Insets.md,
                          Insets.sm,
                        ),
                        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: maxExtent,
                          mainAxisSpacing: Insets.sm,
                          crossAxisSpacing: Insets.sm,
                          childAspectRatio: 0.86,
                        ),
                        itemCount: allItems.length,
                        itemBuilder: (context, idx) => _PresetStripItem(
                          item: allItems[idx],
                          notifier: notifier,
                          inGrid: true,
                        ),
                      );
                    }
                    final baseCardWidth = constraints.maxWidth >= 840
                        ? 172.0
                        : (constraints.maxWidth >= 560 ? 148.0 : 118.0);
                    final heightFit = (constraints.maxHeight * 0.78).clamp(
                      104.0,
                      176.0,
                    );
                    final cardWidth = constraints.maxHeight < 260
                        ? heightFit
                        : baseCardWidth;
                    return ListView.builder(
                      key: const Key('preset-filmstrip-list'),
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(
                        Insets.md,
                        Insets.xs,
                        Insets.md,
                        Insets.sm,
                      ),
                      itemCount: allItems.length,
                      itemBuilder: (context, idx) {
                        final item = allItems[idx];
                        return _PresetStripItem(
                          item: item,
                          notifier: notifier,
                          cardWidth: cardWidth,
                        );
                      },
                    );
                  },
                )
              : Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.style_outlined, size: 32, color: scheme.onSurfaceVariant),
                      const SizedBox(height: Insets.xs),
                      Text(
                        'No presets found in $_selectedCategory',
                        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Future<void> _stealLookFromPhoto(BuildContext context, WidgetRef ref) async {
    final targetBytes = ref.read(activeImageBytesProvider);
    if (targetBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Open a photo first to match a reference look.')),
      );
      return;
    }
    final picked = await FilePicker.pickFile(type: FileType.image);
    if (picked?.path == null) return;
    final refBytes = await File(picked!.path!).readAsBytes();

    final tgt = await AxEngine.decodeAnalysisProxy(targetBytes);
    final refImg = await AxEngine.decodeAnalysisProxy(refBytes);
    final match = await AxEngine.matchReferenceLook(
      targetRgba: tgt.rgba,
      targetW: tgt.width,
      targetH: tgt.height,
      referenceRgba: refImg.rgba,
      refW: refImg.width,
      refH: refImg.height,
    );
    if (!context.mounted) return;
    final controller = ref.read(recipeControllerProvider.notifier);
    final current = ref.read(recipeControllerProvider).recipe;
    final matched = applyColorMatchMap(current, match);
    controller.loadRecipe(matched, label: 'Color Match');
    HapticFeedback.mediumImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Matched tonal & color look from reference photo'),
        action: SnackBarAction(
          label: 'Export .cube',
          onPressed: () {
            showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => const LutExportSheet(),
            );
          },
        ),
      ),
    );
  }

  Future<void> _saveCurrentLook(BuildContext context, WidgetRef ref) async {
    final recipe = ref.read(recipeControllerProvider).recipe;
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Save Look'),
        content: TextField(
          key: const Key('save-look-name-field'),
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'e.g. Evening Film, Warm Portrait',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('save-look-confirm-btn'),
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !mounted) return;
    final tool = toolFromRecipe(name: name, recipe: recipe);
    await ref.read(userPresetsProvider.notifier).savePreset(tool);
    if (!mounted) return;
    setState(() => _selectedCategory = 'My Looks');
    ScaffoldMessenger.of(this.context).showSnackBar(
      SnackBar(content: Text('Saved "${tool.name}" to My Looks')),
    );
  }
}

Parameter? _parameterByName(String name) {
  for (final p in Parameter.values) {
    if (p.name == name) return p;
  }
  return null;
}

bool _itemMatches(_PresetItem item, EditRecipe recipe) {
  if (item.params.isEmpty) return false;
  for (final entry in item.params.entries) {
    final param = _parameterByName(entry.key);
    if (param == null) continue;
    final current = valueOf(recipe, param);
    if ((current - entry.value).abs() > 0.01) return false;
  }
  return true;
}

/// Union of built-in looks and community presets for the cinema strip.
class _PresetItem {
  const _PresetItem._({
    required this.kind,
    required this.name,
    required this.description,
    required this.params,
    required this.category,
    required this.onTap,
    this.isApplied = false,
    this.tool,
    this.author,
    this.rating,
    this.reference,
    this.hasDepth = false,
    this.depthHint,
  });

  factory _PresetItem.catalog(
    PresetItem item,
    String category,
    VoidCallback onTap, {
    bool isApplied = false,
  }) {
    return _PresetItem._(
      kind: 'catalog',
      name: item.name,
      description: item.description,
      params: item.tool.params,
      category: category,
      isApplied: isApplied,
      onTap: onTap,
      tool: item.tool,
      reference: item.reference,
      hasDepth: item.hasDepth,
      depthHint: item.depthHint,
    );
  }

  factory _PresetItem.builtin(
    ToolDefinition tool,
    String category,
    VoidCallback onTap, {
    bool isApplied = false,
  }) {
    return _PresetItem._(
      kind: 'builtin',
      name: tool.name,
      description: tool.description,
      params: tool.params,
      category: category,
      isApplied: isApplied,
      onTap: onTap,
      tool: tool,
    );
  }

  factory _PresetItem.community(
    CommunityPreset preset,
    VoidCallback onTap, {
    bool isApplied = false,
  }) {
    final tool = ToolDefinition(
      name: preset.name,
      description: preset.description,
      params: preset.params ?? const {},
    );
    return _PresetItem._(
      kind: 'community',
      name: preset.name,
      description: preset.description,
      params: preset.params ?? const {},
      category: preset.category.isNotEmpty ? preset.category : 'Community',
      isApplied: isApplied,
      onTap: onTap,
      tool: tool,
      author: preset.author,
      rating: preset.rating,
    );
  }

  final String kind;
  final String name;
  final String description;
  final Map<String, double> params;
  final String category;
  final bool isApplied;
  final VoidCallback onTap;
  final ToolDefinition? tool;
  final String? author;
  final double? rating;
  final String? reference;
  final bool hasDepth;
  final String? depthHint;
}

/// Single cinema-strip preset card: large live thumbnail + name + applied badge.
class _PresetStripItem extends ConsumerWidget {
  const _PresetStripItem({
    required this.item,
    required this.notifier,
    this.cardWidth = 140,
    this.inGrid = false,
  });

  final _PresetItem item;
  final RecipeController notifier;
  final double cardWidth;
  final bool inGrid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final isApplied = ref.watch(
      recipeControllerProvider.select((s) => _itemMatches(item, s.recipe)),
    );
    final matrix = computePresetColorMatrix(item.params);

    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        item.onTap();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                'Applied look: ${item.name}'),
            duration: const Duration(seconds: 1),
          ),
        );
      },
      child: Container(
        width: inGrid ? null : cardWidth,
        margin: inGrid ? EdgeInsets.zero : const EdgeInsets.only(right: Insets.sm),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(
            color: isApplied
                ? scheme.primary
                : scheme.outlineVariant.withValues(alpha: 0.4),
            width: isApplied ? 2 : 1,
          ),
          boxShadow: isApplied
              ? [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.25),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Live thumbnail
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sm)),
                      child: ColorFiltered(
                        colorFilter: ColorFilter.matrix(matrix),
                        child: Image.memory(
                          ref.watch(activeImageBytesProvider) ?? Uint8List(0),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            color: scheme.surfaceContainerHighest,
                            child: Center(
                              child: Icon(
                                Icons.movie_filter_outlined,
                                size: 28,
                                color: scheme.primary.withValues(alpha: 0.7),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (item.hasDepth)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.blur_on, size: 10, color: Colors.cyanAccent),
                            const SizedBox(width: 2),
                            Text(
                              item.depthHint ?? 'Depth',
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (isApplied)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check, size: 10, color: Colors.white),
                            SizedBox(width: 2),
                            Text(
                              'ACTIVE',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Label + category/reference
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      color: isApplied ? scheme.primary : scheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    item.reference ?? (item.author != null ? 'by ${item.author}' : item.category),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.0,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
