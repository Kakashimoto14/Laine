import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/laine_theme.dart';

/// How the companion looks at the person.
enum CompanionMood { calm, happy, caring, curious }

/// Laine's companion: a pearl moon-sprite under a Silk Rosewood crescent hood, with a
/// champagne silk scarf. Layered vector artwork (no video, no stick figures). It fades
/// and settles in once (about 360 ms, none under reduced motion) and then stays still:
/// no idle loops.
class LaineCompanion extends StatelessWidget {
  const LaineCompanion({super.key, this.mood = CompanionMood.calm, this.size = 96});
  final CompanionMood mood;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dusk = context.laine.bg == LaineColors.dusk.bg;
    final art = CustomPaint(
      key: ValueKey('companion-${mood.name}'),
      size: Size.square(size),
      painter: CompanionPainter(mood: mood, dusk: dusk),
    );
    final reduce = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: reduce
            ? art
            : TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 360),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => Opacity(
                  opacity: t,
                  child: Transform.scale(scale: 0.92 + 0.08 * t, child: child),
                ),
                child: art,
              ),
      ),
    );
  }
}

class CompanionPainter extends CustomPainter {
  const CompanionPainter({required this.mood, this.dusk = false});
  final CompanionMood mood;
  final bool dusk;

  static const _ink = Color(0xFF3A2530);
  static const _blush = Color(0xFFE98AA0);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 100;
    canvas.save();
    canvas.scale(s);

    // Soft glow (a finite, static radial wash).
    canvas.drawCircle(
      const Offset(50, 56),
      44,
      Paint()
        ..shader = RadialGradient(colors: [
          (dusk ? const Color(0xFFE98AA0) : const Color(0xFFF3B9C6)).withValues(alpha: dusk ? 0.22 : 0.5),
          const Color(0x00F3B9C6),
        ]).createShader(Rect.fromCircle(center: const Offset(50, 56), radius: 44)),
    );

    // Pearl body.
    const body = Offset(50, 58);
    canvas.drawCircle(
      body,
      29,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.24, -0.36),
          radius: 0.8,
          colors: [Color(0xFFFFFBF8), Color(0xFFF9E4E0), Color(0xFFEFCBCB)],
          stops: [0, 0.7, 1],
        ).createShader(Rect.fromCircle(center: body, radius: 29)),
    );

    // Rosewood crescent hood.
    final hood = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: const Offset(48, 53), radius: 33)),
      Path()..addOval(Rect.fromCircle(center: const Offset(57, 60), radius: 31)),
    );
    canvas.drawPath(
      hood,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE98AA0), Color(0xFFA63A56)],
        ).createShader(const Rect.fromLTWH(15, 20, 66, 66)),
    );

    // Cheeks.
    final cheek = Paint()..color = _blush.withValues(alpha: 0.45);
    canvas.drawOval(Rect.fromCenter(center: const Offset(36, 66), width: 9, height: 5.6), cheek);
    canvas.drawOval(Rect.fromCenter(center: const Offset(66, 66), width: 9, height: 5.6), cheek);

    final line = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final fill = Paint()..color = _ink;
    final shine = Paint()..color = const Color(0xFFFFFFFF);

    void openEye(Offset c, {double h = 4.2}) {
      canvas.drawOval(Rect.fromCenter(center: c, width: 6.4, height: h * 2), fill);
      canvas.drawCircle(c + const Offset(1.2, -1.6), 1.2, shine);
    }

    void smileEye(Offset c) => canvas.drawPath(
          Path()
            ..moveTo(c.dx - 3.4, c.dy + 1.2)
            ..quadraticBezierTo(c.dx, c.dy - 3.4, c.dx + 3.4, c.dy + 1.2),
          line,
        );

    switch (mood) {
      case CompanionMood.calm:
        openEye(const Offset(42, 58));
        openEye(const Offset(60, 58));
        canvas.drawPath(Path()
          ..moveTo(46.5, 66.5)
          ..quadraticBezierTo(51, 70.5, 55.5, 66.5), line);
      case CompanionMood.happy:
        smileEye(const Offset(42, 58));
        smileEye(const Offset(60, 58));
        canvas.drawPath(
          Path()
            ..moveTo(45.5, 65.5)
            ..quadraticBezierTo(51, 72.5, 56.5, 65.5)
            ..close(),
          fill,
        );
      case CompanionMood.caring:
        openEye(const Offset(42, 59), h: 3.6);
        openEye(const Offset(60, 59), h: 3.6);
        // Soft, slightly raised inner brows: gentle concern.
        canvas.drawLine(const Offset(38.5, 51.5), const Offset(44.5, 50.2), line..strokeWidth = 1.6);
        canvas.drawLine(const Offset(57.5, 50.2), const Offset(63.5, 51.5), line);
        line.strokeWidth = 2;
        canvas.drawPath(Path()
          ..moveTo(47.5, 67.5)
          ..quadraticBezierTo(51, 69.5, 54.5, 67.5), line);
      case CompanionMood.curious:
        openEye(const Offset(42, 58));
        smileEye(const Offset(60, 58.5));
        canvas.drawCircle(const Offset(51, 67.5), 2.2, fill);
    }

    // Champagne silk scarf.
    final scarf = Path()
      ..moveTo(26, 79)
      ..cubicTo(34, 72, 42, 82, 52, 76)
      ..cubicTo(59, 72, 66, 71, 75, 73)
      ..cubicTo(67, 75, 61, 78, 54, 82)
      ..cubicTo(43, 88, 35, 78, 26, 79)
      ..close();
    canvas.drawPath(
      scarf,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [Color(0xFFF5E3C3), Color(0xFFC99556)],
        ).createShader(const Rect.fromLTWH(26, 70, 50, 18)),
    );

    // A small static champagne sparkle.
    final star = Path();
    for (var i = 0; i < 8; i++) {
      final r = i.isEven ? 6.0 : 1.6;
      final a = -math.pi / 2 + i * math.pi / 4;
      final p = const Offset(78, 28) + Offset(math.cos(a), math.sin(a)) * r;
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(star..close(), Paint()..color = const Color(0xFFD9AE6E));
    canvas.restore();
  }

  @override
  bool shouldRepaint(CompanionPainter old) => old.mood != mood || old.dusk != dusk;
}
