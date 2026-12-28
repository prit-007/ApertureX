import 'package:material_ui/material_ui.dart';

/// Categories of photo editing tools and workflows in ApertureX.
enum ToolCategory {
  light('Light', Icons.wb_sunny_outlined),
  color('Color', Icons.palette_outlined),
  effects('Effects', Icons.auto_awesome),
  detail('Detail', Icons.details_outlined),
  optics('Optics', Icons.camera_outlined),
  geometry('Geometry', Icons.crop_rotate),
  masking('Masking', Icons.brush_outlined),
  plugins('Plugins', Icons.extension_outlined),
  workflow('Workflow', Icons.tune);

  const ToolCategory(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Comprehensive documentation model for a single tool or workflow in ApertureX.
class ToolGuideModel {
  const ToolGuideModel({
    required this.id,
    required this.title,
    required this.category,
    required this.summary,
    required this.description,
    required this.icon,
    required this.proTips,
    required this.bestUsedFor,
    this.shortcut,
    this.demoMin,
    this.demoMax,
    this.demoDefault,
    this.demoUnit,
  });
  final String id;
  final String title;
  final ToolCategory category;
  final String summary;
  final String description;
  final IconData icon;
  final List<String> proTips;
  final String bestUsedFor;
  final String? shortcut;

  /// Optional interactive simulator bounds.
  final double? demoMin;
  final double? demoMax;
  final double? demoDefault;
  final String? demoUnit;
}
