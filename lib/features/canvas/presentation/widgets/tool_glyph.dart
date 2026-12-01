import 'package:flutter/material.dart';
import 'package:zeroboard/features/canvas/domain/canvas_shapes.dart';
import 'package:zeroboard/features/canvas/presentation/canvas_editor_notifier.dart';

/// Small drawing of a shape tool (outline of the shape it creates). The free
/// arrow uses the infinity symbol to say "flexible, free-form connector".
class ToolGlyph extends StatelessWidget {
  /// Creates the glyph for [tool].
  const ToolGlyph({required this.tool, this.size = 24, this.color, super.key});

  /// Tool to draw.
  final CanvasTool tool;

  /// Width and height.
  final double size;

  /// Stroke color; defaults to the ambient icon color.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? IconTheme.of(context).color ?? Colors.black87;
    if (tool == CanvasTool.arrow) return Icon(Icons.all_inclusive, size: size, color: c);
    return ExcludeSemantics(
      child: CustomPaint(size: Size.square(size), painter: _GlyphPainter(tool, c)),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.tool, this.color);

  final CanvasTool tool;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    final box = Rect.fromLTWH(size.width * 0.1, size.height * 0.22, size.width * 0.8, size.height * 0.56);
    switch (tool) {
      case CanvasTool.rectangle:
        canvas.drawRect(box, paint);
      case CanvasTool.roundedRect:
        canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(box.height * 0.45)), paint);
      case CanvasTool.ellipse:
        canvas.drawOval(box, paint);
      case CanvasTool.diamond:
      case CanvasTool.parallelogram:
      case CanvasTool.triangle:
      case CanvasTool.hexagon:
        final kind = shapeKindOf(tool);
        final unit = kind == null ? null : unitOutlineOf(kind);
        if (unit == null) return;
        final area = tool == CanvasTool.diamond || tool == CanvasTool.triangle
            ? Rect.fromLTWH(size.width * 0.12, size.height * 0.1, size.width * 0.76, size.height * 0.8)
            : box;
        final path = Path();
        for (var i = 0; i < unit.length; i++) {
          final x = area.left + unit[i].$1 * area.width;
          final y = area.top + unit[i].$2 * area.height;
          i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
        }
        canvas.drawPath(path..close(), paint);
      case CanvasTool.line:
        canvas.drawLine(
          Offset(size.width * 0.15, size.height * 0.8),
          Offset(size.width * 0.85, size.height * 0.2),
          paint,
        );
      case CanvasTool.lineArrow:
        final a = Offset(size.width * 0.15, size.height * 0.8);
        final b = Offset(size.width * 0.85, size.height * 0.2);
        canvas
          ..drawLine(a, b, paint)
          ..drawLine(b, Offset(b.dx - size.width * 0.3, b.dy), paint)
          ..drawLine(b, Offset(b.dx, b.dy + size.height * 0.3), paint);
      case CanvasTool.select:
      case CanvasTool.text:
      case CanvasTool.pen:
      case CanvasTool.arrow:
      case CanvasTool.multi:
        break;
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.tool != tool || old.color != color;
}
