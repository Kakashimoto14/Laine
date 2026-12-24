import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/laine_theme.dart';

/// Laine is French for wool, so her helpers are small balls of yarn. Each one has a face that
/// shows a feeling or symptom. The label next to it always says the same thing in words.
enum YarnEyes { dot, closed, flat, cross, sad, angry }

enum YarnMouth { smile, open, flat, frown, wavy, round }

enum YarnExtra { none, bolt, bandage, moon, tear, flame, spots }

enum YarnHue { pink, coral, lilac, honey }

@immutable
class YarnLook {
  const YarnLook(this.hue, this.eyes, this.mouth, [this.extra = YarnExtra.none]);
  final YarnHue hue;
  final YarnEyes eyes;
  final YarnMouth mouth;
  final YarnExtra extra;

  static const calm = YarnLook(YarnHue.pink, YarnEyes.closed, YarnMouth.smile);
  static const hello = YarnLook(YarnHue.pink, YarnEyes.dot, YarnMouth.smile);
}

/// Symptoms and moods that have their own face. Everything else keeps its plain icon, and
/// self-harm thoughts never get a cartoon.
const Map<String, YarnLook> yarnLooks = {
  'Cramps': YarnLook(YarnHue.coral, YarnEyes.cross, YarnMouth.wavy, YarnExtra.bolt),
  'Pelvic pain': YarnLook(YarnHue.coral, YarnEyes.sad, YarnMouth.frown, YarnExtra.bolt),
  'Back pain': YarnLook(YarnHue.coral, YarnEyes.sad, YarnMouth.wavy),
  'Headache': YarnLook(YarnHue.pink, YarnEyes.sad, YarnMouth.frown, YarnExtra.bandage),
  'Migraine': YarnLook(YarnHue.pink, YarnEyes.cross, YarnMouth.frown, YarnExtra.bolt),
  'Bloating': YarnLook(YarnHue.honey, YarnEyes.dot, YarnMouth.round),
  'Nausea': YarnLook(YarnHue.honey, YarnEyes.flat, YarnMouth.wavy),
  'Fatigue': YarnLook(YarnHue.lilac, YarnEyes.flat, YarnMouth.frown, YarnExtra.moon),
  'Trouble sleeping': YarnLook(YarnHue.lilac, YarnEyes.dot, YarnMouth.flat, YarnExtra.moon),
  'Acne': YarnLook(YarnHue.pink, YarnEyes.dot, YarnMouth.flat, YarnExtra.spots),
  'Breast tenderness': YarnLook(YarnHue.pink, YarnEyes.sad, YarnMouth.flat),
  'Hot flashes': YarnLook(YarnHue.coral, YarnEyes.dot, YarnMouth.round, YarnExtra.flame),
  'Calm': YarnLook.calm,
  'Happy': YarnLook(YarnHue.honey, YarnEyes.dot, YarnMouth.open),
  'Energetic': YarnLook(YarnHue.honey, YarnEyes.dot, YarnMouth.open, YarnExtra.bolt),
  'Sensitive': YarnLook(YarnHue.pink, YarnEyes.sad, YarnMouth.smile, YarnExtra.tear),
  'Anxious': YarnLook(YarnHue.lilac, YarnEyes.dot, YarnMouth.wavy),
  'Irritable': YarnLook(YarnHue.coral, YarnEyes.angry, YarnMouth.flat),
  'Low mood': YarnLook(YarnHue.lilac, YarnEyes.closed, YarnMouth.frown, YarnExtra.tear),
};

const Color _faceInk = Color(0xFF3B1235);

(Color, Color, Color) _wool(YarnHue h) => switch (h) {
      YarnHue.pink => (const Color(0xFFFF6B93), const Color(0xFFD91A56), const Color(0xFFFF9DB8)),
      YarnHue.coral => (const Color(0xFFFF9A7B), const Color(0xFFDB5C38), const Color(0xFFFFBBA4)),
      YarnHue.lilac => (const Color(0xFFA78BFA), const Color(0xFF7855DB), const Color(0xFFC7B4FF)),
      YarnHue.honey => (const Color(0xFFFFC24B), const Color(0xFFD98E00), const Color(0xFFFFD67F)),
    };

/// Paints one ball of yarn of radius [r] at [center]. [roll] turns the strands but never the
/// face, so a rolling ball keeps looking at her. With [look] null it is wool only.
void paintYarn(Canvas canvas, Offset center, double r, {YarnLook? look, YarnHue hue = YarnHue.pink, double roll = 0, Color? middle}) {
  final (wool, strand, soft) = _wool(look?.hue ?? hue);
  final k = r / 25;
  canvas.save();
  canvas.translate(center.dx, center.dy);
  canvas.scale(k);
  canvas.drawCircle(Offset.zero, 25, Paint()..color = wool);
  final line = Paint()
    ..color = strand
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round;
  canvas.save();
  canvas.rotate(roll);
  canvas.drawPath(
    Path()
      ..moveTo(-20, -13)
      ..cubicTo(-6, -22, 8, -22, 20, -13)
      ..moveTo(-23, -4)
      ..cubicTo(-11, -15, 5, -18, 15, -20)
      ..moveTo(-22, 11)
      ..cubicTo(-6, 21, 8, 21, 20, 13)
      ..moveTo(-14, 20)
      ..cubicTo(-2, 24, 8, 23, 16, 18),
    line,
  );
  canvas.restore();
  if (look == null && middle == null) return canvas.restore();
  canvas.drawOval(Rect.fromCenter(center: const Offset(0, 1), width: middle == null ? 35 : 34, height: middle == null ? 23 : 28), Paint()..color = middle ?? soft);
  if (look != null) _face(canvas, look);
  canvas.restore();
}

void _face(Canvas canvas, YarnLook look) {
  final ink = Paint()
    ..color = _faceInk
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.5
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final dot = Paint()..color = _faceInk;
  for (final s in const [-1.0, 1.0]) {
    switch (look.eyes) {
      case YarnEyes.dot:
        canvas.drawCircle(Offset(7 * s, -2), 1.9, dot);
      case YarnEyes.closed:
        canvas.drawPath(Path()..moveTo(7 * s - 2.8, -2)..quadraticBezierTo(7 * s, 0.8, 7 * s + 2.8, -2), ink);
      case YarnEyes.flat:
        canvas.drawLine(Offset(7 * s - 2.6, -1), Offset(7 * s + 2.6, -1), ink);
      case YarnEyes.cross:
        canvas.drawPath(Path()..moveTo(10 * s, -4)..lineTo(6 * s, -1.2)..lineTo(10 * s, 1.2), ink);
      case YarnEyes.sad:
        canvas.drawLine(Offset(9 * s, -1.2), Offset(5 * s, -2.8), ink);
      case YarnEyes.angry:
        canvas.drawLine(Offset(11 * s, -6), Offset(5 * s, -3.4), ink);
        canvas.drawCircle(Offset(7 * s, 0.6), 1.7, dot);
    }
  }
  switch (look.mouth) {
    case YarnMouth.smile:
      canvas.drawPath(Path()..moveTo(-3.2, 5)..quadraticBezierTo(0, 7.8, 3.2, 5), ink);
    case YarnMouth.open:
      canvas.drawPath(
          Path()
            ..moveTo(-5.5, 4)
            ..quadraticBezierTo(0, 12, 5.5, 4)
            ..close(),
          dot);
    case YarnMouth.flat:
      canvas.drawLine(const Offset(-3.6, 6.5), const Offset(3.6, 6.5), ink);
    case YarnMouth.frown:
      canvas.drawPath(Path()..moveTo(-3.4, 7.6)..quadraticBezierTo(0, 4.4, 3.4, 7.6), ink);
    case YarnMouth.wavy:
      canvas.drawPath(
          Path()
            ..moveTo(-5, 6.5)
            ..quadraticBezierTo(-3.75, 4.5, -2.5, 6.5)
            ..quadraticBezierTo(-1.25, 8.5, 0, 6.5)
            ..quadraticBezierTo(1.25, 4.5, 2.5, 6.5)
            ..quadraticBezierTo(3.75, 8.5, 5, 6.5),
          ink);
    case YarnMouth.round:
      canvas.drawCircle(const Offset(0, 6), 2.1, ink);
  }
  void badge(Path p, Color c) {
    canvas.drawPath(
        p,
        Paint()
          ..color = const Color(0xFFFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round);
    canvas.drawPath(p, Paint()..color = c);
  }

  switch (look.extra) {
    case YarnExtra.none:
      break;
    case YarnExtra.bolt:
      badge(Path()..addPolygon(const [Offset(20, -27), Offset(12, -15), Offset(18, -15), Offset(15, -6), Offset(27, -19), Offset(20, -19)], true), const Color(0xFFE11D5B));
    case YarnExtra.bandage:
      canvas.save();
      canvas.translate(-13, -16);
      canvas.rotate(0.6);
      badge(Path()..addRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 22, height: 9), const Radius.circular(4))), const Color(0xFFFFE0C2));
      canvas.restore();
    case YarnExtra.moon:
      final full = Path()..addOval(Rect.fromCircle(center: const Offset(19, -19), radius: 8));
      final bite = Path()..addOval(Rect.fromCircle(center: const Offset(23, -22.5), radius: 7));
      badge(Path.combine(PathOperation.difference, full, bite), const Color(0xFFFFC24B));
    case YarnExtra.tear:
      badge(
          Path()
            ..moveTo(13, 3)
            ..quadraticBezierTo(18, 9.5, 18, 12.5)
            ..arcToPoint(const Offset(8, 12.5), radius: const Radius.circular(5))
            ..quadraticBezierTo(8, 9.5, 13, 3)
            ..close(),
          const Color(0xFF5FB4F2));
    case YarnExtra.flame:
      badge(
          Path()
            ..moveTo(19, -29)
            ..quadraticBezierTo(27, -20, 26, -14)
            ..arcToPoint(const Offset(12, -14), radius: const Radius.circular(7))
            ..quadraticBezierTo(13, -19, 17, -21)
            ..quadraticBezierTo(17, -25, 19, -29)
            ..close(),
          const Color(0xFFFF7A3D));
    case YarnExtra.spots:
      for (final o in const [Offset(-12, 3.5), Offset(11, 5.5), Offset(1.5, -7)]) {
        canvas.drawCircle(o, 1.6, Paint()..color = const Color(0xFFD91A56));
      }
  }
}

/// A yarn friend at a fixed [size]. Decorative: its label carries the meaning.
class YarnFace extends StatelessWidget {
  const YarnFace(this.look, {super.key, this.size = 54});
  final YarnLook look;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(child: CustomPaint(size: Size.square(size), painter: _YarnFacePainter(look)));
}

class _YarnFacePainter extends CustomPainter {
  const _YarnFacePainter(this.look);
  final YarnLook look;

  @override
  void paint(Canvas canvas, Size size) => paintYarn(canvas, size.center(Offset.zero), size.shortestSide * 0.44, look: look);

  @override
  bool shouldRepaint(_YarnFacePainter old) => old.look != look;
}

/// Flow as liquid in a round glass: the fuller it is, the heavier the flow.
class FlowGlass extends StatelessWidget {
  const FlowGlass(this.level, {super.key, this.size = 54});

  /// 0 (empty) to 1 (full).
  final double level;
  final double size;

  @override
  Widget build(BuildContext context) =>
      ExcludeSemantics(child: CustomPaint(size: Size.square(size), painter: _FlowGlassPainter(level, context.laine)));
}

class _FlowGlassPainter extends CustomPainter {
  const _FlowGlassPainter(this.level, this.c);
  final double level;
  final LaineColors c;

  @override
  void paint(Canvas canvas, Size size) {
    final m = size.center(Offset.zero);
    final r = size.shortestSide * 0.46;
    canvas.drawCircle(m, r, Paint()..color = c.roseTint);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: m, radius: r)));
    final y = m.dy + r - 2 * r * level;
    canvas.drawPath(
      Path()
        ..moveTo(m.dx - r, y + 2)
        ..quadraticBezierTo(m.dx - r / 2, y + 7, m.dx, y + 1)
        ..quadraticBezierTo(m.dx + r / 2, y - 5, m.dx + r, y)
        ..lineTo(m.dx + r, m.dy + r)
        ..lineTo(m.dx - r, m.dy + r)
        ..close(),
      Paint()..color = c.roseSolid,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlowGlassPainter old) => old.level != level || old.c != c;
}

/// How full the glass is for each flow tile.
const Map<String, double> flowLevels = {'flow:spotting': 0.18, 'flow:light': 0.4, 'flow:medium': 0.64, 'flow:heavy': 0.88};

/// Three slow, shallow waves across [w], used by the dial. [t] is the phase in turns.
Path wavePath(double w, double h, double y, double amp, double t) {
  final p = Path()..moveTo(0, h);
  for (var x = 0.0; x <= w; x += 6) {
    p.lineTo(x, y + math.sin((x / w * 1.25 + t) * 2 * math.pi) * amp);
  }
  return p
    ..lineTo(w, y + math.sin((1.25 + t) * 2 * math.pi) * amp)
    ..lineTo(w, h)
    ..close();
}
