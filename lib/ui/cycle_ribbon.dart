import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/laine_theme.dart';

/// How a stretch of days is drawn. Each kind has its own shape as well as its own colour, so the
/// ribbon still reads without colour vision.
enum RibbonKind {
  /// Logged bleeding: a full-height solid bar.
  period,

  /// Likely fertile days: a slim bar through the middle.
  fertile,

  /// The expected period: an outlined, dashed bar.
  expected,
}

class RibbonSegment {
  const RibbonSegment(this.kind, this.fromDay, this.toDay);
  final RibbonKind kind;

  /// Cycle days, counted from 1 (the first day of bleeding), both included.
  final int fromDay, toDay;
}

/// Laine's signature: one cycle as a single bar, from day 1 to the end of the expected window,
/// with "you are here" on it. Used on Today, in the partner view and nowhere decorative.
/// It is a picture of what the words around it say, so it has no semantics of its own.
class CycleRibbon extends StatelessWidget {
  const CycleRibbon({super.key, required this.length, required this.segments, required this.day, this.intro = false});
  final int length;
  final List<RibbonSegment> segments;

  /// The marked cycle day (1-based).
  final int day;

  /// Walks the marker from day 1 to [day] once when first shown. Welcome screen only.
  final bool intro;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        // Picking another day slides the marker there, so the eye keeps its place in the cycle.
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: intro ? 1 : day.toDouble(), end: day.toDouble()),
          duration: intro && !MediaQuery.disableAnimationsOf(context) ? const Duration(milliseconds: 1100) : context.motion(240),
          curve: Curves.easeInOutCubic,
          builder: (context, at, _) => CustomPaint(
            size: const Size(double.infinity, 28),
            painter: _RibbonPainter(length: length, segments: segments, day: at, colors: context.laine),
          ),
        ),
      );
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter({required this.length, required this.segments, required this.day, required this.colors});
  final int length;
  final List<RibbonSegment> segments;
  final double day;
  final LaineColors colors;

  static const double _h = 16;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final top = (size.height - _h) / 2;
    final n = math.max(1, length);
    const pill = Radius.circular(_h / 2);
    canvas.drawRRect(
      RRect.fromLTRBR(0, top, size.width, top + _h, pill),
      Paint()..color = c.ink.withValues(alpha: c.isDusk ? 0.16 : 0.10),
    );
    double x(num d) => (d / n).clamp(0.0, 1.0) * size.width;
    for (final s in segments) {
      final l = x(s.fromDay - 1), r = x(s.toDay);
      if (r - l < 1) continue;
      switch (s.kind) {
        case RibbonKind.period:
          canvas.drawRRect(RRect.fromLTRBR(l, top, math.max(r, l + _h), top + _h, pill), Paint()..color = c.roseSolid);
        case RibbonKind.fertile:
          canvas.drawRRect(RRect.fromLTRBR(l, top + 5, r, top + _h - 5, const Radius.circular(3)), Paint()..color = c.sage);
        case RibbonKind.expected:
          final box = RRect.fromLTRBR(l + 1, top + 1, r - 1, top + _h - 1, pill);
          canvas.drawRRect(box, Paint()..color = c.predictedFill);
          drawDashed(canvas, box, c.isDusk ? c.rose : c.roseSolid);
      }
    }
    // The marker stays whole at both ends.
    final m = Offset(x(day - 0.5).clamp(12.0, math.max(12.0, size.width - 12)), size.height / 2);
    canvas.drawCircle(m, 11, Paint()..color = c.card);
    canvas.drawCircle(m, 9, Paint()..color = c.ink);
    canvas.drawCircle(m, 3.5, Paint()..color = c.card);
  }

  @override
  bool shouldRepaint(_RibbonPainter old) =>
      old.length != length || old.day != day || old.colors != colors || !identical(old.segments, segments);
}

/// A dashed outline, shared by every "expected, not logged" mark.
void drawDashed(Canvas canvas, RRect box, Color color, {double width = 1.6, double dash = 4, double gap = 3}) {
  final paint = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round;
  for (final metric in (Path()..addRRect(box)).computeMetrics()) {
    for (var d = 0.0; d < metric.length; d += dash + gap) {
      canvas.drawPath(metric.extractPath(d, math.min(d + dash, metric.length)), paint);
    }
  }
}

/// A key entry under the ribbon: the same shape as on the bar, then what it is and when.
class RibbonKey extends StatelessWidget {
  const RibbonKey({super.key, required this.kind, required this.text});
  final RibbonKind kind;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      CustomPaint(size: const Size(18, 10), painter: _KeyPainter(kind, c)),
      const SizedBox(width: 6),
      Flexible(child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.ink))),
    ]);
  }
}

class _KeyPainter extends CustomPainter {
  const _KeyPainter(this.kind, this.c);
  final RibbonKind kind;
  final LaineColors c;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(size.height / 2));
    switch (kind) {
      case RibbonKind.period:
        canvas.drawRRect(box, Paint()..color = c.roseSolid);
      case RibbonKind.fertile:
        canvas.drawRRect(
          RRect.fromLTRBR(0, size.height / 2 - 2.5, size.width, size.height / 2 + 2.5, const Radius.circular(3)),
          Paint()..color = c.sage,
        );
      case RibbonKind.expected:
        final b = box.deflate(1);
        canvas.drawRRect(b, Paint()..color = c.predictedFill);
        drawDashed(canvas, b, c.isDusk ? c.rose : c.roseSolid, width: 1.4, dash: 3, gap: 2.5);
    }
  }

  @override
  bool shouldRepaint(_KeyPainter old) => old.kind != kind || old.c != c;
}
