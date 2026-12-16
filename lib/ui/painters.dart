import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The Laine mark: one continuous wave inside an open tide ring (32 × 32 design grid).
class LaineMarkPainter extends CustomPainter {
  const LaineMarkPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 32;
    canvas.save();
    canvas.scale(s);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.25
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    // Ring: a 66-unit dash of a 78.5-unit circle, rotated −62°.
    const r = 12.5;
    const circumference = 2 * math.pi * r;
    canvas.drawArc(
      Rect.fromCircle(center: const Offset(16, 16), radius: r),
      -62 * math.pi / 180,
      66 / circumference * 2 * math.pi,
      false,
      paint,
    );
    final wave = Path()
      ..moveTo(8, 17.5)
      ..cubicTo(10.2, 13.3, 12.6, 13.3, 14.8, 17.5)
      ..cubicTo(17.0, 21.7, 19.4, 21.7, 21.6, 17.5)
      ..cubicTo(22.5, 15.8, 23.4, 14.9, 24.2, 14.7);
    canvas.drawPath(wave, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(LaineMarkPainter oldDelegate) => oldDelegate.color != color;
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

/// One segment of the Today arc, in cycle days counted from the anchor (day 1 = period start).
class ArcSegment {
  const ArcSegment(this.fromDay, this.toDay, this.color, {this.roundCap = false});
  final int fromDay;
  final int toDay;
  final Color color;
  final bool roundCap;
}

/// The Today semicircle (320 × 172 design grid): track, fertile window, predicted period,
/// logged bleed and the selected-day marker. Static: it repaints only when its inputs change.
class HeroArcPainter extends CustomPainter {
  const HeroArcPainter({
    required this.length,
    required this.segments,
    required this.markerFraction,
    required this.track,
    required this.markerStroke,
  });

  /// Cycle days the arc spans.
  final int length;
  final List<ArcSegment> segments;

  /// 0 (left end) … 1 (right end).
  final double markerFraction;
  final Color track;
  final Color markerStroke;

  static const double _r = 140;
  static const Offset _c = Offset(160, 160);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 320;
    canvas.save();
    canvas.scale(s);
    final rect = Rect.fromCircle(center: _c, radius: _r);
    Paint stroke(Color c, {bool round = false}) => Paint()
      ..color = c
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = round ? StrokeCap.round : StrokeCap.butt;

    canvas.drawArc(rect, math.pi, math.pi, false, stroke(track, round: true));
    for (final seg in segments) {
      final a = math.max(0.0, (seg.fromDay - 1) / length);
      final b = math.min(1.0, seg.toDay / length);
      if (b <= a) continue;
      canvas.drawArc(rect, math.pi + a * math.pi, (b - a) * math.pi, false, stroke(seg.color, round: seg.roundCap));
    }
    final f = math.max(0.0, math.min(1.0, markerFraction));
    final m = Offset(160 - _r * math.cos(f * math.pi), 160 - _r * math.sin(f * math.pi));
    canvas.drawCircle(m, 9, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawCircle(
      m,
      9,
      Paint()
        ..color = markerStroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.5,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(HeroArcPainter oldDelegate) =>
      oldDelegate.length != length ||
      oldDelegate.markerFraction != markerFraction ||
      oldDelegate.track != track ||
      oldDelegate.markerStroke != markerStroke ||
      oldDelegate.segments.length != segments.length ||
      !_sameSegments(oldDelegate.segments, segments);

  static bool _sameSegments(List<ArcSegment> a, List<ArcSegment> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].fromDay != b[i].fromDay || a[i].toDay != b[i].toDay || a[i].color != b[i].color) return false;
    }
    return true;
  }
}
