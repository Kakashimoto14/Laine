import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'bot_state.dart';

/// Draws Laine on a 120-unit grid: a little robot whose head is a ball of yarn (Laine is French
/// for wool), with a dark visor and glowing digital eyes and mouth, two knitting needles as
/// antennas, a small white body and a loose thread. She waves an arm when she
/// greets or hops. Rendering only: it reads a pose and never decides an expression. Gradients and shapes only, no
/// blur. Below 44 px it drops the arms and fine lines so the face stays readable.
class LaineBotPainter extends CustomPainter {
  LaineBotPainter(this.pose, {this.dusk = false, this.showThink = false}) : super(repaint: pose);

  /// The live pose (22 values), updated by the widget's ticker without rebuilding.
  final ValueListenable<List<double>> pose;
  final bool dusk;
  final bool showThink;

  static const cream = Color(0xFFFFFFFF);
  static const creamMid = Color(0xFFFFF1F5);
  static const creamLow = Color(0xFFF6CFDB);
  static const rosewood = Color(0xFFD91652);
  static const roseLight = Color(0xFFFF8FAE);
  static const roseDeep = Color(0xFF9E0F3C);
  static const visorTop = Color(0xFF3A2230);
  static const visorLow = Color(0xFF1F131A);
  static const glowPink = Color(0xFFFF9DBC);
  static const wool = Color(0xFFFF6B93);
  static const woolLow = Color(0xFFF04A7B);
  static const strand = Color(0xFFD01550);
  static const honey = Color(0xFFFFC24B);

  Size? _cached;
  late Paint _shell, _wool, _strand, _visor, _rim;

  void _prepare(Size size) {
    if (_cached == size) return;
    _cached = size;
    _shell = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [cream, creamMid, creamLow],
        stops: [0, 0.6, 1],
      ).createShader(const Rect.fromLTWH(20, 14, 80, 92));
    _wool = Paint()
      ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [wool, wool, woolLow], stops: [0, 0.55, 1])
          .createShader(const Rect.fromLTWH(22, 9, 76, 76));
    _strand = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = strand;
    _visor = Paint()
      ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [visorTop, visorLow])
          .createShader(const Rect.fromLTWH(29, 26, 62, 42));
    _rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = rosewood.withValues(alpha: dusk ? 0.35 : 0.22);
  }

  @override
  void paint(Canvas canvas, Size size) {
    _prepare(size);
    final p = BotPose.from(pose.value);
    final s = size.shortestSide / 120;
    final small = size.shortestSide < 44;
    canvas.save();
    canvas.scale(s);

    final lift = -p.float - p.hop;
    final shadowW = 19 - lift.abs() * 0.7;
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(60, 112), width: shadowW * 2, height: 5.5),
      Paint()..color = (dusk ? const Color(0xFF000000) : visorTop).withValues(alpha: dusk ? 0.4 : 0.12),
    );

    canvas.translate(0, lift);
    canvas.translate(60, 72);
    canvas.rotate(p.tilt);
    final lean = 1 + 0.025 * p.lean;
    canvas.scale(lean, lean);
    canvas.translate(-60, -72);

    // The loose end of her thread, curling on the floor beside her.
    if (!small) {
      canvas.drawPath(
        Path()
          ..moveTo(73, 98)
          ..cubicTo(88, 110, 96, 100, 90, 95)
          ..cubicTo(84, 91, 80, 101, 92, 105)
          ..quadraticBezierTo(101, 108, 107, 103),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..color = wool,
      );
    }

    // Body and chest light.
    final bh = 26 + p.breathe * 0.9;
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(45, 104 - bh, 30, bh), const Radius.circular(14));
    canvas.drawRRect(body, _shell);
    if (!small) canvas.drawRRect(body, _rim);
    // A heart for a chest light.
    final hy = 95.0;
    canvas.drawPath(
      Path()
        ..moveTo(60, hy + 4.4)
        ..cubicTo(53, hy, 54.6, hy - 5, 58, hy - 4.2)
        ..quadraticBezierTo(59.4, hy - 3.8, 60, hy - 2.2)
        ..quadraticBezierTo(60.6, hy - 3.8, 62, hy - 4.2)
        ..cubicTo(65.4, hy - 5, 67, hy, 60, hy + 4.4)
        ..close(),
      Paint()..color = rosewood.withValues(alpha: 0.55 + 0.45 * p.glow),
    );
    // Two crossed knitting needles as antennas; their tips light up while listening.
    for (final s in const [-1.0, 1.0]) {
      final tip = Offset(60 + 33 * s, 5), root = Offset(60 - 8 * s, 46);
      canvas.drawLine(
          root,
          tip,
          Paint()
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round
            ..color = honey);
      if (p.ears > 0.01) canvas.drawCircle(tip, 8, Paint()..color = glowPink.withValues(alpha: 0.5 * p.ears));
      canvas.drawCircle(tip, small ? 5.5 : 4.6, Paint()..color = honey);
    }

    // Head: a ball of yarn. The strands turn a little as she looks around.
    const headAt = Offset(60, 47);
    canvas.drawCircle(headAt, 38, _wool);
    canvas.save();
    canvas.translate(headAt.dx, headAt.dy);
    canvas.rotate(p.lookX * 0.12);
    canvas.drawPath(
      Path()
        ..moveTo(-29, -21)
        ..cubicTo(-10, -35, 12, -35, 29, -20)
        ..moveTo(-22, -28)
        ..cubicTo(-2, -38, 16, -33, 24, -27)
        ..moveTo(-30, 21)
        ..cubicTo(-10, 35, 12, 35, 29, 22)
        ..moveTo(-20, 30)
        ..cubicTo(-4, 38, 14, 37, 23, 28)
        ..moveTo(-36, -8)
        ..quadraticBezierTo(-39, 4, -34, 14)
        ..moveTo(36, -8)
        ..quadraticBezierTo(39, 4, 34, 14),
      _strand,
    );
    canvas.restore();
    // Arms, in front of the head so a raised one is seen.
    if (!small) {
      for (final (x, a) in [(40.0, 0.28), (80.0, -0.28)]) {
        canvas.save();
        canvas.translate(x, 83);
        // The arm on the right goes up to wave; the other just lifts a little.
        final up = (p.hop / 3).clamp(0.0, 1.0);
        canvas.rotate(a + (x > 60 ? -1.75 * up : 0.4 * up));
        final arm = RRect.fromRectAndRadius(Rect.fromLTWH(-4, 0, 8, 15 + (x > 60 ? 7 * up : 0)), const Radius.circular(4));
        canvas.drawRRect(arm, _shell);
        canvas.drawRRect(arm, _rim);
        canvas.restore();
      }
    }

    final visor = RRect.fromRectAndRadius(const Rect.fromLTWH(29, 26, 62, 42), const Radius.circular(18));
    canvas.drawRRect(visor, _visor);
    if (!small) {
      canvas.drawPath(
        Path()
          ..moveTo(37, 33)
          ..quadraticBezierTo(48, 28.5, 63, 29.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round
          ..color = const Color(0x33FFFFFF),
      );
    }

    canvas.save();
    canvas.clipRRect(visor);
    final glow = glowPink.withValues(alpha: 0.72 + 0.28 * p.glow);
    final dx = p.lookX * 3.2, dy = p.lookY * 2.4;
    final stroke = small ? 3.4 : 2.6;

    // Blush under the eyes (happy, caring).
    if (p.blush > 0.02) {
      final b = Paint()..color = roseLight.withValues(alpha: 0.32 * p.blush);
      canvas.drawOval(Rect.fromCenter(center: Offset(39 + dx * 0.5, 57), width: 9, height: 4.5), b);
      canvas.drawOval(Rect.fromCenter(center: Offset(81 + dx * 0.5, 57), width: 9, height: 4.5), b);
    }

    for (final (i, cx) in [(0, 47.0), (1, 73.0)]) {
      final scale = p.eyeScale * (1 + (i == 1 ? p.eyeAsym : -p.eyeAsym * 0.4));
      final c = Offset(cx + dx, 46 + dy);
      final w = 9 * scale;
      // Soft glow: a radial wash, no blur filter.
      canvas.drawCircle(
        c,
        10 * scale,
        Paint()
          ..shader = RadialGradient(colors: [glowPink.withValues(alpha: 0.5 * p.glow * (1 - p.sleep)), glowPink.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: 10 * scale)),
      );
      final arcs = math.max(p.happy, p.sleep);
      final h = math.max(1.4, 10.5 * scale * p.eyeOpen * (1 - 0.55 * p.happy));
      final solid = (1 - arcs).clamp(0.0, 1.0);
      if (solid > 0.02 && p.eyeOpen > 0.02) {
        final eye = RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w, height: h), Radius.circular(math.min(w, h) / 2));
        canvas.drawRRect(eye, Paint()..color = glow.withValues(alpha: glow.a * solid));
        // Caring: a soft upper lid blended with the visor shader so no flat seam shows.
        if (p.soft > 0.02) {
          canvas.drawRect(
            Rect.fromLTRB(c.dx - w, c.dy - h, c.dx + w, c.dy - h * (0.5 - 0.25 * p.soft)),
            Paint()
              ..shader = _visor.shader
              ..color = Color.fromRGBO(255, 255, 255, p.soft * 0.92),
          );
        }
        if (!small) canvas.drawCircle(c + Offset(w * 0.18, -h * 0.2), 1.1, Paint()..color = const Color(0xCCFFFFFF));
      }
      final arc = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      if (p.happy > 0.02) {
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - 4.6, c.dy + 2)
            ..quadraticBezierTo(c.dx, c.dy - 4.6, c.dx + 4.6, c.dy + 2),
          arc..color = glow.withValues(alpha: glow.a * p.happy),
        );
      }
      if (p.sleep > 0.02) {
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - 4.6, c.dy)
            ..quadraticBezierTo(c.dx, c.dy + 3.6, c.dx + 4.6, c.dy),
          arc..color = glow.withValues(alpha: 0.8 * p.sleep),
        );
      }
      if (p.sad > 0.02) {
        // Concern: a slanted lid with the inner corner raised, using the visor shader.
        final inner = i == 0;
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - 6, c.dy - 6 + (inner ? -1 : 2.6) * p.sad)
            ..lineTo(c.dx + 6, c.dy - 6 + (inner ? 2.6 : -1) * p.sad)
            ..lineTo(c.dx + 6, c.dy - 10)
            ..lineTo(c.dx - 6, c.dy - 10)
            ..close(),
          Paint()
            ..shader = _visor.shader
            ..color = Color.fromRGBO(255, 255, 255, p.sad),
        );
      }
    }

    // Digital mouth: a smile line that opens with speech into a rounded shape; o/u make it
    // round and narrow, e/i make it wide and flat.
    final m = Offset(60 + dx * 0.4, 59.5 + dy * 0.3);
    if (p.think >= 0.5 || (showThink && p.think > 0)) {
      final phase = p.think >= 1.0 ? (p.think - 1.0) : p.think;
      final activeDot = (phase * 3).floor() % 3;
      for (var k = 0; k < 3; k++) {
        canvas.drawCircle(Offset(54 + k * 6.0, 60), 1.7, Paint()..color = glow.withValues(alpha: activeDot == k ? 0.95 : 0.32));
      }
    } else if (p.mouth > 0.04) {
      final w = 9.5 - 4 * p.round + 4 * p.wide + 1.5 * p.mouth;
      final h = 1.8 + (6.5 - 3 * p.wide) * p.mouth;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: m.translate(0, h / 2 - 1), width: w, height: h), Radius.circular(math.min(w, h) / 2)),
        Paint()..color = glow,
      );
    } else {
      final curve = 3.2 * p.smile;
      canvas.drawPath(
        Path()
          ..moveTo(m.dx - 5, m.dy)
          ..quadraticBezierTo(m.dx, m.dy + curve, m.dx + 5, m.dy),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke * 0.92
          ..strokeCap = StrokeCap.round
          ..color = glow,
      );
    }
    canvas.restore();

    // Sleeping: two small static "z" strokes beside the head, with >=6:1 contrast in Dawn & Dusk.
    if (p.sleep > 0.5 && !small) {
      final zp = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = (dusk ? roseLight : roseDeep).withValues(alpha: (dusk ? 0.92 : 0.88) * p.sleep);
      void z(double x, double y, double w) => canvas.drawPath(
          Path()
            ..moveTo(x, y)
            ..lineTo(x + w, y)
            ..lineTo(x, y + w)
            ..lineTo(x + w, y + w),
          zp);
      z(100, 14, 8);
      z(110, 4, 6);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LaineBotPainter old) => old.dusk != dusk || old.pose != pose || old.showThink != showThink;
}
