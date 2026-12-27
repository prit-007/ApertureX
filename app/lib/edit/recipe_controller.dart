import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/log/activity_log.dart';
import '../core/log/log_providers.dart';
import '../engine/engine.dart';
import 'adjustment_layer.dart';
import 'depth_sidecar.dart';
import 'history_tree.dart';
import 'parameter.dart';
import 'recipe.dart';
import 'recipe_state.dart';
import 'retouch_patch.dart';
import 'tone_curve.dart';
import 'tool_definition.dart';

/// Single source of truth for an edit session. Both shells (Lightroom panels
/// and the Snapseed gesture FSM) read and write exactly this one controller —
/// neither shell owns edit state (ADR 0008 §6).
///
/// History is backed by a non-linear Git-style DAG [HistoryTree] (Issue #97).
final recipeControllerProvider = NotifierProvider<RecipeController, RecipeState>(
  RecipeController.new,
);

/// Target tonal region for 3-way color grading wheels.
enum GradeWheelZone { shadows, midtones, highlights }

class RecipeController extends Notifier<RecipeState> {
  @override
  RecipeState build() {
    final tree = HistoryTree.initial();
    return RecipeState(
      recipe: EditRecipe.neutral,
      history: [RecipeHistoryEntry('Original', EditRecipe.neutral, tree.currentNodeId)],
      historyTree: tree,
      index: 0,
    );
  }

  int _historyFloor = 0;
  bool _inAdjustment = false;

  /// Optional command sink for routing parameter updates through
  /// `engine_execute` (and capturing commands in unit tests).
  void Function(String command, String paramsJson)? commandSink;

  /// Current edit floor index in `history`; [undo] will not step before this.
  int get historyFloor => _historyFloor;

  /// Sets the edit floor (defaults to the current committed history index).
  void setHistoryFloor([int? floor]) {
    _historyFloor = (floor ?? state.index).clamp(0, state.history.length - 1);
    final payload = jsonEncode({'floor': _historyFloor});
    if (commandSink != null) {
      commandSink!.call('history.setFloor', payload);
    } else if (AxEngine.isNativeInitialized) {
      unawaited(AxEngine.engineExecute('history.setFloor', paramsJson: payload));
    }
  }

  /// Marks the start of a continuous slider drag so it commits as one undo step.
  void beginAdjustment() {
    _inAdjustment = true;
    commandSink?.call('history.beginAdjustment', '{}');
  }

  /// Ends a continuous slider drag and commits a single undo step if dirty.
  void endAdjustment({String? label}) {
    _inAdjustment = false;
    commandSink?.call('history.endAdjustment', '{}');
    commit(label: label);
  }

  /// Returns whether a slider drag interaction is currently active.
  bool get inAdjustment => _inAdjustment;

  bool get isDirty => state.isDirty;

  /// Selects the UI's active parameter (also set on edits).
  void selectParameter(Parameter? parameter) =>
      state = state.copyWith(activeParameter: parameter);

  /// Sets [parameter] to an absolute [value] (clamped to its range).
  void update(Parameter parameter, double value) {
    final nextRecipe = withValue(state.recipe, parameter, value);
    state = state.copyWith(
      recipe: nextRecipe,
      activeParameter: parameter,
    );
    final payload = jsonEncode(<String, Object?>{
      'control': parameter.name,
      'value': valueOf(nextRecipe, parameter),
    });
    if (commandSink != null) {
      commandSink!.call('develop.set', payload);
    } else if (AxEngine.isNativeInitialized) {
      AxEngine.engineExecute('develop.set', paramsJson: payload).ignore();
    }
  }

  /// Applies an incremental [delta], scaled by the parameter's sensitivity.
  void applyDelta(Parameter parameter, double delta) {
    update(
      parameter,
      valueOf(state.recipe, parameter) + delta * specOf(parameter).scale,
    );
  }

  /// Resets [parameter] to neutral.
  void reset(Parameter parameter) =>
      update(parameter, specOf(parameter).neutral);

  /// Updates a dynamic control value for an installed modular plugin.
  void updatePluginParam(String pluginId, String controlId, double value) {
    final next = <String, Map<String, double>>{
      for (final e in state.recipe.pluginParams.entries)
        e.key: Map<String, double>.from(e.value),
    };
    final map = next.putIfAbsent(pluginId, () => <String, double>{});
    map[controlId] = value;
    state = state.copyWith(recipe: state.recipe.copyWith(pluginParams: next));
  }

  /// Resets a dynamic plugin control back to its default value (removing the
  /// override from [EditRecipe.pluginParams]).
  void resetPluginParam(String pluginId, String controlId) {
    final existing = state.recipe.pluginParams[pluginId];
    if (existing == null || !existing.containsKey(controlId)) return;
    final next = <String, Map<String, double>>{
      for (final e in state.recipe.pluginParams.entries)
        e.key: Map<String, double>.from(e.value),
    };
    next[pluginId]!.remove(controlId);
    if (next[pluginId]!.isEmpty) next.remove(pluginId);
    state = state.copyWith(recipe: state.recipe.copyWith(pluginParams: next));
  }

  static Map<String, Object?> _gradingPayload(EditRecipe r) => <String, Object?>{
    'shadowHue': r.gradeShadowHue,
    'shadowSat': r.gradeShadowSat,
    'shadowLum': r.gradeShadowLum,
    'midHue': r.gradeMidHue,
    'midSat': r.gradeMidSat,
    'midLum': r.gradeMidLum,
    'highlightHue': r.gradeHighlightHue,
    'highlightSat': r.gradeHighlightSat,
    'highlightLum': r.gradeHighlightLum,
    'globalHue': r.gradeGlobalHue,
    'globalSat': r.gradeGlobalSat,
    'globalLum': r.gradeGlobalLum,
    'blending': r.gradeBlending,
    'balance': r.gradeBalance,
  };

  static Map<String, Object?> _opticsPayload(EditRecipe r) => <String, Object?>{
    'removeChromaticAberration': r.removeChromaticAberration,
    'profileCorrections': r.profileCorrections,
  };

  static Map<String, Object?> _blurPayload(EditRecipe r) => <String, Object?>{
    'enabled': r.blurEnabled,
    'amount': r.blurAmount,
    'bokehShape': r.blurBokehShape,
  };

  static Map<String, Object?> _geometryPayload(EditRecipe r) => <String, Object?>{
    'crop': r.crop,
    'rotation': r.rotation,
    'flipH': r.flipH,
    'flipV': r.flipV,
    'straighten': r.straighten,
    'perspectiveX': r.perspectiveX,
    'perspectiveY': r.perspectiveY,
    'skewX': r.skewX,
    'skewY': r.skewY,
  };

  static List<Object?> _layersPayload(EditRecipe r) =>
      [for (final layer in r.layers) layer.toJson()];

  static List<Object?> _maskGroupsPayload(EditRecipe r) =>
      [for (final group in r.maskGroups) group.toJson()];

  static List<Object?> _retouchPayload(EditRecipe r) =>
      [for (final patch in r.retouchPatches) patch.toJson()];

  /// Mirrors a structured part of the recipe (layers, mask groups, retouch
  /// patches, point colours, …) into the engine session.
  ///
  /// Phase 5 asks for a single JSON command protocol: the engine session has
  /// to know about every edit, not only the scalar sliders.
  void _sendState(String section, Object? value) {
    _sendCommand('develop.setState', {'section': section, 'value': value});
  }

  void _sendCommand(String command, Map<String, Object?> params) {
    final payload = jsonEncode(params);
    if (commandSink != null) {
      commandSink!.call(command, payload);
      return;
    }
    if (!AxEngine.isNativeInitialized) return;
    try {
      AxEngine.engineExecute(command, paramsJson: payload).ignore();
    } catch (e, st) {
      // A command the engine does not know (or a bridge that is not wired)
      // must never break the editor: the recipe stays the source of truth.
      axLog(
        LogDomain.engine,
        'engineExecute("$command") failed',
        level: LogLevel.warning,
        error: e.toString(),
        stack: st.toString(),
      );
    }
  }

  /// Replaces one tone curve (live edit; commit separately).
  void setCurve(ToneCurveChannel channel, ToneCurve curve) {
    final recipe = switch (channel) {
      ToneCurveChannel.master => state.recipe.copyWith(masterCurve: curve),
      ToneCurveChannel.red => state.recipe.copyWith(redCurve: curve),
      ToneCurveChannel.green => state.recipe.copyWith(greenCurve: curve),
      ToneCurveChannel.blue => state.recipe.copyWith(blueCurve: curve),
    };
    state = state.copyWith(recipe: recipe);
    final pts = <List<double>>[];
    for (var i = 0; i + 1 < curve.points.length; i += 2) {
      pts.add([curve.points[i], curve.points[i + 1]]);
    }
    _sendCommand('develop.setCurve', {
      'channel': channel.name,
      'points': pts,
    });
  }

  /// Updates one HSL color-mixer band (0..7) component(s). Live edit.
  void setHslBand(
    int band, {
    double? hue,
    double? saturation,
    double? luminance,
  }) => setHsl(band, hue: hue, saturation: saturation, luminance: luminance);

  /// Updates one HSL color-mixer band (0..7) component(s). Live edit.
  void setHsl(
    int band, {
    double? hue,
    double? saturation,
    double? luminance,
  }) {
    final values = [...state.recipe.hsl];
    if (hue != null) values[band * 3] = hue.clamp(-1.0, 1.0);
    if (saturation != null) values[band * 3 + 1] = saturation.clamp(-1.0, 1.0);
    if (luminance != null) values[band * 3 + 2] = luminance.clamp(-1.0, 1.0);
    state = state.copyWith(recipe: state.recipe.copyWith(hsl: values));
    _sendCommand('develop.setHsl', {
      'band': band,
      'hue': values[band * 3],
      'saturation': values[band * 3 + 1],
      'luminance': values[band * 3 + 2],
    });
  }

  /// Updates a 3-way color grading wheel (shadows, midtones, highlights).
  void setGradeWheel(
    GradeWheelZone zone, {
    double? hue,
    double? sat,
    double? lum,
  }) {
    final recipe = switch (zone) {
      GradeWheelZone.shadows => state.recipe.copyWith(
        gradeShadowHue: hue?.clamp(0.0, 360.0),
        gradeShadowSat: sat?.clamp(0.0, 1.0),
        gradeShadowLum: lum?.clamp(-1.0, 1.0),
      ),
      GradeWheelZone.midtones => state.recipe.copyWith(
        gradeMidHue: hue?.clamp(0.0, 360.0),
        gradeMidSat: sat?.clamp(0.0, 1.0),
        gradeMidLum: lum?.clamp(-1.0, 1.0),
      ),
      GradeWheelZone.highlights => state.recipe.copyWith(
        gradeHighlightHue: hue?.clamp(0.0, 360.0),
        gradeHighlightSat: sat?.clamp(0.0, 1.0),
        gradeHighlightLum: lum?.clamp(-1.0, 1.0),
      ),
    };
    state = state.copyWith(recipe: recipe);
    _sendState('grading', _gradingPayload(state.recipe));
  }

  /// Applies 2D trackball deltas to a color grading wheel:
  /// [hueDelta] in degrees, wrapping around 0..360°.
  /// [satDelta] normalized delta, clamped to 0..1.
  void applyGradeWheel2DDelta(
    GradeWheelZone zone, {
    required double hueDelta,
    required double satDelta,
  }) {
    final (currentHue, currentSat, currentLum) = switch (zone) {
      GradeWheelZone.shadows => (
        state.recipe.gradeShadowHue,
        state.recipe.gradeShadowSat,
        state.recipe.gradeShadowLum,
      ),
      GradeWheelZone.midtones => (
        state.recipe.gradeMidHue,
        state.recipe.gradeMidSat,
        state.recipe.gradeMidLum,
      ),
      GradeWheelZone.highlights => (
        state.recipe.gradeHighlightHue,
        state.recipe.gradeHighlightSat,
        state.recipe.gradeHighlightLum,
      ),
    };
    final newHue = ((currentHue + hueDelta) % 360.0 + 360.0) % 360.0;
    final newSat = (currentSat + satDelta).clamp(0.0, 1.0);
    setGradeWheel(zone, hue: newHue, sat: newSat, lum: currentLum);
  }

  /// Updates global color grading parameters (blending, balance).
  void setGradeGlobal({
    double? blending,
    double? balance,
  }) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(
        gradeBlending: blending?.clamp(0.0, 1.0),
        gradeBalance: balance?.clamp(-1.0, 1.0),
      ),
    );
    _sendState('grading', _gradingPayload(state.recipe));
  }

  /// Updates the global color grading wheel (hue `0..360`, sat `0..1`, lum `-1..1`).
  void setGradeGlobalWheel({
    double? hue,
    double? sat,
    double? lum,
  }) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(
        gradeGlobalHue: hue?.clamp(0.0, 360.0),
        gradeGlobalSat: sat?.clamp(0.0, 1.0),
        gradeGlobalLum: lum?.clamp(-1.0, 1.0),
      ),
    );
    _sendState('grading', _gradingPayload(state.recipe));
  }

  /// Rotates by [delta] quarter turns clockwise.
  void rotate(int delta) {
    final r = ((state.recipe.rotation + delta) % 4 + 4) % 4;
    state = state.copyWith(recipe: state.recipe.copyWith(rotation: r));
    _sendCommand('develop.setGeometry', {'rotation': r.toDouble()});
  }

  void toggleFlipH() {
    final flipH = !state.recipe.flipH;
    state = state.copyWith(recipe: state.recipe.copyWith(flipH: flipH));
    _sendCommand('develop.setGeometry', {'flipH': flipH});
  }

  void toggleFlipV() {
    final flipV = !state.recipe.flipV;
    state = state.copyWith(recipe: state.recipe.copyWith(flipV: flipV));
    _sendCommand('develop.setGeometry', {'flipV': flipV});
  }

  void setPerspectiveX(double degrees) {
    final v = degrees.clamp(-1.0, 1.0);
    state = state.copyWith(recipe: state.recipe.copyWith(perspectiveX: v));
    _sendCommand('develop.setGeometry', {'perspectiveX': v});
  }

  void setPerspectiveY(double degrees) {
    final v = degrees.clamp(-1.0, 1.0);
    state = state.copyWith(recipe: state.recipe.copyWith(perspectiveY: v));
    _sendCommand('develop.setGeometry', {'perspectiveY': v});
  }

  void setSkewX(double degrees) {
    final v = degrees.clamp(-1.0, 1.0);
    state = state.copyWith(recipe: state.recipe.copyWith(skewX: v));
    _sendCommand('develop.setGeometry', {'skewX': v});
  }

  void setSkewY(double degrees) {
    final v = degrees.clamp(-1.0, 1.0);
    state = state.copyWith(recipe: state.recipe.copyWith(skewY: v));
    _sendCommand('develop.setGeometry', {'skewY': v});
  }

  void setStraighten(double degrees) {
    final v = degrees.clamp(-45.0, 45.0);
    state = state.copyWith(recipe: state.recipe.copyWith(straighten: v));
    _sendCommand('develop.setGeometry', {'straighten': v});
  }

  void setVertical(double v) { final n=v.clamp(-1.0,1.0); state = state.copyWith(recipe: state.recipe.copyWith(vertical:n)); _sendCommand('develop.setGeometry', {'vertical': n}); }
  void setHorizontal(double v) { final n=v.clamp(-1.0,1.0); state = state.copyWith(recipe: state.recipe.copyWith(horizontal:n)); _sendCommand('develop.setGeometry', {'horizontal': n}); }
  void setAspect(double v) { final n=v.clamp(-1.0,1.0); state = state.copyWith(recipe: state.recipe.copyWith(aspect:n)); _sendCommand('develop.setGeometry', {'aspect': n}); }
  void setScale(double v) { final n=v.clamp(0.5,2.0); state = state.copyWith(recipe: state.recipe.copyWith(scale:n)); _sendCommand('develop.setGeometry', {'scale': n}); }
  void setOffsetX(double v) { final n=v.clamp(-1.0,1.0); state = state.copyWith(recipe: state.recipe.copyWith(offsetX:n)); _sendCommand('develop.setGeometry', {'offsetX': n}); }
  void setOffsetY(double v) { final n=v.clamp(-1.0,1.0); state = state.copyWith(recipe: state.recipe.copyWith(offsetY:n)); _sendCommand('develop.setGeometry', {'offsetY': n}); }

  void setRemoveChromaticAberration(bool value) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(removeChromaticAberration: value),
    );
    _sendState('optics', _opticsPayload(state.recipe));
    commit(label: 'Remove CA');
  }

  void setProfileCorrections(bool value) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(profileCorrections: value),
    );
    _sendCommand('develop.set', {'control': 'profileCorrections', 'value': value ? 1.0 : 0.0});
    commit(label: 'Profile Corrections');
  }

  void setBlurEnabled(bool value) {
    final nextAmount = (value && state.recipe.blurAmount <= 0.0) ? 0.45 : state.recipe.blurAmount;
    state = state.copyWith(
      recipe: state.recipe.copyWith(
        blurEnabled: value,
        blurAmount: nextAmount,
      ),
    );
    _sendState('blur', _blurPayload(state.recipe));
    commit(label: 'Lens Blur');
  }

  void setBlurBokehShape(int shapeIndex) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(blurBokehShape: shapeIndex),
    );
    _sendState('blur', _blurPayload(state.recipe));
    commit(label: 'Bokeh Shape');
  }

  void setDepthField(DepthSidecarData? data, {String? sidecarPath}) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(
        depthField: data,
        depthSidecar: sidecarPath ?? state.recipe.depthSidecar,
        depthSidecarPath: sidecarPath ?? state.recipe.depthSidecarPath,
      ),
    );
    _sendState('depth', <String, Object?>{
      'sidecar': state.recipe.depthSidecar,
      'sidecarPath': state.recipe.depthSidecarPath,
      'depthField': state.recipe.depthField?.toJson(),
    });
  }

  void setShaderLabPreset(int preset) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(shaderLabPreset: preset),
    );
    _sendCommand('develop.set', {'control': 'shaderLabPreset', 'value': preset.toDouble()});
    commit(label: 'Shader Preset');
  }



  void setProcessVersion(int version) {
    final v = version.clamp(1, 7);
    state = state.copyWith(recipe: state.recipe.copyWith(processVersion: v));
    _sendCommand('develop.processVersion', {'version': v});
    commit(label: 'Process Version');
  }

  void setHdrEdit({double? maxEv, double? brightness, double? contrast, double? highlights, double? shadows, double? whites, double? clarity}) {
    state = state.copyWith(recipe: state.recipe.copyWith(
      hdrMaxEv: maxEv, sdrBrightness: brightness, sdrContrast: contrast,
      sdrHighlights: highlights, sdrShadows: shadows, sdrWhites: whites, sdrClarity: clarity,
    ));
    _sendCommand('develop.hdr', {
      'maxEv': state.recipe.hdrMaxEv,
      'sdrBrightness': state.recipe.sdrBrightness,
      'sdrContrast': state.recipe.sdrContrast,
      'sdrHighlights': state.recipe.sdrHighlights,
      'sdrShadows': state.recipe.sdrShadows,
      'sdrWhites': state.recipe.sdrWhites,
      'sdrClarity': state.recipe.sdrClarity,
    });
  }

  /// Captures the current settings as this photo's "before" state.
  ///
  /// The capture is per-photo (it lives in the recipe state), so switching
  /// photos never leaks one photo's before state into the next.
  void captureBefore() {
    state = state.copyWith(beforeRecipe: state.recipe);
    _sendCommand('develop.before.capture', const {});
  }

  /// Restores the captured "before" settings.
  void applyBefore() {
    final before = state.beforeRecipe;
    if (before == null) {
      _sendCommand('develop.before.apply', const {});
      return;
    }
    state = state.copyWith(recipe: before);
    _sendCommand('develop.before.apply', const {});
  }

  /// Clears the captured "before" settings.
  void clearBefore() {
    state = state.copyWith(beforeRecipe: null);
  }
  void copySettings({List<String>? groups}) => _sendCommand('develop.copySettings', {'groups': groups ?? []});
  void pasteSettings({List<String>? groups}) => _sendCommand('develop.pasteSettings', {'groups': groups ?? []});

  /// Applies a crop (and optional rotation/flip) as one committed step.
  void applyCrop({
    required List<double> crop,
    int? rotation,
    bool? flipH,
  }) {
    var recipe = state.recipe.copyWith(crop: crop);
    if (rotation != null) {
      recipe = recipe.copyWith(rotation: ((rotation % 4) + 4) % 4);
    }
    if (flipH != null) recipe = recipe.copyWith(flipH: flipH);
    state = state.copyWith(recipe: recipe);
    _sendState('geometry', _geometryPayload(state.recipe));
    commit(label: 'Crop');
  }

  /// Resets every edit back to neutral.
  void resetAll() => loadRecipe(EditRecipe.neutral, label: 'Reset');

  /// Applies a shareable look (tool definition) onto the current recipe with optional [amount] (0.0 to 2.0).
  void applyTool(ToolDefinition tool, {double amount = 1.0}) {
    state = state.copyWith(recipe: tool.applyTo(state.recipe, amount: amount));
    _sendState('recipe', state.recipe.toJson());
    axLog(LogDomain.preset, 'Applied tool preset: ${tool.name} at ${(amount * 100).round()}%');
  }

  /// Appends a local adjustment layer (masking).
  void addLayer(AdjustmentLayer layer) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(
        layers: [...state.recipe.layers, layer],
      ),
    );
    _sendState('layers', _layersPayload(state.recipe));
    axLog(LogDomain.editor, 'Added mask layer: ${layer.maskKind.name}');
  }

  /// Removes the layer at [index].
  void removeLayerAt(int index) {
    final layers = [...state.recipe.layers];
    if (index < 0 || index >= layers.length) return;
    final removed = layers.removeAt(index);
    state = state.copyWith(recipe: state.recipe.copyWith(layers: layers));
    _sendState('layers', _layersPayload(state.recipe));
    axLog(LogDomain.editor, 'Removed mask layer at $index: ${removed.maskKind.name}');
  }

  /// Replaces the layer at [index] (node moves/resizes/parameter edits,
  /// issue #25). Out-of-range indices are ignored.
  void updateLayerAt(int index, AdjustmentLayer layer) {
    final layers = [...state.recipe.layers];
    if (index < 0 || index >= layers.length) return;
    layers[index] = layer;
    state = state.copyWith(recipe: state.recipe.copyWith(layers: layers));
    _sendState('layers', _layersPayload(state.recipe));
    axLog(LogDomain.editor, 'Updated mask layer at $index: ${layer.maskKind.name}');
  }

  void clearLayers() {
    state = state.copyWith(recipe: state.recipe.copyWith(layers: const []));
    _sendState('layers', _layersPayload(state.recipe));
    axLog(LogDomain.editor, 'Cleared all mask layers');
  }

  /// Adds a mask group.
  void addMaskGroup(MaskGroup group) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(
        maskGroups: [...state.recipe.maskGroups, group],
      ),
    );
    _sendState('maskGroups', _maskGroupsPayload(state.recipe));
    axLog(LogDomain.editor, 'Added mask group: ${group.name}');
  }

  /// Updates a mask group by id.
  void updateMaskGroup(MaskGroup group) {
    final groups = state.recipe.maskGroups
        .map((g) => g.id == group.id ? group : g)
        .toList();
    state = state.copyWith(
      recipe: state.recipe.copyWith(maskGroups: groups),
    );
    _sendState('maskGroups', _maskGroupsPayload(state.recipe));
    axLog(LogDomain.editor, 'Updated mask group: ${group.name}');
  }

  /// Removes a mask group and all member layers.
  void removeMaskGroup(String groupId) {
    final groups =
        state.recipe.maskGroups.where((g) => g.id != groupId).toList();
    final layers =
        state.recipe.layers.where((l) => l.groupId != groupId).toList();
    state = state.copyWith(
      recipe: state.recipe.copyWith(
        maskGroups: groups,
        layers: layers,
      ),
    );
    _sendState('maskGroups', _maskGroupsPayload(state.recipe));
    _sendState('layers', _layersPayload(state.recipe));
    axLog(LogDomain.editor, 'Removed mask group: $groupId');
  }

  /// Appends a layer to a specific group with join operation.
  void addLayerToGroup({
    required String groupId,
    required AdjustmentLayer layer,
    MaskJoinOp joinOp = MaskJoinOp.add,
  }) {
    final member = layer.copyWith(groupId: groupId, joinOp: joinOp);
    state = state.copyWith(
      recipe: state.recipe.copyWith(
        layers: [...state.recipe.layers, member],
      ),
    );
    _sendState('layers', _layersPayload(state.recipe));
  }

  /// Updates join operation of the layer at [index].
  void setLayerJoinOp(int index, MaskJoinOp joinOp) {
    if (index < 0 || index >= state.recipe.layers.length) return;
    final layer = state.recipe.layers[index].copyWith(joinOp: joinOp);
    updateLayerAt(index, layer);
  }

  /// Appends a retouch patch (heal/clone blemish removal).
  void addRetouchPatch(RetouchPatch patch) {
    state = state.copyWith(
      recipe: state.recipe.copyWith(
        retouchPatches: [...state.recipe.retouchPatches, patch],
      ),
    );
    _sendState('retouchPatches', _retouchPayload(state.recipe));
    commit(
      label: switch (patch.mode) {
        RetouchMode.heal => 'Heal',
        RetouchMode.clone => 'Clone',
        RetouchMode.skinSmooth => 'Skin Smooth',
        RetouchMode.eyeBrighten => 'Eye Brighten',
        RetouchMode.teethWhiten => 'Teeth Whiten',
        RetouchMode.remove => 'Remove',
        RetouchMode.fill => 'Fill',
      },
    );
  }

  /// Replaces the retouch patch at [index].
  void updateRetouchPatchAt(int index, RetouchPatch patch) {
    final patches = [...state.recipe.retouchPatches];
    if (index < 0 || index >= patches.length) return;
    patches[index] = patch;
    state = state.copyWith(
      recipe: state.recipe.copyWith(retouchPatches: patches),
    );
    _sendState('retouchPatches', _retouchPayload(state.recipe));
  }

  /// Removes the retouch patch at [index].
  void removeRetouchPatchAt(int index) {
    final patches = [...state.recipe.retouchPatches];
    if (index < 0 || index >= patches.length) return;
    patches.removeAt(index);
    state = state.copyWith(
      recipe: state.recipe.copyWith(retouchPatches: patches),
    );
    commit(label: 'Remove Patch');
  }

  /// Clears every retouch patch.
  void clearRetouchPatches() {
    if (state.recipe.retouchPatches.isEmpty) return;
    state = state.copyWith(
      recipe: state.recipe.copyWith(retouchPatches: const []),
    );
    _sendState('retouchPatches', _retouchPayload(state.recipe));
    commit(label: 'Clear Retouch');
  }

  /// Replaces the session with [recipe] from a sidecar/preset, resetting the
  /// history to a single node.
  void loadRecipe(EditRecipe recipe, {String label = 'Loaded'}) {
    final tree = HistoryTree.initial(initialRecipe: recipe, rootLabel: label);
    state = RecipeState(
      recipe: recipe,
      history: [RecipeHistoryEntry(label, recipe, tree.currentNodeId)],
      historyTree: tree,
      index: 0,
    );
    // A new photo starts without a captured "before" state.
    state = state.copyWith(beforeRecipe: null);
    _sendState('recipe', recipe.toJson());
    axLog(LogDomain.editor, 'Loaded recipe: $label');
  }

  /// Restores a full recipe (e.g. from a named snapshot or virtual copy), committing it
  /// as a new history node on the active branch without wiping previous DAG history.
  void restoreRecipe(EditRecipe recipe, {String label = 'Restore Snapshot'}) {
    state = state.copyWith(recipe: recipe);
    _sendState('recipe', recipe.toJson());
    commit(label: label);
  }

  /// Commits the live recipe as a new (optionally named) history node.
  ///
  /// Backed by the DAG [HistoryTree] (Issue #97). Appends a child to the current
  /// node on [HistoryTree.activeBranch] while preserving parallel branches.
  void commit({String? label, Map<String, dynamic>? metadata}) {
    if (!state.isDirty) return;
    final name = label ?? 'Edit';
    final currentTree = state.historyTree ??
        HistoryTree.initial(initialRecipe: state.committed);
    final updatedTree = currentTree.commit(
      recipe: state.recipe,
      label: name,
      metadata: metadata,
    );
    final lineage = updatedTree.activeLineage;
    final history = lineage
        .map((n) => RecipeHistoryEntry(n.label, n.recipe, n.id))
        .toList();

    state = state.copyWith(
      historyTree: updatedTree,
      history: history,
      index: history.length - 1,
    );
    axLog(LogDomain.editor, 'Committed edit: $name (branch: ${updatedTree.activeBranch})');
  }

  /// Discards live edits back to the current committed node.
  void cancel() => state = state.copyWith(recipe: state.committed);

  /// Steps back one history node along the active branch lineage, respecting [historyFloor].
  void undo() {
    if (state.index <= _historyFloor || state.index == 0) return;
    final i = state.index - 1;
    final targetEntry = state.history[i];
    final currentTree = state.historyTree;
    final updatedTree = targetEntry.nodeId != null && currentTree != null
        ? currentTree.jumpTo(targetEntry.nodeId!)
        : currentTree;

    state = state.copyWith(
      index: i,
      recipe: targetEntry.recipe,
      historyTree: updatedTree,
    );
    axLog(LogDomain.editor, 'Undo');
  }

  /// Steps forward one history node along the active branch lineage.
  void redo() {
    if (state.index >= state.history.length - 1) return;
    final i = state.index + 1;
    final targetEntry = state.history[i];
    final currentTree = state.historyTree;
    final updatedTree = targetEntry.nodeId != null && currentTree != null
        ? currentTree.jumpTo(targetEntry.nodeId!)
        : currentTree;

    state = state.copyWith(
      index: i,
      recipe: targetEntry.recipe,
      historyTree: updatedTree,
    );
    axLog(LogDomain.editor, 'Redo');
  }

  /// Returns the names of settings groups modified relative to [importRecipe]
  /// (defaults to [EditRecipe.neutral]).
  Set<String> modifiedGroups({EditRecipe? importRecipe}) {
    final base = importRecipe ?? EditRecipe.neutral;
    final r = state.recipe;
    final groups = <String>{};
    if (r.exposure != base.exposure ||
        r.contrast != base.contrast ||
        r.highlights != base.highlights ||
        r.shadows != base.shadows ||
        r.whites != base.whites ||
        r.blacks != base.blacks) {
      groups.add('light');
    }
    if (r.temperature != base.temperature ||
        r.tint != base.tint ||
        r.vibrance != base.vibrance ||
        r.saturation != base.saturation) {
      groups.add('color');
    }
    if (r.texture != base.texture ||
        r.clarity != base.clarity ||
        r.dehaze != base.dehaze ||
        r.vignette != base.vignette ||
        r.grain != base.grain) {
      groups.add('effects');
    }
    if (r.sharpen != base.sharpen ||
        r.denoiseLuma != base.denoiseLuma ||
        r.denoiseChroma != base.denoiseChroma) {
      groups.add('detail');
    }
    if (r.rotation != base.rotation ||
        r.flipH != base.flipH ||
        r.flipV != base.flipV ||
        r.straighten != base.straighten ||
        r.crop.toString() != base.crop.toString()) {
      groups.add('geometry');
    }
    if (r.layers.length != base.layers.length) {
      groups.add('masks');
    }
    if (r.retouchPatches.length != base.retouchPatches.length) {
      groups.add('retouch');
    }
    return groups;
  }

  /// Updates or inserts a Point Color sample at [index] (up to 8 samples).
  void setPointColor(int index, PointColorDef sample) {
    final list = [...state.recipe.pointColors];
    if (index >= 0 && index < list.length) {
      list[index] = sample;
    } else if (list.length < 8) {
      list.add(sample);
    }
    state = state.copyWith(recipe: state.recipe.copyWith(pointColors: list));
    _sendState('pointColors', [
      for (final point in state.recipe.pointColors) point.toJson(),
    ]);
  }

  /// Replaces all Point Color samples.
  void setPointColors(List<PointColorDef> samples) {
    state = state.copyWith(recipe: state.recipe.copyWith(pointColors: samples));
    _sendState('pointColors', [
      for (final point in state.recipe.pointColors) point.toJson(),
    ]);
  }

  /// Dispatches `develop.auto` through the command sink / engine.
  Future<void> autoTone() async {
    const cmd = 'develop.auto';
    if (commandSink != null) {
      commandSink!.call(cmd, '{}');
      return;
    }
    if (!AxEngine.isNativeInitialized) return;
    final res = await AxEngine.engineExecute(cmd);
    final decoded = jsonDecode(res) as Map<String, dynamic>;
    var next = state.recipe;
    if (decoded['exposure'] is num) {
      next = next.copyWith(exposure: (decoded['exposure'] as num).toDouble());
    }
    if (decoded['contrast'] is num) {
      next = next.copyWith(contrast: (decoded['contrast'] as num).toDouble());
    }
    if (decoded['highlights'] is num) {
      next = next.copyWith(
        highlights: (decoded['highlights'] as num).toDouble(),
      );
    }
    if (decoded['shadows'] is num) {
      next = next.copyWith(shadows: (decoded['shadows'] as num).toDouble());
    }
    if (decoded['whites'] is num) {
      next = next.copyWith(whites: (decoded['whites'] as num).toDouble());
    }
    if (decoded['blacks'] is num) {
      next = next.copyWith(blacks: (decoded['blacks'] as num).toDouble());
    }
    if (decoded['vibrance'] is num) {
      next = next.copyWith(vibrance: (decoded['vibrance'] as num).toDouble());
    }
    state = state.copyWith(recipe: next);
    commit(label: 'Auto Tone');
  }

  /// Dispatches `develop.treatment` (`color` or `bw`) through the command sink / engine.
  void setTreatment(String mode) {
    final nextMode = mode == 'bw' ? 'bw' : 'color';
    final isBw = nextMode == 'bw';
    state = state.copyWith(recipe: state.recipe.copyWith(
      treatment: nextMode,
      saturation: isBw ? -1.0 : 0.0,
    ));
    _sendCommand('develop.treatment', {'treatment': nextMode});
    commit(label: 'Treatment');
  }

  /// Stores the 8-band B&W mixer and dispatches `develop.bwMix`.
  void setBwMix(List<double> bands) {
    final mix = List<double>.filled(8, 0);
    for (var i = 0; i < 8 && i < bands.length; i++) {
      mix[i] = bands[i].clamp(-1.0, 1.0);
    }
    state = state.copyWith(recipe: state.recipe.copyWith(bwMix: mix));
    _sendCommand('develop.bwMix', {'bwMix': mix});
    commit(label: 'B&W Mix');
  }

  /// Stores the red-eye correction spots and dispatches `develop.redeye.set`.
  void setRedEyeSpots(List<RedEyeSpot> spots) {
    state = state.copyWith(recipe: state.recipe.copyWith(redeyeSpots: spots));
    _sendCommand('develop.redeye.set', {
      'spots': [for (final spot in spots) spot.toJson()],
    });
    commit(label: 'Red Eye');
  }

  /// Pastes selected settings groups from [previous] onto the current recipe.
  void pasteFromPrevious(EditRecipe previous, {Set<String>? groups}) {
    final applyAll = groups == null;
    var next = state.recipe;
    if (applyAll || groups.contains('light')) {
      next = next.copyWith(
        exposure: previous.exposure,
        contrast: previous.contrast,
        highlights: previous.highlights,
        shadows: previous.shadows,
        whites: previous.whites,
        blacks: previous.blacks,
      );
    }
    if (applyAll || groups.contains('color')) {
      next = next.copyWith(
        temperature: previous.temperature,
        tint: previous.tint,
        vibrance: previous.vibrance,
        saturation: previous.saturation,
      );
    }
    if (applyAll || groups.contains('effects')) {
      next = next.copyWith(
        texture: previous.texture,
        clarity: previous.clarity,
        dehaze: previous.dehaze,
        vignette: previous.vignette,
        grain: previous.grain,
      );
    }
    if (applyAll || groups.contains('detail')) {
      next = next.copyWith(
        sharpen: previous.sharpen,
        denoiseLuma: previous.denoiseLuma,
        denoiseChroma: previous.denoiseChroma,
      );
    }
    state = state.copyWith(recipe: next);
    _sendState('recipe', next.toJson());
    commit(label: 'Paste Previous');
  }

  /// Jumps to a history node along the active branch lineage.
  void jumpTo(int index) {
    if (index < 0 || index >= state.history.length) return;
    final targetEntry = state.history[index];
    final currentTree = state.historyTree;
    final updatedTree = targetEntry.nodeId != null && currentTree != null
        ? currentTree.jumpTo(targetEntry.nodeId!)
        : currentTree;

    state = state.copyWith(
      index: index,
      recipe: targetEntry.recipe,
      historyTree: updatedTree,
    );
    axLog(LogDomain.editor, 'Jumped to history entry $index: ${targetEntry.label}');
  }

  /// Jumps to an arbitrary node in the DAG by [nodeId], regardless of active branch.
  void jumpToNode(NodeId nodeId) {
    final currentTree = state.historyTree;
    if (currentTree == null || !currentTree.nodes.containsKey(nodeId)) return;
    final updatedTree = currentTree.jumpTo(nodeId);
    final targetNode = updatedTree.nodes[nodeId]!;
    final lineage = updatedTree.activeLineage;
    final history = lineage
        .map((n) => RecipeHistoryEntry(n.label, n.recipe, n.id))
        .toList();
    final index = lineage.indexWhere((n) => n.id == nodeId);

    state = state.copyWith(
      historyTree: updatedTree,
      history: history,
      index: index >= 0 ? index : history.length - 1,
      recipe: targetNode.recipe,
    );
    axLog(LogDomain.editor, 'Jumped to DAG node $nodeId: ${targetNode.label}');
  }

  /// Creates a new named branch pointing at the current commit and switches to it.
  void createBranch(String branchName) {
    final currentTree = state.historyTree ??
        HistoryTree.initial(initialRecipe: state.committed);
    final updatedTree = currentTree.createBranch(branchName);
    state = state.copyWith(historyTree: updatedTree);
    axLog(LogDomain.editor, 'Created branch: $branchName');
  }

  /// Switches active branch to [branchName] and checks out its HEAD commit.
  void switchBranch(String branchName) {
    final currentTree = state.historyTree;
    if (currentTree == null || !currentTree.branches.containsKey(branchName)) return;
    final updatedTree = currentTree.switchBranch(branchName);
    final headNode = updatedTree.currentNode;
    final lineage = updatedTree.activeLineage;
    final history = lineage
        .map((n) => RecipeHistoryEntry(n.label, n.recipe, n.id))
        .toList();

    state = state.copyWith(
      historyTree: updatedTree,
      history: history,
      index: history.length - 1,
      recipe: headNode.recipe,
    );
    axLog(LogDomain.editor, 'Switched to branch: $branchName');
  }

  /// Deletes a branch pointer. The commits themselves remain in the DAG.
  void deleteBranch(String branchName) {
    final currentTree = state.historyTree;
    if (currentTree == null) return;
    final updatedTree = currentTree.deleteBranch(branchName);
    state = state.copyWith(historyTree: updatedTree);
    axLog(LogDomain.editor, 'Deleted branch: $branchName');
  }

  /// Automatically matches exposure level across photos to equalize visual brightness.
  void autoMatchExposure({required double targetExposure}) {
    update(Parameter.exposure, targetExposure.clamp(-5.0, 5.0));
    commit(label: 'Match Exposure');
  }
}
