/// AI Task types supported by ApertureX on-device neural plugins.
enum AiTask {
  /// Detects foreground subjects, persons, and main objects for selective masking.
  subjectSegmentation,

  /// Fine portrait hair boundary extraction and matting.
  portraitHair,

  /// Monocular relative depth estimation for realistic optical bokeh blur.
  depthEstimation,

  /// Sky region detection and semantic replacement mask.
  skySegmentation,

  /// On-device super-resolution and neural detail upscaling.
  superResolution,

  /// Deep-learning neural sensor noise removal with edge and texture preservation.
  denoise,

  /// Neural color, film, or artistic style transfer.
  neuralFilter,

  /// Neural object removal and Fourier-convolution inpainting.
  inpainting;

  String get label {
    switch (this) {
      case AiTask.subjectSegmentation:
        return 'Subject Masking';
      case AiTask.portraitHair:
        return 'Hair & Portrait Matting';
      case AiTask.depthEstimation:
        return 'Depth Map Estimation';
      case AiTask.skySegmentation:
        return 'Sky Segmentation';
      case AiTask.superResolution:
        return 'Super Resolution';
      case AiTask.denoise:
        return 'AI Neural Denoise';
      case AiTask.neuralFilter:
        return 'Neural Style Filter';
      case AiTask.inpainting:
        return 'Neural Object Eraser';
    }
  }
}

/// Execution kind for modular ApertureX plugins.
enum PluginKind { onnx, formula, automation }

/// Output tensor/buffer contract accepted from the Rust engine for AI plugins.
enum RustOutputType {
  alphaMask,
  depthMap,
  denoisedRgba,
  upscaledRgba,
  inpaintedRgba,
  styleRgba,
  none;

  String get label => switch (this) {
        RustOutputType.alphaMask => 'Alpha Mask (0..1 plane)',
        RustOutputType.depthMap => 'Depth Map (0..1 plane)',
        RustOutputType.denoisedRgba => 'Denoised RGBA Buffer',
        RustOutputType.upscaledRgba => 'Upscaled RGBA Buffer',
        RustOutputType.inpaintedRgba => 'Inpainted RGBA Buffer',
        RustOutputType.styleRgba => 'Styled RGBA Buffer',
        RustOutputType.none => 'None (Pure Math / Macro)',
      };
}

/// Declarative Rust execution pipeline for 100% plugin-defined AI features
/// (e.g. AI Image Expansion, Relighting, Super-Resolution) without Rust edits.
class RustPipelineSpec {
  const RustPipelineSpec({
    this.preOp = 'none',
    this.padControlId,
    this.padPx,
    this.inputs = const [
      {'source': 'image_rgb', 'layout': 'nchw', 'norm': 'zero_one'},
    ],
    this.outputKind = 'rgba_image',
    this.composite = 'replace',
    this.blendControlId,
  });

  factory RustPipelineSpec.fromJson(Map<String, dynamic> json) =>
      RustPipelineSpec(
        preOp: json['preOp'] as String? ?? 'none',
        padControlId: json['padControlId'] as String?,
        padPx: (json['padPx'] as num?)?.toInt(),
        inputs: (json['inputs'] as List<dynamic>? ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList(),
        outputKind: json['outputKind'] as String? ?? 'rgba_image',
        composite: json['composite'] as String? ?? 'replace',
        blendControlId: json['blendControlId'] as String?,
      );

  final String preOp;
  final String? padControlId;
  final int? padPx;
  final List<Map<String, dynamic>> inputs;
  final String outputKind;
  final String composite;
  final String? blendControlId;

  Map<String, dynamic> toJson() => {
        'preOp': preOp,
        if (padControlId != null) 'padControlId': padControlId,
        if (padPx != null) 'padPx': padPx,
        'inputs': inputs,
        'outputKind': outputKind,
        'composite': composite,
        if (blendControlId != null) 'blendControlId': blendControlId,
      };
}

/// Valid Lightroom/Editor section IDs where plugin controls can be placed.
const Set<String> kValidPluginSections = {
  'light',
  'color',
  'effects',
  'detail',
  'retouch',
  'optics',
  'masking',
};

/// Result of validating a plugin manifest before installing/activating it.
class PluginValidationResult {
  const PluginValidationResult(this.errors);

  final List<String> errors;
  bool get isValid => errors.isEmpty;
}

/// Validates [plugin] so no dirty/incomplete/broken plugin can be installed.
///
/// - Formula/Automation plugins do NOT require any AI model file or URL.
/// - ONNX AI plugins MUST provide a valid `.onnx` path/URL, a [RustOutputType],
///   a valid UI placement, and at least 1 bounded controller.
PluginValidationResult validatePluginManifest(
  AiPluginModel plugin, {
  Set<String>? validParameters,
}) {
  final errors = <String>[];
  if (plugin.id.trim().isEmpty) {
    errors.add('Plugin id must not be empty.');
  }
  if (plugin.name.trim().isEmpty) {
    errors.add('Plugin name must not be empty.');
  }

  final section = plugin.uiPlacement?.lightroomSection;
  if (section != null && !kValidPluginSections.contains(section)) {
    errors.add('Invalid target section "$section".');
  }

  // Validate all controllers & their limits.
  final seenIds = <String>{};
  for (final c in plugin.controls) {
    if (c.id.trim().isEmpty) {
      errors.add('Every controller must have a non-empty id.');
    } else if (!seenIds.add(c.id)) {
      errors.add('Duplicate controller id "${c.id}".');
    }
    if (c.label.trim().isEmpty) {
      errors.add('Controller "${c.id}" must have a label.');
    }
    if (!c.min.isFinite || !c.max.isFinite || !c.defaultValue.isFinite) {
      errors.add('Controller "${c.label}" has non-finite limits.');
    } else if (c.min >= c.max) {
      errors.add(
        'Controller "${c.label}" min (${c.min}) must be strictly less than max (${c.max}).',
      );
    } else if (c.defaultValue < c.min || c.defaultValue > c.max) {
      errors.add(
        'Controller "${c.label}" default (${c.defaultValue}) must be within [${c.min}, ${c.max}].',
      );
    }
    if (c.type == 'toggle' && (c.min != 0.0 || c.max != 1.0)) {
      errors.add('Toggle controller "${c.label}" must have min=0 and max=1.');
    }
    if (c.targetParameter != null &&
        c.targetParameter!.isNotEmpty &&
        validParameters != null &&
        !validParameters.contains(c.targetParameter)) {
      errors.add(
        'Controller "${c.label}" targets unknown parameter "${c.targetParameter}".',
      );
    }
  }

  switch (plugin.kind) {
    case PluginKind.formula:
      final hasExpr = plugin.formulaExpression?.trim().isNotEmpty ?? false;
      final hasTargetParam = plugin.controls.any(
        (c) => c.targetParameter != null && c.targetParameter!.isNotEmpty,
      );
      if (!hasExpr && !hasTargetParam) {
        errors.add(
          'Math formula plugin must define a formula expression or bind at least one controller to a target parameter.',
        );
      }
      if (hasExpr && !_hasBalancedParens(plugin.formulaExpression!)) {
        errors.add('Formula expression has unbalanced parentheses.');
      }
      final hasAction = plugin.uiPlacement?.actionLabel?.trim().isNotEmpty ?? false;
      if (plugin.controls.isEmpty && !hasAction) {
        errors.add(
          'Formula plugin must define at least one controller or a 1-tap action.',
        );
      }
    case PluginKind.onnx:
      final pathCandidate =
          (plugin.localPath?.trim().isNotEmpty == true
                  ? plugin.localPath!
                  : (plugin.downloadUrl?.trim().isNotEmpty == true
                        ? plugin.downloadUrl!
                        : plugin.sourceUrl))
              .trim();
      if (pathCandidate.isEmpty) {
        errors.add('AI (.onnx) plugin requires a .onnx model path or URL.');
      } else if (!pathCandidate.toLowerCase().endsWith('.onnx') &&
          !plugin.isBuiltIn &&
          plugin.downloadUrl == null &&
          plugin.sourceUrl.isEmpty) {
        errors.add('AI model file must have a .onnx extension.');
      }
      if (plugin.localPath != null &&
          plugin.localPath!.trim().isNotEmpty &&
          !plugin.localPath!.trim().toLowerCase().endsWith('.onnx')) {
        errors.add('Local AI model path must end with .onnx.');
      }
      if (plugin.rustOutputType == RustOutputType.none) {
        errors.add(
          'AI (.onnx) plugin must declare what Rust output it accepts.',
        );
      }
      if (plugin.uiPlacement == null ||
          !kValidPluginSections.contains(plugin.uiPlacement!.lightroomSection)) {
        errors.add('AI (.onnx) plugin must declare a valid editor placement.');
      }
      if (plugin.controls.isEmpty) {
        errors.add(
          'AI (.onnx) plugin must declare at least one controller (e.g. strength/opacity) with limits.',
        );
      }
      if (plugin.rustPipeline != null) {
        const validPreOps = {'none', 'pad_canvas', 'resize', 'tile'};
        if (!validPreOps.contains(plugin.rustPipeline!.preOp)) {
          errors.add('Invalid rustPipeline preOp "${plugin.rustPipeline!.preOp}".');
        }
        if (plugin.rustPipeline!.inputs.isEmpty) {
          errors.add('rustPipeline must declare at least one input tensor.');
        }
      }
    case PluginKind.automation:
      final hasAction = plugin.uiPlacement?.actionLabel?.trim().isNotEmpty ?? false;
      if (plugin.controls.isEmpty && !hasAction) {
        errors.add(
          'Automation plugin must define a 1-tap action label or at least one controller.',
        );
      }
  }

  return PluginValidationResult(errors);
}

bool _hasBalancedParens(String expr) {
  var depth = 0;
  for (final code in expr.codeUnits) {
    if (code == 40) depth++;
    if (code == 41) depth--;
    if (depth < 0) return false;
  }
  return depth == 0;
}

/// Where a plugin injects its dynamic UI controls and what built-in controls
/// it hides when active.
class PluginUiPlacement {
  const PluginUiPlacement({
    this.lightroomSection = 'effects',
    this.snapseedTool,
    this.actionLabel,
    this.hideParameters = const [],
  });

  factory PluginUiPlacement.fromJson(Map<String, dynamic> json) =>
      PluginUiPlacement(
        lightroomSection: json['lightroomSection'] as String? ?? 'effects',
        snapseedTool: json['snapseedTool'] as String?,
        actionLabel: json['actionLabel'] as String?,
        hideParameters: (json['hideParameters'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
      );

  final String lightroomSection;
  final String? snapseedTool;
  final String? actionLabel;
  final List<String> hideParameters;

  Map<String, dynamic> toJson() => {
    'lightroomSection': lightroomSection,
    if (snapseedTool != null) 'snapseedTool': snapseedTool,
    if (actionLabel != null) 'actionLabel': actionLabel,
    if (hideParameters.isNotEmpty) 'hideParameters': hideParameters,
  };
}

/// Dynamic slider or toggle control declared in a plugin's `manifest.json`.
class AiPluginControl {
  const AiPluginControl({
    required this.id,
    required this.label,
    this.type = 'slider',
    this.min = 0.0,
    this.max = 100.0,
    this.defaultValue = 20.0,
    this.currentValue,
    this.targetParameter,
    this.unit,
  });

  factory AiPluginControl.fromJson(Map<String, dynamic> json) => AiPluginControl(
        id: json['id'] as String? ?? 'param',
        label: json['label'] as String? ?? 'Amount',
        type: json['type'] as String? ?? 'slider',
        min: (json['min'] as num?)?.toDouble() ?? 0.0,
        max: (json['max'] as num?)?.toDouble() ?? 100.0,
        defaultValue: (json['default'] as num?)?.toDouble() ?? 20.0,
        currentValue: (json['currentValue'] as num?)?.toDouble(),
        targetParameter: json['targetParameter'] as String?,
        unit: json['unit'] as String?,
      );

  final String id;
  final String label;
  final String type;
  final double min;
  final double max;
  final double defaultValue;
  final double? currentValue;
  final String? targetParameter;
  final String? unit;

  double get value => currentValue ?? defaultValue;

  AiPluginControl copyWith({double? currentValue, String? targetParameter, String? unit}) {
    return AiPluginControl(
      id: id,
      label: label,
      type: type,
      min: min,
      max: max,
      defaultValue: defaultValue,
      currentValue: currentValue ?? this.currentValue,
      targetParameter: targetParameter ?? this.targetParameter,
      unit: unit ?? this.unit,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'type': type,
        'min': min,
        'max': max,
        'default': defaultValue,
        if (currentValue != null) 'currentValue': currentValue,
        if (targetParameter != null) 'targetParameter': targetParameter,
        if (unit != null) 'unit': unit,
      };
}

/// Declarative metadata and specification for an on-device AI model / plugin.
class AiPluginModel {
  const AiPluginModel({
    required this.id,
    required this.name,
    required this.description,
    required this.author,
    required this.task,
    required this.sourceUrl,
    this.downloadUrl,
    this.modelFile,
    this.kind = PluginKind.onnx,
    this.rustOutputType = RustOutputType.alphaMask,
    this.formulaExpression,
    this.uiPlacement,
    this.rustPipeline,
    this.controls = const [],
    this.inputWidth = 512,
    this.inputHeight = 512,
    this.inputChannels = 3,
    this.outputChannels = 1,
    this.isBuiltIn = false,
    this.isEnabled = true,
    this.isInstalled = false,
    this.localPath,
    this.sha256,
    this.fileSizeBytes = 0,
    this.version = '1.0.0',
    this.license,
    this.documentation,
    this.howToUse = const [],
  });

  factory AiPluginModel.fromJson(Map<String, dynamic> json) {
    final idVal = (json['plugin_id'] ?? json['id'] ?? '') as String;
    final shape = json['input_shape'] as List<dynamic>?;
    final width = shape != null && shape.length >= 4
        ? (shape[3] as num).toInt()
        : ((json['inputWidth'] as num?)?.toInt() ?? 512);
    final height = shape != null && shape.length >= 4
        ? (shape[2] as num).toInt()
        : ((json['inputHeight'] as num?)?.toInt() ?? 512);
    final channels = shape != null && shape.length >= 2
        ? (shape[1] as num).toInt()
        : ((json['inputChannels'] as num?)?.toInt() ?? 3);

    final controlsJson = json['controls'] as List<dynamic>?;
    final controlsList = controlsJson != null
        ? controlsJson.map((c) => AiPluginControl.fromJson(c as Map<String, dynamic>)).toList()
        : const <AiPluginControl>[];

    return AiPluginModel(
      id: idVal,
      name: json['name'] as String? ?? 'Custom AI Plugin',
      description: json['description'] as String? ?? '',
      author: json['author'] as String? ?? 'Community',
      task: AiTask.values.firstWhere(
        (t) => t.name == (json['task'] ?? json['type']),
        orElse: () => AiTask.subjectSegmentation,
      ),
      sourceUrl: json['sourceUrl'] as String? ?? '',
      modelFile: json['model_file'] as String?,
      downloadUrl: json['download_url'] as String?,
      kind: PluginKind.values.firstWhere(
        (k) => k.name == json['kind'],
        orElse: () => PluginKind.onnx,
      ),
      rustOutputType: RustOutputType.values.firstWhere(
        (r) => r.name == json['rustOutputType'],
        orElse: () => RustOutputType.alphaMask,
      ),
      formulaExpression: json['formulaExpression'] as String?,
      uiPlacement: json['uiPlacement'] is Map<String, dynamic>
          ? PluginUiPlacement.fromJson(
              json['uiPlacement'] as Map<String, dynamic>,
            )
          : null,
      rustPipeline: json['rustPipeline'] is Map<String, dynamic>
          ? RustPipelineSpec.fromJson(
              json['rustPipeline'] as Map<String, dynamic>,
            )
          : null,
      controls: controlsList,
      inputWidth: width,
      inputHeight: height,
      inputChannels: channels,
      outputChannels: (json['outputChannels'] as num?)?.toInt() ?? 1,
      isBuiltIn: json['isBuiltIn'] as bool? ?? false,
      isEnabled: json['isEnabled'] as bool? ?? true,
      isInstalled: json['isInstalled'] as bool? ?? false,
      localPath: json['localPath'] as String?,
      sha256: json['sha256'] as String?,
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
      version: json['version'] as String? ?? '1.0.0',
      license: json['license'] as String?,
      documentation: json['documentation'] as String?,
      howToUse: (json['howToUse'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }

  final String id;
  final String name;
  final String description;
  final String author;
  final AiTask task;
  final String sourceUrl;
  final String? downloadUrl;
  final String? modelFile;
  final PluginKind kind;
  final RustOutputType rustOutputType;
  final String? formulaExpression;
  final PluginUiPlacement? uiPlacement;
  final RustPipelineSpec? rustPipeline;
  final List<AiPluginControl> controls;
  final int inputWidth;
  final int inputHeight;
  final int inputChannels;
  final int outputChannels;
  final bool isBuiltIn;
  final bool isEnabled;
  final bool isInstalled;
  final String? localPath;
  final String? sha256;
  final int fileSizeBytes;
  final String version;
  final String? license;
  final String? documentation;
  final List<String> howToUse;

  AiPluginModel copyWith({
    String? id,
    String? name,
    String? description,
    String? author,
    AiTask? task,
    String? sourceUrl,
    String? downloadUrl,
    String? modelFile,
    PluginKind? kind,
    RustOutputType? rustOutputType,
    String? formulaExpression,
    PluginUiPlacement? uiPlacement,
    RustPipelineSpec? rustPipeline,
    List<AiPluginControl>? controls,
    int? inputWidth,
    int? inputHeight,
    int? inputChannels,
    int? outputChannels,
    bool? isBuiltIn,
    bool? isEnabled,
    bool? isInstalled,
    String? localPath,
    String? sha256,
    int? fileSizeBytes,
    String? version,
    String? license,
    String? documentation,
    List<String>? howToUse,
  }) {
    return AiPluginModel(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      author: author ?? this.author,
      task: task ?? this.task,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      modelFile: modelFile ?? this.modelFile,
      kind: kind ?? this.kind,
      rustOutputType: rustOutputType ?? this.rustOutputType,
      formulaExpression: formulaExpression ?? this.formulaExpression,
      uiPlacement: uiPlacement ?? this.uiPlacement,
      rustPipeline: rustPipeline ?? this.rustPipeline,
      controls: controls ?? this.controls,
      inputWidth: inputWidth ?? this.inputWidth,
      inputHeight: inputHeight ?? this.inputHeight,
      inputChannels: inputChannels ?? this.inputChannels,
      outputChannels: outputChannels ?? this.outputChannels,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      isEnabled: isEnabled ?? this.isEnabled,
      isInstalled: isInstalled ?? this.isInstalled,
      localPath: localPath ?? this.localPath,
      sha256: sha256 ?? this.sha256,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      version: version ?? this.version,
      license: license ?? this.license,
      documentation: documentation ?? this.documentation,
      howToUse: howToUse ?? this.howToUse,
    );
  }

  Map<String, dynamic> toJson() => {
        'plugin_id': id,
        'name': name,
        'description': description,
        'author': author,
      'task': task.name,
      'sourceUrl': sourceUrl,
      if (downloadUrl != null) 'download_url': downloadUrl,
      if (modelFile != null) 'model_file': modelFile,
      'kind': kind.name,
      if (kind == PluginKind.onnx) 'rustOutputType': rustOutputType.name,
      if (formulaExpression != null) 'formulaExpression': formulaExpression,
      if (uiPlacement != null) 'uiPlacement': uiPlacement!.toJson(),
      if (rustPipeline != null) 'rustPipeline': rustPipeline!.toJson(),
      if (documentation != null) 'documentation': documentation,
      if (howToUse.isNotEmpty) 'howToUse': howToUse,
        'controls': controls.map((c) => c.toJson()).toList(),
        'input_shape': [1, inputChannels, inputHeight, inputWidth],
        'isBuiltIn': isBuiltIn,
        'isEnabled': isEnabled,
        'isInstalled': isInstalled,
        'localPath': localPath,
        'sha256': sha256,
        'fileSizeBytes': fileSizeBytes,
        'version': version,
        if (license != null) 'license': license,
      };

  String get tensorShapeLabel => '$inputWidth×$inputHeight×$inputChannels';
}
