import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../edit/recipe_controller.dart';
import '../../engine/engine.dart';
import '../../src/rust/api/geometry.dart' show ApiGuideLine;

/// Interactive 1–4 line Guided Upright dialog solving perspective + straighten
/// via `AxEngine.solveGuidedTransform` and `AxEngine.composeUprightManual`.
class GuidedUprightDialog extends ConsumerStatefulWidget {
  const GuidedUprightDialog({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const GuidedUprightDialog(),
    );
  }

  @override
  ConsumerState<GuidedUprightDialog> createState() => _GuidedUprightDialogState();
}

class _GuidedUprightDialogState extends ConsumerState<GuidedUprightDialog> {
  final List<ApiGuideLine> _guides = [];
  Offset? _dragStart;
  Offset? _dragEnd;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Guided Upright (1–4 lines)'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Draw up to 4 vertical or horizontal guide lines, then tap Apply.',
            style: TextStyle(fontSize: 12),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: 240,
            height: 240,
            child: LayoutBuilder(
              builder: (context, box) {
                return GestureDetector(
                  onPanStart: (d) {
                    if (_guides.length >= 4) return;
                    setState(() {
                      _dragStart = d.localPosition;
                      _dragEnd = d.localPosition;
                    });
                  },
                  onPanUpdate: (d) {
                    if (_dragStart == null) return;
                    setState(() => _dragEnd = d.localPosition);
                  },
                  onPanEnd: (_) {
                    if (_dragStart != null && _dragEnd != null) {
                      final x1 = (_dragStart!.dx / box.maxWidth).clamp(0.0, 1.0);
                      final y1 = (_dragStart!.dy / box.maxHeight).clamp(0.0, 1.0);
                      final x2 = (_dragEnd!.dx / box.maxWidth).clamp(0.0, 1.0);
                      final y2 = (_dragEnd!.dy / box.maxHeight).clamp(0.0, 1.0);
                      final isVert = (y2 - y1).abs() >= (x2 - x1).abs();
                      setState(() {
                        _guides.add(ApiGuideLine(
                          x1: x1,
                          y1: y1,
                          x2: x2,
                          y2: y2,
                          isVertical: isVert,
                        ));
                      });
                    }
                    _dragStart = null;
                    _dragEnd = null;
                  },
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Colors.black26,
                      border: Border.all(color: Colors.white24),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: CustomPaint(
                      painter: _GuidePainter(
                        guides: _guides,
                        dragStart: _dragStart,
                        dragEnd: _dragEnd,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _guides.clear()),
          child: const Text('Clear'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _guides.isEmpty
              ? null
              : () async {
                  final notifier = ref.read(recipeControllerProvider.notifier);
                  if (AxEngine.isNativeInitialized) {
                    final solved = await AxEngine.solveGuidedTransform(_guides);
                    await AxEngine.composeUprightManual(
                      mode: 2,
                      guides: _guides,
                      width: 1000,
                      height: 1000,
                      rotateDeg: solved.angleDeg,
                      vertical: solved.perspectiveY,
                      horizontal: solved.perspectiveX,
                    );
                    notifier.setStraighten(solved.angleDeg.clamp(-45.0, 45.0));
                    notifier.setPerspectiveX(solved.perspectiveX.clamp(-1.0, 1.0));
                    notifier.setPerspectiveY(solved.perspectiveY.clamp(-1.0, 1.0));
                    notifier.setSkewX(solved.skewX.clamp(-1.0, 1.0));
                    notifier.setSkewY(solved.skewY.clamp(-1.0, 1.0));
                    notifier.commit(label: 'Guided Upright');
                  }
                  if (context.mounted) Navigator.of(context).pop();
                },
          child: const Text('Apply'),
        ),
      ],
    );
  }
}

class _GuidePainter extends CustomPainter {
  _GuidePainter({required this.guides, this.dragStart, this.dragEnd});
  final List<ApiGuideLine> guides;
  final Offset? dragStart;
  final Offset? dragEnd;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.amber
      ..strokeWidth = 2.0;
    for (final g in guides) {
      canvas.drawLine(
        Offset(g.x1 * size.width, g.y1 * size.height),
        Offset(g.x2 * size.width, g.y2 * size.height),
        paint,
      );
    }
    if (dragStart != null && dragEnd != null) {
      canvas.drawLine(dragStart!, dragEnd!, paint..color = Colors.lightBlueAccent);
    }
  }

  @override
  bool shouldRepaint(covariant _GuidePainter old) => true;
}
