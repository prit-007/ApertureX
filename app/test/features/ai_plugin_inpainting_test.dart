import 'package:aperturex/features/ai_plugins/ai_plugin_model.dart';
import 'package:aperturex/features/ai_plugins/ai_plugin_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('AiTask includes inpainting and community hub includes LaMa model', () {
    expect(AiTask.values.map((t) => t.name), contains('inpainting'));
    final lama = kCommunityAiPlugins.where((p) => p.task == AiTask.inpainting);
    expect(lama, isNotEmpty);
    expect(lama.first.license, isNotNull);
  });
}
