import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../edit/adjustment_layer.dart';
import '../../edit/history_tree.dart';
import '../../edit/node_editor.dart';
import '../../edit/recipe.dart';
import '../../edit/recipe_controller.dart';
import '../../edit/recipe_diff.dart';
import '../../edit/snapshots_provider.dart';
import '../../l10n/app_strings.dart';
import '../../viewport/split_compare.dart';

/// Interactive modal sheet visualizing the Git-style Directed Acyclic Graph
/// (DAG) of non-destructive edit history, parallel branches, and named snapshots (Issue #97).
class HistoryTreeSheet extends ConsumerStatefulWidget {
  const HistoryTreeSheet({super.key});

  /// Displays the [HistoryTreeSheet] in a modal bottom sheet.
  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const HistoryTreeSheet(),
    );
  }

  @override
  ConsumerState<HistoryTreeSheet> createState() => _HistoryTreeSheetState();
}

class _HistoryTreeSheetState extends ConsumerState<HistoryTreeSheet> {
  int _selectedView = 0; // 0: History & Branches, 1: Snapshots
  final ScrollController _historyScroll = ScrollController();
  double _scrollOffset = 0;

  @override
  void initState() {
    super.initState();
    _historyScroll.addListener(() {
      if (!mounted) return;
      final next = _historyScroll.offset.clamp(0.0, 120.0);
      if ((next - _scrollOffset).abs() > 1.0) {
        setState(() => _scrollOffset = next);
      }
    });
  }

  @override
  void dispose() {
    _historyScroll.dispose();
    super.dispose();
  }

  String _formatRelativeTime(DateTime dt) {
    final now = DateTime.now().toUtc();
    final diff = now.difference(dt.toUtc());
    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${dt.month}/${dt.day}';
  }

  @override
  Widget build(BuildContext context) {
    final tree = ref.watch(
      recipeControllerProvider.select(
        (s) => s.historyTree ?? HistoryTree.initial(initialRecipe: s.committed),
      ),
    );
    final layers = ref.watch(
      recipeControllerProvider.select((s) => s.recipe.layers),
    );
    final snapshots = ref.watch(snapshotsProvider);
    final scheme = Theme.of(context).colorScheme;
    final strings = AppStrings.of(context);
    final activeBranch = tree.activeBranch;
    final branches = tree.branches.keys.toList();
    final lineage = tree.activeLineage;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.3)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Handle bar
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),

            // Header
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    _selectedView == 0
                        ? Icons.alt_route
                        : _selectedView == 1
                            ? Icons.layers
                            : Icons.bookmarks_outlined,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _selectedView == 0
                              ? strings.editHistoryAndBranches
                              : _selectedView == 1
                                  ? strings.editStacksSnapseed
                                  : strings.snapshotsAndVirtualCopies,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                        ),
                        Text(
                          _selectedView == 0
                              ? 'Non-linear DAG history · ${tree.nodes.length} commits'
                              : _selectedView == 1
                                  ? 'Stack view with selective brush re-entry'
                                  : 'Saved creative milestones · ${snapshots.length} saved',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: strings.close,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),

            // Segmented switch: History vs Stacks vs Snapshots
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: SegmentedButton<int>(
                segments: [
                  ButtonSegment<int>(
                    value: 0,
                    label: Text('History (${lineage.length})'),
                    icon: const Icon(Icons.alt_route, size: 16),
                  ),
                  ButtonSegment<int>(
                    value: 1,
                    label: Text('Stacks (${layers.length + (lineage.length > 1 ? lineage.length - 1 : 0)})'),
                    icon: const Icon(Icons.layers, size: 16),
                  ),
                  ButtonSegment<int>(
                    value: 2,
                    label: Text('Snapshots (${snapshots.length})'),
                    icon: const Icon(Icons.bookmark_border, size: 16),
                  ),
                ],
                selected: {_selectedView},
                onSelectionChanged: (set) {
                  setState(() {
                    _selectedView = set.first;
                  });
                  HapticFeedback.selectionClick();
                },
              ),
            ),

            const SizedBox(height: 6),

            if (_selectedView == 0) ...[
              // Parallax Hero summary banner: active branch, total commits, Root jump
              Transform.translate(
                offset: Offset(0, -(_scrollOffset * 0.14).clamp(0.0, 10.0)),
                child: Hero(
                  tag: 'history-tree-hero',
                  child: Material(
                    color: Colors.transparent,
                    child: Container(
                      margin: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            scheme.primaryContainer.withValues(alpha: 0.45),
                            scheme.surfaceContainerHigh,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.account_tree_rounded,
                              size: 16, color: scheme.primary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '$activeBranch · ${tree.nodes.length} commits · ${branches.length} branches',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurface,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          TextButton.icon(
                            key: const Key('history-jump-root-btn'),
                            onPressed: () {
                              ref
                                  .read(recipeControllerProvider.notifier)
                                  .jumpToNode(tree.rootNode.id);
                              HapticFeedback.lightImpact();
                            },
                            icon: const Icon(Icons.first_page, size: 15),
                            label: const Text('Root'),
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 4),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Branch selector row
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  height: 42,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final branch in branches)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: FilterChip(
                            selected: branch == activeBranch,
                            label: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.call_split,
                                  size: 14,
                                  color: branch == activeBranch
                                      ? scheme.onPrimaryContainer
                                      : scheme.onSurfaceVariant,
                                ),
                                const SizedBox(width: 4),
                                Text(branch),
                              ],
                            ),
                            onSelected: (selected) {
                              if (branch != activeBranch) {
                                ref
                                    .read(recipeControllerProvider.notifier)
                                    .switchBranch(branch);
                                HapticFeedback.selectionClick();
                              }
                            },
                          ),
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 16),
                        label: const Text('New Branch'),
                        onPressed: () => _promptNewBranch(context, ref),
                      ),
                    ],
                  ),
                ),
              ),

              const Divider(height: 16),

              // Commit lineage tree list (virtualized for 200+ edits)
              Expanded(
                child: Builder(
                  builder: (context) {
                    final lanes = tree.computeDagLanes();
                    final totalLanes = lanes.values.fold<int>(1, math.max) + 1;
                    return ListView.builder(
                      controller: _historyScroll,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      itemCount: lineage.length,
                      itemBuilder: (context, idx) {
                        // Display from newest to oldest for intuitive history viewing
                        final node = lineage[lineage.length - 1 - idx];
                        final isCurrent = node.id == tree.currentNodeId;
                        final isRoot = node.parentId == null;
                        final branchHead = tree.branches[node.branchName] == node.id;
                        final lane = lanes[node.branchName] ?? 0;

                        final branchColor = switch (node.branchName) {
                          'main' => scheme.primary,
                          'moody' || 'bw' || 'bw-moody' => Colors.purpleAccent,
                          'film' || 'vintage' => Colors.amber,
                          _ => Colors.tealAccent,
                        };

                        return InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            ref
                                .read(recipeControllerProvider.notifier)
                                .jumpToNode(node.id);
                            HapticFeedback.lightImpact();
                          },
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isCurrent
                                  ? scheme.primaryContainer.withValues(alpha: 0.3)
                                  : scheme.surfaceContainer,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isCurrent
                                    ? scheme.primary
                                    : scheme.outlineVariant.withValues(alpha: 0.2),
                                width: isCurrent ? 2 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                // Visual DAG multi-lane rail & Bézier fork painter
                                SizedBox(
                                  width: (totalLanes.clamp(1, 4) * 12.0) + 8.0,
                                  height: 32,
                                  child: CustomPaint(
                                    painter: _DagLanePainter(
                                      lane: lane.clamp(0, 3),
                                      totalLanes: totalLanes.clamp(1, 4),
                                      color: branchColor,
                                      isCurrent: isCurrent,
                                      isRoot: isRoot,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                            // Label and metadata
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          node.label,
                                          style: TextStyle(
                                            fontWeight: isCurrent
                                                ? FontWeight.bold
                                                : FontWeight.w500,
                                            color: isCurrent
                                                ? scheme.primary
                                                : scheme.onSurface,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      if (isCurrent)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: scheme.primary,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                          ),
                                          child: Text(
                                            'HEAD',
                                            style: TextStyle(
                                              color: scheme.onPrimary,
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Wrap(
                                    spacing: 4,
                                    runSpacing: 2,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 5,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: branchColor.withValues(alpha: 0.2),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          node.branchName,
                                          style: TextStyle(
                                            color: branchColor,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      if (branchHead) ...[
                                        Text(
                                          '· branch head',
                                          style: TextStyle(
                                            color: scheme.onSurfaceVariant,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                      if (isRoot) ...[
                                        Text(
                                          '· original unedited',
                                          style: TextStyle(
                                            color: scheme.onSurfaceVariant,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            // A/B Split Compare against this node
                            IconButton(
                              icon: const Icon(Icons.compare_arrows, size: 17),
                              tooltip: 'A/B Compare vs current',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                              onPressed: () {
                                ref
                                    .read(snapshotCompareRecipeProvider.notifier)
                                    .setRecipe(node.recipe);
                                ref.read(splitCompareProvider.notifier).setEnabled(true);
                                HapticFeedback.mediumImpact();
                                Navigator.of(context).pop();
                              },
                            ),
                            // Parameter Diff vs current
                            IconButton(
                              icon: const Icon(Icons.difference_outlined, size: 17),
                              tooltip: 'Inspect Diff vs current',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                              onPressed: () => RecipeDiffSheet.show(
                                context,
                                title: 'Diff: ${node.label} vs Current',
                                before: node.recipe,
                                after: ref.read(recipeControllerProvider).recipe,
                              ),
                            ),
                            // Branch from here button
                            IconButton(
                              icon: const Icon(Icons.add_road, size: 17),
                              tooltip: 'Branch from here',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                              onPressed: () {
                                ref
                                    .read(recipeControllerProvider.notifier)
                                    .jumpToNode(node.id);
                                _promptNewBranch(context, ref);
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
                  },
                ),
              ),
            ] else if (_selectedView == 1) ...[
              // Stacks View (Snapseed parity: edit stack with per-step re-entry & masking)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    Text(
                      'Applied Edits Stack',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const Spacer(),
                    Text(
                      'Tap 🖌️ to brush mask effect',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 8),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  children: [
                    // Selective Adjustment Layers in reverse order (top of stack first)
                    for (int i = layers.length - 1; i >= 0; i--) ...[
                      Builder(builder: (context) {
                        final layer = layers[i];
                        final maskName = switch (layer.maskKind) {
                          MaskKind.linear => 'Linear Gradient',
                          MaskKind.radial => 'Radial Gradient',
                          MaskKind.brush => 'Brush Mask',
                          MaskKind.colorRange => 'Color Range Mask',
                          MaskKind.luminance => 'Luminance Range Mask',
                          MaskKind.depthRange => 'Depth Range Mask',
                          MaskKind.subject => 'AI Subject Mask',
                          MaskKind.sky => 'AI Sky Mask',
                          MaskKind.bitmap => 'Bitmap Mask',
                          MaskKind.autoBrush => 'Edge-Aware Auto Brush',
                          MaskKind.background => 'AI Background Mask',
                          MaskKind.personFace => 'AI Person Face Mask',
                          MaskKind.personSkin => 'AI Person Skin Mask',
                          MaskKind.personHair => 'AI Person Hair Mask',
                          MaskKind.object => 'Object Mask',
                        };
                        return Card.outlined(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: CircleAvatar(
                              radius: 18,
                              backgroundColor: scheme.primaryContainer,
                              child: Icon(Icons.masks, size: 18, color: scheme.primary),
                            ),
                            title: Text(
                              maskName,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                            ),
                            subtitle: Text(
                              'Exp ${(layer.exposure >= 0 ? "+" : "")}${layer.exposure.toStringAsFixed(2)} · Sat ${(layer.saturation >= 0 ? "+" : "")}${layer.saturation.toStringAsFixed(2)}',
                              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.brush, size: 18),
                                  tooltip: 'Brush Selective Mask',
                                  onPressed: () {
                                    ref.read(nodeEditorProvider.notifier).enable();
                                    ref.read(nodeEditorProvider.notifier).select(i);
                                    Navigator.of(context).pop();
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, size: 18),
                                  tooltip: 'Delete Layer',
                                  onPressed: () {
                                    ref.read(recipeControllerProvider.notifier).removeLayerAt(i);
                                    HapticFeedback.lightImpact();
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                    // History steps along current lineage (excluding root initial)
                    for (int j = lineage.length - 1; j >= 1; j--) ...[
                      Builder(builder: (context) {
                        final node = lineage[j];
                        final isHead = node.id == tree.currentNodeId;
                        return Card.outlined(
                          margin: const EdgeInsets.only(bottom: 8),
                          color: isHead ? scheme.primary.withValues(alpha: 0.06) : null,
                          child: ListTile(
                            leading: CircleAvatar(
                              radius: 18,
                              backgroundColor: scheme.surfaceContainerHighest,
                              child: Icon(Icons.tune, size: 18, color: scheme.onSurfaceVariant),
                            ),
                            title: Text(
                              node.label,
                              style: TextStyle(
                                fontWeight: isHead ? FontWeight.bold : FontWeight.w600,
                                fontSize: 14,
                                color: isHead ? scheme.primary : null,
                              ),
                            ),
                            subtitle: Text(
                              'Commit #${node.id.substring(0, math.min(6, node.id.length))}',
                              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                            ),
                            trailing: TextButton.icon(
                              icon: const Icon(Icons.replay, size: 16),
                              label: const Text('Re-enter', style: TextStyle(fontSize: 12)),
                              onPressed: () {
                                ref.read(recipeControllerProvider.notifier).jumpToNode(node.id);
                                Navigator.of(context).pop();
                              },
                            ),
                          ),
                        );
                      }),
                    ],
                    // Base photo (Original)
                    Card.outlined(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: CircleAvatar(
                          radius: 18,
                          backgroundColor: scheme.surfaceContainerHighest,
                          child: Icon(Icons.photo_outlined, size: 18, color: scheme.onSurfaceVariant),
                        ),
                        title: const Text(
                          'Original Photo',
                          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                        ),
                        subtitle: const Text(
                          'Base unedited image',
                          style: TextStyle(fontSize: 11),
                        ),
                        trailing: TextButton(
                          onPressed: () {
                            ref.read(recipeControllerProvider.notifier).resetAll();
                            Navigator.of(context).pop();
                          },
                          child: const Text('Revert to Original', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              // Snapshots View
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Row(
                  children: [
                    Text(
                      'Saved Snapshots',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const Spacer(),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('New Snapshot'),
                      onPressed: () =>
                          _promptNewSnapshot(context, ref, ref.read(recipeControllerProvider).recipe),
                    ),
                  ],
                ),
              ),
              const Divider(height: 8),
              if (snapshots.isEmpty)
                Expanded(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.bookmark_add_outlined,
                            size: 48,
                            color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No Snapshots Saved',
                            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Capture milestones or virtual copies of your look to compare or restore anytime.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            icon: const Icon(Icons.bookmark_add, size: 18),
                            label: const Text('Capture Current Edit'),
                            onPressed: () =>
                                _promptNewSnapshot(context, ref, ref.read(recipeControllerProvider).recipe),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView.builder(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: snapshots.length,
                    itemBuilder: (context, idx) {
                      final snap = snapshots[idx];
                      return Card(
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        color: scheme.surfaceContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: scheme.outlineVariant.withValues(alpha: 0.2),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 8),
                          child: Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer
                                      .withValues(alpha: 0.4),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  Icons.bookmark,
                                  size: 20,
                                  color: scheme.primary,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      snap.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 14,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _formatRelativeTime(snap.timestamp),
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.restore, size: 16),
                                label: const Text('Restore'),
                                style: OutlinedButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () {
                                  ref
                                      .read(recipeControllerProvider.notifier)
                                      .restoreRecipe(snap.recipe,
                                          label: 'Snapshot: ${snap.name}');
                                  HapticFeedback.lightImpact();
                                  Navigator.of(context).pop();
                                },
                              ),
                              const SizedBox(width: 4),
                              IconButton(
                                icon: const Icon(Icons.compare_arrows, size: 18),
                                tooltip: 'A/B Compare vs current',
                                onPressed: () {
                                  ref.read(snapshotCompareRecipeProvider.notifier).setRecipe(snap.recipe);
                                  ref.read(splitCompareProvider.notifier).setEnabled(true);
                                  HapticFeedback.mediumImpact();
                                  Navigator.of(context).pop();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('A/B Split comparing against "${snap.name}"'),
                                      action: SnackBarAction(
                                        label: 'Restore',
                                        onPressed: () {
                                          ref.read(recipeControllerProvider.notifier).restoreRecipe(
                                            snap.recipe,
                                            label: 'Restored from ${snap.name}',
                                          );
                                        },
                                      ),
                                    ),
                                  );
                                },
                              ),
                              IconButton(
                                icon: const Icon(Icons.difference_outlined, size: 18),
                                tooltip: 'Inspect Parameter Diff',
                                onPressed: () => RecipeDiffSheet.show(
                                  context,
                                  title: 'Diff: ${snap.name} vs Current',
                                  before: snap.recipe,
                                  after: ref.read(recipeControllerProvider).recipe,
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 18),
                                tooltip: 'Delete snapshot',
                                onPressed: () {
                                  ref
                                      .read(snapshotsProvider.notifier)
                                      .deleteSnapshot(snap.id);
                                  HapticFeedback.selectionClick();
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _promptNewBranch(BuildContext context, WidgetRef ref) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _TextInputDialog(
        title: 'Create New Branch',
        labelText: 'Branch Name',
        hintText: 'e.g. bw-moody, film-gold, high-contrast',
        confirmLabel: 'Create',
      ),
    );

    if (name != null && name.isNotEmpty) {
      ref.read(recipeControllerProvider.notifier).createBranch(name);
      HapticFeedback.mediumImpact();
    }
  }

  Future<void> _promptNewSnapshot(
    BuildContext context,
    WidgetRef ref,
    EditRecipe recipe,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _TextInputDialog(
        title: 'Create New Snapshot',
        labelText: 'Snapshot Name',
        hintText: 'e.g. Golden Hour, Moody B&W, High Contrast',
        confirmLabel: 'Save',
      ),
    );

    if (name != null) {
      ref.read(snapshotsProvider.notifier).createSnapshot(
            name: name,
            recipe: recipe,
          );
      HapticFeedback.mediumImpact();
    }
  }
}

class _TextInputDialog extends StatefulWidget {
  const _TextInputDialog({
    required this.title,
    required this.labelText,
    required this.hintText,
    required this.confirmLabel,
  });

  final String title;
  final String labelText;
  final String hintText;
  final String confirmLabel;

  @override
  State<_TextInputDialog> createState() => _TextInputDialogState();
}

class _TextInputDialogState extends State<_TextInputDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.labelText,
          hintText: widget.hintText,
        ),
        onSubmitted: (val) => Navigator.of(context).pop(val.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Visualizes Git-style DAG branch lanes and curved fork rails per commit node.
class _DagLanePainter extends CustomPainter {
  const _DagLanePainter({
    required this.lane,
    required this.totalLanes,
    required this.color,
    required this.isCurrent,
    required this.isRoot,
  });

  final int lane;
  final int totalLanes;
  final Color color;
  final bool isCurrent;
  final bool isRoot;

  @override
  void paint(Canvas canvas, Size size) {
    final railPaint = Paint()
      ..color = color.withValues(alpha: 0.45)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;
    final laneX = 8.0 + lane * 11.0;
    final centerY = size.height / 2;

    if (!isRoot) {
      canvas.drawLine(Offset(laneX, centerY), Offset(laneX, size.height), railPaint);
    }
    canvas.drawLine(Offset(laneX, 0), Offset(laneX, centerY), railPaint);

    if (lane > 0) {
      final forkPath = Path()
        ..moveTo(8.0, size.height)
        ..cubicTo(8.0, centerY + 6, laneX, centerY + 6, laneX, centerY);
      canvas.drawPath(forkPath, railPaint);
    }

    canvas.drawCircle(
      Offset(laneX, centerY),
      isCurrent ? 6.0 : 4.5,
      Paint()..color = color,
    );
    canvas.drawCircle(
      Offset(laneX, centerY),
      isCurrent ? 6.0 : 4.5,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = isCurrent ? 2.0 : 1.0,
    );
  }

  @override
  bool shouldRepaint(_DagLanePainter old) =>
      old.lane != lane ||
      old.totalLanes != totalLanes ||
      old.color != color ||
      old.isCurrent != isCurrent ||
      old.isRoot != isRoot;
}
