import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:aperturex/edit/parameter.dart';
import 'package:aperturex/edit/recipe.dart';
import 'package:aperturex/edit/recipe_controller.dart';
import 'package:aperturex/features/ai_plugins/ai_plugin_model.dart';
import 'package:aperturex/features/ai_plugins/ai_plugin_store.dart';
import 'package:aperturex/features/ai_plugins/ai_plugins_screen.dart';
import 'package:aperturex/features/ai_plugins/plugin_builder_screen.dart';
import 'package:aperturex/features/guide/app_guide_screen.dart';
import 'package:aperturex/features/guide/tool_guide_model.dart';
import 'package:aperturex/settings/workspace_ui_settings.dart';
import 'package:aperturex/src/rust/frb_generated.dart';
import 'package:aperturex/ui/common/parameter_panel.dart';
import 'package:aperturex/ui/lightroom/plugins_panel_view.dart';
import 'package:aperturex/ui/settings/workspace_customizer_screen.dart';
import 'package:aperturex/ui/snapseed/snapseed_tools_sheet.dart';
import 'package:aperturex/viewport/change_keys.dart';

class _MockPluginApi extends Fake implements RustLibApi {
  @override
  Future<bool> crateApiBlurSetActiveMlModel({
    required String task,
    required String path,
  }) async =>
      true;

  @override
  Future<String> crateApiEngineEngineExecute({
    required String command,
    required String paramsJson,
  }) async =>
      '{}';

  @override
  Future<int> crateApiPluginExecPluginSetActiveFormulas({
    required String formulasJson,
  }) async =>
      1;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    RustLib.initMock(api: _MockPluginApi());
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('EditRecipe.pluginParams round-trips JSON and perturbs settingsHash', () {
    const base = EditRecipe.neutral;
    final edited = base.copyWith(
      pluginParams: const {
        'custom_orton': {'amount': 0.72},
      },
    );
    expect(edited.settingsHash, isNot(base.settingsHash));
    final restored = EditRecipe.fromJson(edited.toJson());
    expect(restored.pluginParams['custom_orton']?['amount'], 0.72);
    expect(restored, edited);
  });

  testWidgets(
    'Plugin install immediately pops up UI controls & hides targets; delete removes them',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: ParameterPanel(section: RecipeSection.effects)),
          ),
        ),
      );
      await tester.pump();

      // Clarity is visible by default; plugin slot is absent.
      expect(find.byKey(const Key('param-track-clarity')), findsOneWidget);
      expect(find.byKey(const Key('plugin-ui-slot-orton_test')), findsNothing);

      // Install a modular formula plugin targeting `effects` and hiding `clarity`.
      await container.read(aiPluginProvider.notifier).installManifestPlugin(
            const AiPluginModel(
              id: 'orton_test',
              name: 'Orton Formula',
              description: 'Custom glow',
              author: 'User',
              task: AiTask.neuralFilter,
              sourceUrl: '',
              kind: PluginKind.formula,
              formulaExpression: 'pow(luma, 0.85)',
              uiPlacement: PluginUiPlacement(
                lightroomSection: 'effects',
                actionLabel: 'Apply Orton',
                hideParameters: ['clarity'],
              ),
              controls: [
                AiPluginControl(
                  id: 'glow',
                  label: 'Dreamy Glow',
                  min: 0,
                  max: 1,
                  defaultValue: 0.4,
                ),
              ],
            ),
          );
      await tester.pump();

      await tester.scrollUntilVisible(
        find.byKey(const Key('plugin-ui-slot-orton_test')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('plugin-ui-slot-orton_test')), findsOneWidget);
      expect(find.text('Dreamy Glow'), findsOneWidget);
      expect(find.byKey(const Key('param-track-clarity')), findsNothing);

      // Tap the 1-tap plugin action button → updates EditRecipe.pluginParams.
      await tester.tap(find.byKey(const Key('plugin-action-orton_test')));
      await tester.pump();
      expect(
        container.read(recipeControllerProvider).recipe.pluginParams['orton_test']?['glow'],
        0.4,
      );

      // Delete plugin → added controls vanish and clarity returns.
      await container.read(aiPluginProvider.notifier).deletePlugin('orton_test');
      await tester.pump();
      expect(find.byKey(const Key('plugin-ui-slot-orton_test')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('param-track-clarity')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('param-track-clarity')), findsOneWidget);
    },
  );

  testWidgets('WorkspaceCustomizerScreen toggles parameter visibility & presets', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: WorkspaceCustomizerScreen()),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('workspace-preset-minimal')));
    await tester.pump();
    expect(
      container.read(workspaceUiSettingsProvider).isParameterVisible(Parameter.dehaze),
      isFalse,
    );
    expect(
      container.read(workspaceUiSettingsProvider).isParameterVisible(Parameter.exposure),
      isTrue,
    );

    await tester.tap(find.byKey(const Key('workspace-preset-pro')));
    await tester.pump();
    expect(
      container.read(workspaceUiSettingsProvider).isParameterVisible(Parameter.dehaze),
      isTrue,
    );
  });

  testWidgets('PluginBuilderScreen builds & installs a custom plugin via form fields', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: PluginBuilderScreen()),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('plugin-builder-name')),
      'My Custom Glow',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Math Expression (optional)'),
      'pow(luma, 1.0 - amount * 0.25)',
    );
    await tester.enterText(
      find.byKey(const Key('plugin-builder-action-label')),
      'Run Glow',
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('plugin-builder-install-btn')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('plugin-builder-install-btn')));
    await tester.pumpAndSettle();

    final installed = container.read(aiPluginProvider).installedPlugins;
    final custom = installed.where((p) => p.name == 'My Custom Glow').toList();
    expect(custom, hasLength(1));
    expect(custom.first.uiPlacement?.lightroomSection, 'effects');
    expect(custom.first.uiPlacement?.actionLabel, 'Run Glow');
  });

  test('Validator accepts pure math formula without AI model and rejects dirty plugins', () async {
    // 1. Valid pure math formula for contrast/vignette (no AI model needed)
    const mathOnly = AiPluginModel(
      id: 'filmic_contrast_math',
      name: 'Filmic Contrast Math',
      description: 'Custom S-curve',
      author: 'User',
      task: AiTask.neuralFilter,
      sourceUrl: '',
      kind: PluginKind.formula,
      rustOutputType: RustOutputType.none,
      formulaExpression: 'clamp((luma - 0.5) * gain + 0.5, 0.0, 1.0)',
      uiPlacement: PluginUiPlacement(lightroomSection: 'light'),
      controls: [
        AiPluginControl(
          id: 'gain',
          label: 'S-Curve Gain',
          min: 0.5,
          max: 2.0,
          defaultValue: 1.0,
          targetParameter: 'contrast',
        ),
      ],
    );
    expect(
      validatePluginManifest(
        mathOnly,
        validParameters: Parameter.values.map((p) => p.name).toSet(),
      ).isValid,
      isTrue,
    );

    // 2. Dirty ONNX plugin: missing .onnx path, missing controls, bad limits
    const dirtyOnnx = AiPluginModel(
      id: 'dirty_onnx',
      name: 'Broken AI',
      description: 'No model',
      author: 'User',
      task: AiTask.subjectSegmentation,
      sourceUrl: '',
      kind: PluginKind.onnx,
      rustOutputType: RustOutputType.none,
      controls: [
        AiPluginControl(
          id: 'bad',
          label: 'Bad Range',
          min: 10,
          max: 5,
          defaultValue: 20,
        ),
      ],
    );
    final dirtyResult = validatePluginManifest(dirtyOnnx);
    expect(dirtyResult.isValid, isFalse);
    expect(dirtyResult.errors.length, greaterThanOrEqualTo(3));

    final container = ProviderContainer();
    addTearDown(container.dispose);
    await expectLater(
      container.read(aiPluginProvider.notifier).installManifestPlugin(dirtyOnnx),
      throwsArgumentError,
    );
  });

  testWidgets('SnapseedToolsSheet renders PluginUiSlot when a plugin is installed', (
    tester,
  ) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              height: 700,
              child: SnapseedToolsSheet(
                onSelectCategoryAndTool: (_, _) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await container.read(aiPluginProvider.notifier).installManifestPlugin(
          const AiPluginModel(
            id: 'snapseed_math_test',
            name: 'Snapseed Custom Math',
            description: 'Contrast math',
            author: 'User',
            task: AiTask.neuralFilter,
            sourceUrl: '',
            kind: PluginKind.formula,
            rustOutputType: RustOutputType.none,
            formulaExpression: 'clamp((luma - 0.5) * gain + 0.5, 0.0, 1.0)',
            uiPlacement: PluginUiPlacement(lightroomSection: 'light'),
            controls: [
              AiPluginControl(
                id: 'gain',
                label: 'Math Gain',
                min: 0.5,
                max: 2.0,
                defaultValue: 1.0,
                targetParameter: 'contrast',
              ),
            ],
          ),
        );
    await tester.pump();

    await tester.scrollUntilVisible(
      find.byKey(const Key('plugin-ui-slot-snapseed_math_test')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.byKey(const Key('plugin-ui-slot-snapseed_math_test')),
      findsOneWidget,
    );
  });

  test('Pro RustPipelineSpec for AI Image Expansion round-trips JSON & rejects dirty pipelines', () {
    const expandPlugin = AiPluginModel(
      id: 'ai_expand_outpaint',
      name: 'AI Canvas Expander',
      description: 'Outpaint borders via custom ONNX model',
      author: 'Pro User',
      task: AiTask.inpainting,
      sourceUrl: 'https://example.com/outpaint.onnx',
      localPath: '/models/outpaint.onnx',
      kind: PluginKind.onnx,
      rustOutputType: RustOutputType.inpaintedRgba,
      uiPlacement: PluginUiPlacement(
        lightroomSection: 'effects',
        actionLabel: 'Expand Canvas',
      ),
      rustPipeline: RustPipelineSpec(
        preOp: 'pad_canvas',
        padControlId: 'expand_px',
        inputs: [
          {'source': 'image_rgb', 'layout': 'nchw', 'norm': 'minus_one_one'},
          {'source': 'outpaint_mask', 'layout': 'nchw', 'norm': 'zero_one'},
        ],
        outputKind: 'rgba_image',
        composite: 'expand_canvas',
      ),
      controls: [
        AiPluginControl(
          id: 'expand_px',
          label: 'Expand Border (px)',
          min: 16,
          max: 256,
          defaultValue: 64,
        ),
      ],
    );

    expect(validatePluginManifest(expandPlugin).isValid, isTrue);
    final restored = AiPluginModel.fromJson(expandPlugin.toJson());
    expect(restored.rustPipeline?.preOp, 'pad_canvas');
    expect(restored.rustPipeline?.inputs.length, 2);
    expect(restored.rustPipeline?.composite, 'expand_canvas');

    final dirtyPipeline = expandPlugin.copyWith(
      rustPipeline: const RustPipelineSpec(preOp: 'pad_canvas', inputs: []),
    );
    expect(validatePluginManifest(dirtyPipeline).isValid, isFalse);
  });

  test('All curated kCommunityModularPlugins pass strict validation (zero dirty plugins)', () {
    final validParams = Parameter.values.map((p) => p.name).toSet();
    expect(kCommunityModularPlugins.length, greaterThanOrEqualTo(4));
    for (final plugin in kCommunityModularPlugins) {
      final result = validatePluginManifest(plugin, validParameters: validParams);
      expect(
        result.isValid,
        isTrue,
        reason: 'Community plugin ${plugin.id} failed validation: ${result.errors}',
      );
    }
  });

  testWidgets(
    'Installing community-filmic-contrast drives Parameter.contrast via 1-tap action',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: ParameterPanel(section: RecipeSection.light)),
          ),
        ),
      );
      await tester.pump();

      final filmic = kCommunityModularPlugins
          .firstWhere((p) => p.id == 'community-filmic-contrast');
      await container.read(aiPluginProvider.notifier).installManifestPlugin(filmic);
      await tester.pump();

      await tester.scrollUntilVisible(
        find.byKey(const Key('plugin-action-community-filmic-contrast')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(
        find.byKey(const Key('plugin-action-community-filmic-contrast')),
      );
      await tester.pump();

      final recipe = container.read(recipeControllerProvider).recipe;
      expect(recipe.pluginParams['community-filmic-contrast']?['gain'], 0.35);
      expect(recipe.contrast, 0.35);
    },
  );

  testWidgets(
    'AiPluginsScreen Community tab installs kCommunityModularPlugins in 1 tap',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: AiPluginsScreen()),
        ),
      );
      await tester.pump();

      // Switch to Community tab
      await tester.tap(find.textContaining('Community').first);
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const Key('community-install-community-orton-glow')),
      );
      await tester.pumpAndSettle();

      final installed = container.read(aiPluginProvider).installedPlugins;
      expect(
        installed.any((p) => p.id == 'community-orton-glow' && p.isEnabled),
        isTrue,
      );
    },
  );

  testWidgets(
    'Two plugins with identical controller IDs/labels stay isolated in scoped cards',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(body: ParameterPanel(section: RecipeSection.effects)),
          ),
        ),
      );
      await tester.pump();

      const pluginA = AiPluginModel(
        id: 'plugin_a',
        name: 'Plugin Alpha',
        description: 'First',
        author: 'User',
        task: AiTask.neuralFilter,
        sourceUrl: '',
        kind: PluginKind.formula,
        rustOutputType: RustOutputType.none,
        formulaExpression: 'clamp(luma + strength * 0.1, 0.0, 1.0)',
        uiPlacement: PluginUiPlacement(lightroomSection: 'effects'),
        controls: [
          AiPluginControl(
            id: 'strength',
            label: 'Strength',
            min: 0,
            max: 1,
            defaultValue: 0.2,
          ),
        ],
      );
      const pluginB = AiPluginModel(
        id: 'plugin_b',
        name: 'Plugin Beta',
        description: 'Second',
        author: 'User',
        task: AiTask.neuralFilter,
        sourceUrl: '',
        kind: PluginKind.formula,
        rustOutputType: RustOutputType.none,
        formulaExpression: 'clamp(luma - strength * 0.1, 0.0, 1.0)',
        uiPlacement: PluginUiPlacement(lightroomSection: 'effects'),
        controls: [
          AiPluginControl(
            id: 'strength',
            label: 'Strength',
            min: 0,
            max: 1,
            defaultValue: 0.8,
          ),
        ],
      );

      final notifier = container.read(aiPluginProvider.notifier);
      await notifier.installManifestPlugin(pluginA);
      await notifier.installManifestPlugin(pluginB);
      await tester.pump();

      await tester.scrollUntilVisible(
        find.byKey(const Key('plugin-ui-slot-plugin_b')),
        200,
        scrollable: find.byType(Scrollable).first,
      );

      expect(find.byKey(const Key('plugin-ui-slot-plugin_a')), findsOneWidget);
      expect(find.byKey(const Key('plugin-ui-slot-plugin_b')), findsOneWidget);
      expect(find.byKey(const Key('plugin-ctrl-plugin_a-strength')), findsOneWidget);
      expect(find.byKey(const Key('plugin-ctrl-plugin_b-strength')), findsOneWidget);

      // Update plugin_a strength -> plugin_b stays untouched
      container.read(recipeControllerProvider.notifier).updatePluginParam(
            'plugin_a',
            'strength',
            0.95,
          );
      await tester.pump();
      expect(
        container.read(recipeControllerProvider).recipe.pluginParams['plugin_a']?['strength'],
        0.95,
      );
      expect(
        container.read(recipeControllerProvider).recipe.pluginParams['plugin_b']?['strength'],
        isNull,
      );

      // Collapse plugin_a -> only plugin_a's control hides; plugin_b remains open
      await tester.scrollUntilVisible(
        find.byKey(const Key('plugin-collapse-plugin_a')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('plugin-collapse-plugin_a')));
      await tester.pump();
      expect(find.byKey(const Key('plugin-ctrl-plugin_a-strength')), findsNothing);
      expect(find.byKey(const Key('plugin-ctrl-plugin_b-strength')), findsOneWidget);
    },
  );

  test('Community AI models #1, #2, #3, #5, #6 have direct FOSS .onnx URLs and SHA-256', () {
    expect(kCommunityAiPlugins.any((p) => p.id == 'rmbg-1.4'), isFalse);
    for (final id in const [
      'depth-anything-v2-base',
      'isnet-general-use',
      'mobilesam',
      'nafnet-denoise',
      'scunet-color',
    ]) {
      final model = kCommunityAiPlugins.firstWhere((p) => p.id == id);
      expect(model.downloadUrl, isNotNull);
      expect(model.downloadUrl, endsWith('.onnx'));
      expect(model.sha256, isNotNull);
      expect(model.sha256!.length, 64);
    }
  });

  test('gradeKeyOf perturbs when pluginParams change so ImageCanvas rebakes live', () {
    const base = EditRecipe.neutral;
    final edited = base.copyWith(
      pluginParams: const {
        'community-orton-glow': {'glow': 0.75},
      },
    );
    expect(gradeKeyOf(edited), isNot(gradeKeyOf(base)));
  });

  testWidgets(
    'PluginsPanelView exposes Build/Customize buttons and 1-tap community recipes',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: PluginsPanelView())),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('plugins-panel-builder-btn')), findsOneWidget);
      expect(find.byKey(const Key('plugins-panel-customizer-btn')), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('plugins-panel-recipe-community-orton-glow')),
      );
      await tester.pump();

      expect(
        find.byKey(const Key('plugin-ui-slot-community-orton-glow')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'AppGuideScreen Plugins tab renders interactive Formula Playground & Studio links',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: AppGuideScreen(initialCategory: ToolCategory.plugins),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('guide-plugin-playground')), findsOneWidget);
      expect(find.byKey(const Key('guide-open-plugin-studio-btn')), findsOneWidget);
      expect(
        find.byKey(const Key('guide-open-workspace-customizer-btn')),
        findsOneWidget,
      );
      expect(find.text('Plugin Studio: Custom Math Formulas'), findsOneWidget);
    },
  );

  test(
    'kCommunityModularPlugins includes High-Res Upscale & every plugin has documentation + howToUse',
    () {
      final upscale = kCommunityModularPlugins.firstWhere(
        (p) => p.id == 'community-highres-upscale',
      );
      expect(upscale.task, AiTask.superResolution);
      expect(upscale.rustOutputType, RustOutputType.upscaledRgba);
      expect(upscale.controls.length, greaterThanOrEqualTo(3));

      final expand = kCommunityModularPlugins.firstWhere(
        (p) => p.id == 'community-ai-canvas-expand',
      );
      expect(expand.controls.length, greaterThanOrEqualTo(3));

      for (final p in kCommunityModularPlugins) {
        expect(p.documentation, isNotNull, reason: '${p.id} missing documentation');
        expect(p.documentation!.trim(), isNotEmpty, reason: '${p.id} empty documentation');
        expect(p.howToUse, isNotEmpty, reason: '${p.id} missing howToUse steps');
      }
    },
  );

  testWidgets(
    'AppGuideScreen dynamically shows installed plugin documentation and removes it on uninstall',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: AppGuideScreen(initialCategory: ToolCategory.plugins),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Not installed yet -> should not appear in guide.
      expect(find.text('High-Res 2x/4x Super-Resolution'), findsNothing);

      // Install High-Res plugin -> guide card appears automatically.
      final upscale = kCommunityModularPlugins.firstWhere(
        (p) => p.id == 'community-highres-upscale',
      );
      await container.read(aiPluginProvider.notifier).installManifestPlugin(
            upscale.copyWith(isInstalled: true),
          );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('High-Res 2x/4x Super-Resolution'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('High-Res 2x/4x Super-Resolution'), findsOneWidget);

      // Uninstall -> guide card disappears.
      await container
          .read(aiPluginProvider.notifier)
          .deletePlugin('community-highres-upscale');
      await tester.pumpAndSettle();

      expect(find.text('High-Res 2x/4x Super-Resolution'), findsNothing);
    },
  );
}
