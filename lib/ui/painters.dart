import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Laine's mark on a 32-unit grid: one cycle ring with a marker riding on it, the same
/// "you are here" dot as the cycle ribbon. Minimal and recognizable at 16 px; the launcher
/// icon and splash use the same geometry.
class LaineMarkPainter extends CustomPainter {
  const LaineMarkPainter(this.color, {this.cutout});
  final Color color;

  /// The color behind the mark, used for the gap around the dot (defaults to clear).
  final Color? cutout;

  static const Offset center = Offset(16, 16);
  static const double radius = 10;
  static const double stroke = 3.6;

  /// The dot sits at -40° on the ring (upper right).
  static Offset get dot => center + Offset(math.cos(-40 * math.pi / 180), math.sin(-40 * math.pi / 180)) * radius;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 32;
    canvas.save();
    canvas.scale(s);
    final ring = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color;
    if (cutout == null) {
      // Leave a clean gap around the dot without needing the background color.
      canvas.saveLayer(const Rect.fromLTWH(0, 0, 32, 32), Paint());
      canvas.drawCircle(center, radius, ring);
      canvas.drawCircle(dot, 4.1, Paint()..blendMode = BlendMode.clear);
      canvas.drawCircle(dot, 2.7, Paint()..color = color);
      canvas.restore();
    } else {
      canvas.drawCircle(center, radius, ring);
      canvas.drawCircle(dot, 4.1, Paint()..color = cutout!);
      canvas.drawCircle(dot, 2.7, Paint()..color = color);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LaineMarkPainter oldDelegate) => oldDelegate.color != color || oldDelegate.cutout != cutout;
}

class LaineMark extends StatelessWidget {
  const LaineMark({super.key, required this.color, this.size = 28});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(size: Size.square(size), painter: LaineMarkPainter(color)),
      );
}

/// Backspace key glyph (24 × 24 grid), drawn instead of a font icon.
class BackspacePainter extends CustomPainter {
  const BackspacePainter(this.color, this.fill);
  final Color color;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24;
    canvas.save();
    canvas.scale(s);
    final body = Path()
      ..moveTo(21, 5)
      ..lineTo(9.2, 5)
      ..quadraticBezierTo(8.7, 5, 8.44, 5.35)
      ..lineTo(3, 12)
      ..lineTo(8.44, 18.65)
      ..quadraticBezierTo(8.7, 19, 9.2, 19)
      ..lineTo(21, 19)
      ..quadraticBezierTo(22, 19, 22, 18)
      ..lineTo(22, 6)
      ..quadraticBezierTo(22, 5, 21, 5)
      ..close();
    canvas.drawPath(body, Paint()..color = fill);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(body, stroke);
    canvas.drawLine(const Offset(12.5, 9.5), const Offset(17.5, 14.5), stroke);
    canvas.drawLine(const Offset(17.5, 9.5), const Offset(12.5, 14.5), stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(BackspacePainter oldDelegate) => oldDelegate.color != color || oldDelegate.fill != fill;
}

/// Shared dashed circle ring used for predicted period days on WeekStrip and Calendar.
class DashedCirclePainter extends CustomPainter {
  const DashedCirclePainter(this.color, {this.strokeWidth = 1.6, this.dashes = 12});
  final Color color;
  final double strokeWidth;
  final int dashes;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    final rect = Offset.zero & size;
    final step = (2 * math.pi) / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect.deflate(strokeWidth / 2), i * step, step * 0.52, false, p);
    }
  }

  @override
  bool shouldRepaint(DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth || oldDelegate.dashes != dashes;
}
