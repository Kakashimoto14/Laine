import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/visuals.dart';
import '../theme/laine_theme.dart';
import 'widgets.dart';

// Both visualizers are pure CustomPainter. They animate ONLY after Play (one bounded
// AnimationController run that stops at the end) or while the slider is dragged.
// With reduced motion, Play is hidden and the slider moves the picture directly.

Future<void> showCycleVisualizer(BuildContext context, {required int day, required int length, CycleVisualMode mode = CycleVisualMode.cycle}) =>
    showLaineSheet<void>(
      context,
      title: 'See your cycle',
      builder: (_) => CycleVisualizer(initialDay: day, length: length, mode: mode),
    );

Future<void> showBabyVisualizer(BuildContext context, {required int week}) => showLaineSheet<void>(
      context,
      title: 'How baby looks now',
      builder: (_) => BabyVisualizer(initialWeek: week),
    );

/// Shared Play / scrub logic: a finite controller from the current position to the end.
mixin _Timeline<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  late final AnimationController timeline = AnimationController(vsync: this);
  double get minValue;
  double get maxValue;
  Duration get fullRun;
  double value = 0;
  int _lastTick = -1;

  bool get playing => timeline.isAnimating;

  void initTimeline(double start) {
    value = start;
    timeline.addListener(() {
      setState(() => value = minValue + (maxValue - minValue) * timeline.value);
      _tick();
    });
    timeline.addStatusListener((s) {
      if (s == AnimationStatus.completed || s == AnimationStatus.dismissed) setState(() {});
    });
  }

  void _tick() {
    final whole = value.floor();
    if (whole != _lastTick) {
      _lastTick = whole;
      if (!playing) HapticFeedback.selectionClick();
    }
  }

  void play() {
    if (playing) {
      timeline.stop();
      setState(() {});
      return;
    }
    final from = value >= maxValue - 0.01 ? minValue : value;
    final start = (from - minValue) / (maxValue - minValue);
    timeline.value = start;
    // Bounded run to the end; it stops by itself.
    timeline.animateTo(1, duration: fullRun * (1 - start), curve: Curves.linear);
    setState(() {});
  }

  void scrub(double v) {
    timeline.stop();
    setState(() => value = v);
    _tick();
  }

  @override
  void dispose() {
    timeline.dispose();
    super.dispose();
  }
}

class CycleVisualizer extends StatefulWidget {
  const CycleVisualizer({super.key, required this.initialDay, required this.length, this.mode = CycleVisualMode.cycle});
  final int initialDay;
  final int length;
  final CycleVisualMode mode;

  @override
  State<CycleVisualizer> createState() => _CycleVisualizerState();
}

class _CycleVisualizerState extends State<CycleVisualizer> with SingleTickerProviderStateMixin<CycleVisualizer>, _Timeline<CycleVisualizer> {
  @override
  double get minValue => 1;
  @override
  double get maxValue => widget.length.toDouble();
  @override
  Duration get fullRun => const Duration(seconds: 7);

  @override
  void initState() {
    super.initState();
    initTimeline(widget.initialDay.clamp(1, widget.length).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final day = value.round().clamp(1, widget.length);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AspectRatio(
        aspectRatio: 1.35,
        child: CustomPaint(
          key: const ValueKey('cycle-canvas'),
          painter: CycleVisualPainter(day: value, length: widget.length, mode: widget.mode, colors: c),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        _Legend(color: c.rose, label: 'Estrogen'),
        const SizedBox(width: 16),
        _Legend(color: c.peach, label: 'Progesterone'),
      ]),
      const SizedBox(height: 8),
      Semantics(
        liveRegion: true,
        child: Text(cycleCaption(day, widget.length, mode: widget.mode),
            key: const ValueKey('cycle-caption'), style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
      ),
      Row(children: [
        if (!reduce)
          IconButton(
            key: const ValueKey('cycle-play'),
            tooltip: playing ? 'Pause' : 'Play',
            onPressed: play,
            icon: Icon(playing ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 40, color: c.rose),
          ),
        Expanded(
          child: Slider(
            key: const ValueKey('cycle-slider'),
            value: value.clamp(minValue, maxValue),
            min: minValue,
            max: maxValue,
            activeColor: c.rose,
            inactiveColor: c.track,
            semanticFormatterCallback: (v) => 'Day ${v.round()}',
            onChanged: scrub,
          ),
        ),
      ]),
      Text('Educational guide only · simplified, not your lab values', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: c.mute)),
    ]);
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 14, height: 4, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 13, color: context.laine.mute)),
      ]);
}

/// Three synced layers: lining (top), follicle and egg (middle), hormone curves (bottom).
class CycleVisualPainter extends CustomPainter {
  const CycleVisualPainter({required this.day, required this.length, required this.mode, required this.colors});
  final double day;
  final int length;
  final CycleVisualMode mode;
  final LaineColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final w = size.width, h = size.height;
    final pill = mode == CycleVisualMode.pill;

    // ---- Uterus and lining (top 45%) ----
    final ut = Rect.fromLTWH(w * 0.08, h * 0.04, w * 0.5, h * 0.4);
    final body = Path()
      ..moveTo(ut.left, ut.top + ut.height * 0.1)
      ..quadraticBezierTo(ut.center.dx, ut.top - ut.height * 0.12, ut.right, ut.top + ut.height * 0.1)
      ..quadraticBezierTo(ut.right - ut.width * 0.04, ut.bottom * 0.8, ut.center.dx + ut.width * 0.1, ut.bottom)
      ..lineTo(ut.center.dx - ut.width * 0.1, ut.bottom)
      ..quadraticBezierTo(ut.left + ut.width * 0.04, ut.bottom * 0.8, ut.left, ut.top + ut.height * 0.1)
      ..close();
    canvas.drawPath(body, Paint()..color = c.roseTint);
    canvas.drawPath(
        body,
        Paint()
          ..color = c.rose.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    final lining = pill ? 0.35 + 0.1 * math.sin(day / length * math.pi) : liningAt(day, length);
    final cavity = Path()
      ..moveTo(ut.left + ut.width * 0.22, ut.top + ut.height * 0.22)
      ..quadraticBezierTo(ut.center.dx, ut.top + ut.height * 0.12, ut.right - ut.width * 0.22, ut.top + ut.height * 0.22)
      ..lineTo(ut.center.dx, ut.bottom - ut.height * 0.12)
      ..close();
    canvas.drawPath(
        cavity,
        Paint()
          ..color = c.rose.withValues(alpha: 0.25 + 0.6 * lining)
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 3 + 11 * lining);
    final shedding = pill ? day <= 4 : day <= 5;
    if (shedding) {
      final drip = Paint()..color = c.rose;
      for (var i = 0; i < 3; i++) {
        final t = ((day * 1.7 + i * 0.33) % 1);
        canvas.drawCircle(Offset(ut.center.dx + (i - 1) * 6, ut.bottom + 4 + t * h * 0.05), 3, drip);
      }
    }

    // ---- Ovary, follicle and egg (top right) ----
    final ov = Offset(w * 0.8, h * 0.2);
    final ovR = math.min(w, h) * 0.11;
    canvas.drawOval(Rect.fromCenter(center: ov, width: ovR * 2.2, height: ovR * 1.6), Paint()..color = c.peachTint);
    canvas.drawOval(
        Rect.fromCenter(center: ov, width: ovR * 2.2, height: ovR * 1.6),
        Paint()
          ..color = c.peach.withValues(alpha: 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
    final f = pill ? 0.15 : follicleAt(day, length);
    if (f > 0) {
      final r = ovR * (0.2 + 0.55 * f);
      canvas.drawCircle(
          ov,
          r * 1.8,
          Paint()
            ..shader = RadialGradient(colors: [c.peach.withValues(alpha: 0.45), c.peach.withValues(alpha: 0)])
                .createShader(Rect.fromCircle(center: ov, radius: r * 1.8)));
      canvas.drawCircle(ov, r, Paint()..color = c.peach);
    }
    if (!pill && eggReleasedAt(day, length)) {
      final ovDay = ovulationDayFor(length).toDouble();
      final t = ((day - (ovDay - 0.4)) / 2).clamp(0.0, 1.0);
      final egg = Offset.lerp(ov + Offset(-ovR, 0), Offset(ut.right - 4, ut.top + ut.height * 0.18), t)!;
      canvas.drawCircle(egg, 5, Paint()..color = c.rose);
      canvas.drawCircle(
          egg,
          8,
          Paint()
            ..color = c.rose.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
    }
    // Fallopian tube.
    final tube = Path()
      ..moveTo(ut.right - 2, ut.top + ut.height * 0.14)
      ..quadraticBezierTo(w * 0.7, h * 0.02, ov.dx - ovR * 1.1, ov.dy);
    canvas.drawPath(
        tube,
        Paint()
          ..color = c.rose.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);

    // ---- Hormone curves (bottom 45%) ----
    final chart = Rect.fromLTWH(w * 0.04, h * 0.52, w * 0.92, h * 0.44);
    canvas.drawLine(chart.bottomLeft, chart.bottomRight, Paint()..color = c.line..strokeWidth = 1);
    Path curve(double Function(double) f) {
      final p = Path();
      for (var i = 0; i <= 80; i++) {
        final d = 1 + (length - 1) * i / 80;
        final y = chart.bottom - chart.height * 0.9 * f(d);
        final x = chart.left + chart.width * (d - 1) / (length - 1);
        i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
      }
      return p;
    }

    double est(double d) => pill ? 0.32 : estrogenAt(d, length);
    double prog(double d) => pill ? 0.36 : progesteroneAt(d, length);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(curve(est), stroke..color = c.rose);
    canvas.drawPath(curve(prog), stroke..color = c.peach);
    final x = chart.left + chart.width * ((day - 1) / (length - 1)).clamp(0.0, 1.0);
    canvas.drawLine(Offset(x, chart.top), Offset(x, chart.bottom), Paint()..color = c.ink.withValues(alpha: 0.5)..strokeWidth = 1.5);
    canvas.drawCircle(Offset(x, chart.bottom - chart.height * 0.9 * est(day)), 5, Paint()..color = c.rose);
    canvas.drawCircle(Offset(x, chart.bottom - chart.height * 0.9 * prog(day)), 5, Paint()..color = c.peach);
  }

  @override
  bool shouldRepaint(CycleVisualPainter old) =>
      old.day != day || old.length != length || old.mode != mode || old.colors != colors;
}

class BabyVisualizer extends StatefulWidget {
  const BabyVisualizer({super.key, required this.initialWeek});
  final int initialWeek;

  @override
  State<BabyVisualizer> createState() => _BabyVisualizerState();
}

class _BabyVisualizerState extends State<BabyVisualizer> with SingleTickerProviderStateMixin<BabyVisualizer>, _Timeline<BabyVisualizer> {
  @override
  double get minValue => 4;
  @override
  double get maxValue => 40;
  @override
  Duration get fullRun => const Duration(seconds: 8);

  @override
  void initState() {
    super.initState();
    initTimeline(widget.initialWeek.clamp(4, 40).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final week = value.round().clamp(4, 40);
    final f = fetalWeek(week);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Week $week · Size of ${f.article} ${f.fruit}',
          key: const ValueKey('baby-title'), textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.ink)),
      Text('${f.lengthLabel} · ${f.weightLabel}', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c.mute)),
      const SizedBox(height: 8),
      AspectRatio(
        aspectRatio: 1.2,
        child: CustomPaint(key: const ValueKey('baby-canvas'), painter: BabyVisualPainter(week: value, colors: c)),
      ),
      Row(children: [
        if (!reduce)
          IconButton(
            key: const ValueKey('baby-play'),
            tooltip: playing ? 'Pause' : 'Play growth',
            onPressed: play,
            icon: Icon(playing ? Icons.pause_circle_filled : Icons.play_circle_fill, size: 40, color: c.mauve),
          ),
        Expanded(
          child: Slider(
            key: const ValueKey('baby-slider'),
            value: value.clamp(minValue, maxValue),
            min: minValue,
            max: maxValue,
            activeColor: c.mauve,
            inactiveColor: c.track,
            semanticFormatterCallback: (v) => 'Week ${v.round()}',
            onChanged: scrub,
          ),
        ),
      ]),
      _Bullet(title: 'Growing this week', text: f.growing),
      _Bullet(title: 'What you might feel', text: f.feel),
      const SizedBox(height: 6),
      Text('Educational guide only · sizes are averages', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: c.mute)),
    ]);
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.title, required this.text});
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: '$title: ', style: TextStyle(fontWeight: FontWeight.w700, color: c.ink)),
          TextSpan(text: text, style: TextStyle(color: c.ink)),
        ]),
        style: const TextStyle(fontSize: 15, height: 1.45),
      ),
    );
  }
}

/// A gentle, stylized silhouette inside a soft womb glow, morphing smoothly by week.
class BabyVisualPainter extends CustomPainter {
  const BabyVisualPainter({required this.week, required this.colors});
  final double week;
  final LaineColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final center = size.center(Offset.zero);
    final r = math.min(size.width, size.height) * 0.46;
    canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(colors: [c.peachTint, c.roseTint, c.roseTint.withValues(alpha: 0)], stops: const [0, 0.7, 1])
              .createShader(Rect.fromCircle(center: center, radius: r)));

    final s = fetalShapeAt(week);
    final len = r * 1.6 * s.size; // body length (head to rump)
    final headR = len * s.headRatio * 0.5;
    final fill = Paint()..color = Color.lerp(c.peach, c.mauve, 0.25)!.withValues(alpha: 0.9);
    final limb = Paint()
      ..color = fill.color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Body: a curled bean (C-shape) whose curl relaxes with age.
    final curl = s.curl;
    final top = center + Offset(len * 0.05, -len * 0.32);
    final bottom = center + Offset(len * 0.08, len * 0.38);
    final back = center + Offset(len * (0.42 * curl), 0);
    final front = center + Offset(-len * (0.05 + 0.1 * (1 - curl)), len * 0.05);
    final thickness = len * (0.22 + 0.06 * (1 - curl));
    final body = Path()
      ..moveTo(top.dx, top.dy)
      ..quadraticBezierTo(back.dx + thickness * 0.4, back.dy, bottom.dx, bottom.dy)
      ..quadraticBezierTo(front.dx - thickness * 0.2, front.dy + thickness * 0.3, front.dx + thickness * 0.4, front.dy - thickness * 0.2)
      ..quadraticBezierTo(back.dx - thickness, back.dy - thickness * 0.4, top.dx, top.dy)
      ..close();
    canvas.drawPath(body, fill);

    // Head, tilted toward the chest.
    final head = top + Offset(-headR * 0.55, -headR * 0.35);
    canvas.drawCircle(head, headR, fill);

    // Limbs grow from buds (week 7) to fully formed (week 16).
    if (s.limbs > 0) {
      limb.strokeWidth = math.max(2, len * 0.06);
      final arm0 = top + Offset(-len * 0.02, len * 0.18);
      canvas.drawLine(arm0, arm0 + Offset(-len * 0.22 * s.limbs, len * 0.1 * s.limbs), limb);
      final leg0 = bottom + Offset(-len * 0.06, -len * 0.08);
      final knee = leg0 + Offset(-len * 0.24 * s.limbs, -len * 0.12 * s.limbs);
      canvas.drawLine(leg0, knee, limb);
      canvas.drawLine(knee, knee + Offset(len * 0.04 * s.limbs, len * 0.16 * s.limbs), limb);
    }
    // Umbilical cord to the womb wall.
    final cord = Path()
      ..moveTo(front.dx + thickness * 0.3, front.dy)
      ..quadraticBezierTo(center.dx - r * 0.3, center.dy + r * 0.5, center.dx - r * 0.55, center.dy + r * 0.62);
    canvas.drawPath(
        cord,
        Paint()
          ..color = c.rose.withValues(alpha: 0.4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, len * 0.025));
  }

  @override
  bool shouldRepaint(BabyVisualPainter old) => old.week != week || old.colors != colors;
}

/// Compact, static preview of today's cycle position (no animation).
class CyclePreview extends StatelessWidget {
  const CyclePreview({super.key, required this.day, required this.length, this.mode = CycleVisualMode.cycle});
  final int day;
  final int length;
  final CycleVisualMode mode;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 120,
        child: CustomPaint(painter: CycleVisualPainter(day: day.toDouble(), length: length, mode: mode, colors: context.laine)),
      );
}
