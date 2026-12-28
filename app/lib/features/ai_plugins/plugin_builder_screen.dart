import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/design_tokens.dart';
import '../../edit/parameter.dart';
import 'ai_plugin_model.dart';
import 'ai_plugin_store.dart';

/// Dedicated navigable form studio where users can visually build a custom
/// AI, Math Formula, or Automation plugin (with custom sliders, target UI
/// section, and hidden built-in controls) without writing JSON by hand — or
/// import/export JSON directly.
class PluginBuilderScreen extends ConsumerStatefulWidget {
  const PluginBuilderScreen({super.key});

  @override
  ConsumerState<PluginBuilderScreen> createState() =>
      _PluginBuilderScreenState();
}

class _DraftControl {
  _DraftControl({
    required this.id,
    required this.label,
    this.min = 0.0,
    this.max = 1.0,
    this.defaultValue = 0.5,
  });

  String id;
  String label;
  double min;
  double max;
  double defaultValue;
  String? targetParameter;
}

class _PluginBuilderScreenState extends ConsumerState<PluginBuilderScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _formulaCtrl = TextEditingController();
  final _actionCtrl = TextEditingController();
  final _localPathCtrl = TextEditingController();

  PluginKind _kind = PluginKind.formula;
  AiTask _task = AiTask.neuralFilter;
  RustOutputType _rustOutputType = RustOutputType.alphaMask;
  String _targetSection = 'effects';
  bool _proPipelineMode = false;
  String _preOp = 'none';
  String _tensorNorm = 'zero_one';
  final String _outputKind = 'rgba_image';
  String _compositeMode = 'replace';
  List<String> _validationErrors = const [];
  final Set<String> _hideParams = {};
  final List<_DraftControl> _controls = [
    _DraftControl(id: 'amount', label: 'Intensity', min: 0, max: 1, defaultValue: 0.5),
  ];

  static const List<(String id, String label)> _sections = [
    ('light', 'Light'),
    ('color', 'Color'),
    ('effects', 'Effects'),
    ('detail', 'Detail'),
    ('retouch', 'Retouch'),
    ('optics', 'Optics'),
    ('masking', 'Masking'),
  ];

  @override
  void dispose() {
    _nameCtrl.dispose();
    _descCtrl.dispose();
    _formulaCtrl.dispose();
    _actionCtrl.dispose();
    _localPathCtrl.dispose();
    super.dispose();
  }

  AiPluginModel _buildModel() {
    final name = _nameCtrl.text.trim().isEmpty ? 'Custom Plugin' : _nameCtrl.text.trim();
    final slug = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return AiPluginModel(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}_$slug',
      name: name,
      description: _descCtrl.text.trim().isEmpty
          ? 'Custom ${_kind.name} plugin'
          : _descCtrl.text.trim(),
      author: 'User Studio',
      task: _task,
      sourceUrl: _localPathCtrl.text.trim(),
      localPath: _localPathCtrl.text.trim().isEmpty
          ? null
          : _localPathCtrl.text.trim(),
      kind: _kind,
      rustOutputType: _kind == PluginKind.onnx
          ? _rustOutputType
          : RustOutputType.none,
      formulaExpression:
          _kind == PluginKind.formula && _formulaCtrl.text.trim().isNotEmpty
              ? _formulaCtrl.text.trim()
              : null,
      uiPlacement: PluginUiPlacement(
        lightroomSection: _targetSection,
        actionLabel: _actionCtrl.text.trim().isEmpty
            ? null
            : _actionCtrl.text.trim(),
        hideParameters: _hideParams.toList(),
      ),
      rustPipeline: _kind == PluginKind.onnx && _proPipelineMode
          ? RustPipelineSpec(
              preOp: _preOp,
              padControlId: _preOp == 'pad_canvas' && _controls.isNotEmpty
                  ? _controls.first.id
                  : null,
              inputs: [
                {'source': 'image_rgb', 'layout': 'nchw', 'norm': _tensorNorm},
                if (_preOp == 'pad_canvas')
                  {
                    'source': 'outpaint_mask',
                    'layout': 'nchw',
                    'norm': 'zero_one',
                  },
              ],
              outputKind: _outputKind,
              composite: _compositeMode,
              blendControlId:
                  _compositeMode == 'blend' && _controls.isNotEmpty
                      ? _controls.first.id
                      : null,
            )
          : null,
      controls: [
        for (final c in _controls)
          AiPluginControl(
            id: c.id,
            label: c.label,
            min: c.min,
            max: c.max,
            defaultValue: c.defaultValue,
            targetParameter: c.targetParameter,
          ),
      ],
    );
  }

  Future<void> _install() async {
    if (!_formKey.currentState!.validate()) return;
    final model = _buildModel();
    final validation = validatePluginManifest(
      model,
      validParameters: Parameter.values.map((p) => p.name).toSet(),
    );
    if (!validation.isValid) {
      setState(() => _validationErrors = validation.errors);
      return;
    }
    setState(() => _validationErrors = const []);
    HapticFeedback.mediumImpact();
    await ref.read(aiPluginProvider.notifier).installManifestPlugin(model);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Installed "${model.name}" → added to $_targetSection panel',
        ),
      ),
    );
    Navigator.of(context).maybePop();
  }

  void _showJsonPreview() {
    final jsonStr = const JsonEncoder.withIndent('  ').convert(_buildModel().toJson());
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Generated Plugin JSON'),
        content: SingleChildScrollView(
          child: SelectableText(
            jsonStr,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _importFromJsonDialog() async {
    final ctrl = TextEditingController();
    final raw = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import Plugin JSON'),
        content: TextField(
          key: const Key('plugin-import-json-field'),
          controller: ctrl,
          maxLines: 8,
          decoration: const InputDecoration(
            hintText: 'Paste plugin JSON manifest…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('plugin-import-json-confirm'),
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: const Text('Install JSON'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (raw == null || raw.trim().isEmpty || !mounted) return;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final model = AiPluginModel.fromJson(decoded);
      await ref.read(aiPluginProvider.notifier).installManifestPlugin(model);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Installed "${model.name}" from JSON')),
      );
      Navigator.of(context).maybePop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Invalid plugin JSON: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Plugin & Control Studio'),
        actions: [
          IconButton(
            key: const Key('plugin-builder-import-json-btn'),
            tooltip: 'Import JSON',
            icon: const Icon(Icons.data_object_outlined),
            onPressed: _importFromJsonDialog,
          ),
          IconButton(
            tooltip: 'Preview JSON',
            icon: const Icon(Icons.code_outlined),
            onPressed: _showJsonPreview,
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(Insets.md),
          children: [
            TextFormField(
              key: const Key('plugin-builder-name'),
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Plugin Name',
                hintText: 'e.g. Orton Glow Formula, Custom Denoise',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Enter a plugin name' : null,
            ),
            const SizedBox(height: Insets.sm),
            TextFormField(
              controller: _descCtrl,
              decoration: const InputDecoration(
                labelText: 'Description (optional)',
              ),
            ),
            const SizedBox(height: Insets.md),

            DropdownButtonFormField<PluginKind>(
              initialValue: _kind,
              decoration: const InputDecoration(labelText: 'Plugin Type'),
              items: const [
                DropdownMenuItem(
                  value: PluginKind.formula,
                  child: Text('Math Formula / Tone Expression'),
                ),
                DropdownMenuItem(
                  value: PluginKind.onnx,
                  child: Text('On-Device AI Model (.onnx)'),
                ),
                DropdownMenuItem(
                  value: PluginKind.automation,
                  child: Text('1-Tap Automation Macro'),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _kind = v);
              },
            ),
            if (_kind == PluginKind.onnx)
              SwitchListTile.adaptive(
                key: const Key('plugin-builder-pro-mode-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Pro Rust Pipeline Mode'),
                subtitle: const Text(
                  'Configure custom pre-op (e.g. Pad Canvas for AI Expansion), tensor normalization & compositing',
                ),
                value: _proPipelineMode,
                onChanged: (v) => setState(() => _proPipelineMode = v),
              ),
            if (_kind == PluginKind.onnx && _proPipelineMode) ...[
              DropdownButtonFormField<String>(
                key: const Key('plugin-builder-preop'),
                initialValue: _preOp,
                decoration: const InputDecoration(labelText: 'Rust Pre-Op'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('None')),
                  DropdownMenuItem(
                    value: 'pad_canvas',
                    child: Text('Pad Canvas (AI Image Expansion)'),
                  ),
                  DropdownMenuItem(value: 'tile', child: Text('Tiled 512×512')),
                  DropdownMenuItem(value: 'resize', child: Text('Resize')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _preOp = v);
                },
              ),
              const SizedBox(height: Insets.xs),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _tensorNorm,
                      decoration: const InputDecoration(
                        labelText: 'Input Norm',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'zero_one', child: Text('0..1')),
                        DropdownMenuItem(
                          value: 'minus_one_one',
                          child: Text('-1..1'),
                        ),
                        DropdownMenuItem(
                          value: 'imagenet',
                          child: Text('ImageNet'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _tensorNorm = v);
                      },
                    ),
                  ),
                  const SizedBox(width: Insets.xs),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _compositeMode,
                      decoration: const InputDecoration(
                        labelText: 'Composite',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'replace',
                          child: Text('Replace'),
                        ),
                        DropdownMenuItem(value: 'blend', child: Text('Blend')),
                        DropdownMenuItem(
                          value: 'expand_canvas',
                          child: Text('Expand Canvas'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _compositeMode = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Insets.sm),
            ],
            const SizedBox(height: Insets.sm),

            DropdownButtonFormField<String>(
              key: const Key('plugin-builder-section'),
              initialValue: _targetSection,
              decoration: const InputDecoration(
                labelText: 'Show Controls In Editor Tab',
              ),
              items: [
                for (final s in _sections)
                  DropdownMenuItem(value: s.$1, child: Text(s.$2)),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _targetSection = v);
              },
            ),
            const SizedBox(height: Insets.sm),

            if (_kind == PluginKind.formula)
              TextFormField(
                controller: _formulaCtrl,
                decoration: const InputDecoration(
                  labelText: 'Math Expression (optional)',
                  hintText: 'e.g. pow(luma, 1.0 - amount * 0.35)',
                ),
              ),

            if (_kind == PluginKind.onnx) ...[
              DropdownButtonFormField<AiTask>(
                initialValue: _task,
                decoration: const InputDecoration(labelText: 'AI Task Slot'),
                items: [
                  for (final t in AiTask.values)
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _task = v);
                },
              ),
              const SizedBox(height: Insets.sm),
              DropdownButtonFormField<RustOutputType>(
                key: const Key('plugin-builder-rust-output'),
                initialValue: _rustOutputType,
                decoration: const InputDecoration(
                  labelText: 'Rust Output Accepted',
                ),
                items: [
                  for (final r in RustOutputType.values)
                    if (r != RustOutputType.none)
                      DropdownMenuItem(value: r, child: Text(r.label)),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _rustOutputType = v);
                },
              ),
              const SizedBox(height: Insets.sm),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _localPathCtrl,
                      decoration: const InputDecoration(
                        labelText: '.onnx Path or URL',
                      ),
                    ),
                  ),
                  const SizedBox(width: Insets.xs),
                  IconButton(
                    tooltip: 'Pick .onnx file',
                    icon: const Icon(Icons.file_open_outlined),
                    onPressed: () async {
                      final picked = await FilePicker.pickFile(
                        type: FileType.custom,
                        allowedExtensions: const ['onnx'],
                      );
                      if (picked?.path != null) {
                        setState(() => _localPathCtrl.text = picked!.path!);
                      }
                    },
                  ),
                ],
              ),
            ],

            const SizedBox(height: Insets.sm),
            TextFormField(
              key: const Key('plugin-builder-action-label'),
              controller: _actionCtrl,
              decoration: const InputDecoration(
                labelText: '1-Tap Action Button Label (optional)',
                hintText: 'e.g. Apply Glow, Run AI Erase',
              ),
            ),

            const SizedBox(height: Insets.lg),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Plugin Sliders (${_controls.length})',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                TextButton.icon(
                  key: const Key('plugin-builder-add-slider'),
                  onPressed: () {
                    setState(() {
                      final idx = _controls.length + 1;
                      _controls.add(
                        _DraftControl(
                          id: 'param_$idx',
                          label: 'Control $idx',
                        ),
                      );
                    });
                  },
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add Slider'),
                ),
              ],
            ),

            for (var i = 0; i < _controls.length; i++)
              Container(
                margin: const EdgeInsets.only(bottom: Insets.sm),
                padding: const EdgeInsets.all(Insets.sm),
                decoration: ProSurface.panel(scheme, borderRadius: Radii.smAll),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue: _controls[i].label,
                            decoration: const InputDecoration(
                              labelText: 'Slider Label',
                              isDense: true,
                            ),
                            onChanged: (v) {
                              _controls[i].label = v;
                              _controls[i].id = v
                                  .trim()
                                  .toLowerCase()
                                  .replaceAll(RegExp(r'[^a-z0-9]+'), '_');
                            },
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: _controls.length > 1
                              ? () => setState(() => _controls.removeAt(i))
                              : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: Insets.xs),
                    DropdownButtonFormField<String?>(
                      initialValue: _controls[i].targetParameter,
                      decoration: const InputDecoration(
                        labelText: 'Scrubbing Changes (optional)',
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Custom Plugin Parameter Only'),
                        ),
                        for (final p in const [
                          Parameter.contrast,
                          Parameter.clarity,
                          Parameter.vignette,
                          Parameter.exposure,
                          Parameter.dehaze,
                          Parameter.sharpen,
                          Parameter.denoiseLuma,
                          Parameter.highlights,
                          Parameter.shadows,
                        ])
                          DropdownMenuItem<String?>(
                            value: p.name,
                            child: Text('Drives ${specOf(p).label}'),
                          ),
                      ],
                      onChanged: (v) =>
                          setState(() => _controls[i].targetParameter = v),
                    ),
                    const SizedBox(height: Insets.xs),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            initialValue: _controls[i].min.toString(),
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Min',
                              isDense: true,
                            ),
                            onChanged: (v) => _controls[i].min =
                                double.tryParse(v) ?? 0.0,
                          ),
                        ),
                        const SizedBox(width: Insets.xs),
                        Expanded(
                          child: TextFormField(
                            initialValue: _controls[i].max.toString(),
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Max',
                              isDense: true,
                            ),
                            onChanged: (v) => _controls[i].max =
                                double.tryParse(v) ?? 1.0,
                          ),
                        ),
                        const SizedBox(width: Insets.xs),
                        Expanded(
                          child: TextFormField(
                            initialValue: _controls[i].defaultValue.toString(),
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Default',
                              isDense: true,
                            ),
                            onChanged: (v) => _controls[i].defaultValue =
                                double.tryParse(v) ?? 0.5,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

            const SizedBox(height: Insets.md),
            Text(
              'Hide Built-in Controls When Active (optional)',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: Insets.xs),
            Wrap(
              spacing: Insets.xs,
              runSpacing: Insets.xs,
              children: [
                for (final p in const [
                  Parameter.clarity,
                  Parameter.dehaze,
                  Parameter.vignette,
                  Parameter.grain,
                  Parameter.sharpen,
                  Parameter.denoiseLuma,
                ])
                  FilterChip(
                    label: Text(specOf(p).label),
                    selected: _hideParams.contains(p.name),
                    onSelected: (sel) {
                      setState(() {
                        if (sel) {
                          _hideParams.add(p.name);
                        } else {
                          _hideParams.remove(p.name);
                        }
                      });
                    },
                  ),
              ],
            ),
            if (_validationErrors.isNotEmpty)
              Container(
                key: const Key('plugin-builder-validation-errors'),
                margin: const EdgeInsets.only(top: Insets.md),
                padding: const EdgeInsets.all(Insets.sm),
                decoration: ProSurface.panel(
                  scheme,
                  borderRadius: Radii.smAll,
                  color: scheme.errorContainer,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final err in _validationErrors)
                      Text(
                        '• $err',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onErrorContainer,
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: Insets.xl),
            FilledButton.icon(
              key: const Key('plugin-builder-install-btn'),
              onPressed: _install,
              icon: const Icon(Icons.bolt),
              label: const Text('Install & Add to UI'),
            ),
            const SizedBox(height: Insets.xl),
          ],
        ),
      ),
    );
  }
}
