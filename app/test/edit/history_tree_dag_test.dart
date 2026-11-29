import 'package:aperturex/edit/history_tree.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('HistoryTree handles 250+ edits, root jump, and multi-branch lanes rapidly', () {
    final sw = Stopwatch()..start();
    var tree = HistoryTree.initial();
    final rootId = tree.rootNode.id;

    for (var i = 1; i <= 250; i++) {
      tree = tree.commit(
        recipe: EditRecipe(exposure: i * 0.004),
        label: 'Edit #$i',
      );
    }

    // Branch from mid-history node #100
    final midNode = tree.activeLineage[100];
    tree = tree.jumpTo(midNode.id).createBranch('Warm Film');
    tree = tree.commit(
      recipe: const EditRecipe(temperature: 0.35),
      label: 'Warm Temp',
    );

    final lanes = tree.computeDagLanes();
    sw.stop();

    expect(tree.nodes.length, greaterThanOrEqualTo(252));
    expect(lanes['main'], 0);
    expect(lanes['Warm Film'], 1);
    expect(tree.jumpToRoot().currentNodeId, rootId);
    // 250+ commits + branching + lane assignment should finish in well under 200ms
    expect(sw.elapsedMilliseconds, lessThan(200));
  });
}
