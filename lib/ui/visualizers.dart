import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/visuals.dart';
import '../theme/laine_theme.dart';
import 'visuals/anatomical_scrubber.dart';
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
/// Publishes frame updates through [position] so playing animates only listening widgets
/// without calling [setState] on the entire sheet 60 times a second.
mixin _Timeline<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  late final AnimationController timeline = AnimationController(vsync: this);
  late final ValueNotifier<double> position = ValueNotifier<double>(0);
  double get minValue;
  double get maxValue;
  Duration get fullRun;
  int _lastTick = -1;

  double get value => position.value;
  bool get playing => timeline.isAnimating;

  void initTimeline(double start) {
    position.value = start;
    timeline.addListener(() {
      position.value = minValue + (maxValue - minValue) * timeline.value;
      _tick();
    });
    timeline.addStatusListener((s) {
      if (s == AnimationStatus.completed || s == AnimationStatus.dismissed) {
        if (mounted) setState(() {});
      }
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
    if (playing) {
      timeline.stop();
      setState(() {});
    }
    position.value = v;
    _tick();
  }

  @override
  void dispose() {
    timeline.dispose();
    position.dispose();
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
    final progColor = c.isDusk ? c.peach : c.peachInk;
    return ValueListenableBuilder<double>(
      valueListenable: position,
      builder: (context, val, _) {
        final day = val.round().clamp(1, widget.length);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          RepaintBoundary(
            child: AnatomicalScrubber(
              key: const ValueKey('cycle-scrubber'),
              frames: widget.mode == CycleVisualMode.pill ? cycleKeyframes.sublist(0, 2) : cycleKeyframes,
              position: cycleFrameFor(val, widget.length, mode: widget.mode),
              callouts: widget.mode == CycleVisualMode.pill ? cycleCallouts.sublist(0, 2) : cycleCallouts,
            ),
          ),
          const SizedBox(height: 10),
          RepaintBoundary(
            child: AspectRatio(
              aspectRatio: 2.6,
              child: CustomPaint(
                key: const ValueKey('cycle-canvas'),
                painter: CycleVisualPainter(day: val, length: widget.length, mode: widget.mode, colors: c),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 16, runSpacing: 4, children: [
            _Legend(color: c.rose, label: 'Estrogen'),
            _Legend(color: progColor, label: 'Progesterone'),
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
                value: val.clamp(minValue, maxValue),
                min: minValue,
                max: maxValue,
                activeColor: c.rose,
                inactiveColor: c.track,
                semanticFormatterCallback: (v) => 'Day ${v.round()}',
                onChanged: scrub,
              ),
            ),
          ]),
          Text('Educational guide only · simplified, not your lab values', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mute)),
        ]);
      },
    );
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

/// Smooth hormone curves (Catmull-Rom splines through the model) with today's marker.
class CycleVisualPainter extends CustomPainter {
  const CycleVisualPainter({required this.day, required this.length, required this.mode, required this.colors});
  final double day;
  final int length;
  final CycleVisualMode mode;
  final LaineColors colors;

  /// A smooth path through [pts] (Catmull-Rom converted to cubic Béziers).
  static Path spline(List<Offset> pts) {
    final p = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i + 1 < pts.length; i++) {
      final p0 = pts[math.max(0, i - 1)], p1 = pts[i], p2 = pts[i + 1], p3 = pts[math.min(pts.length - 1, i + 2)];
      final c1 = p1 + (p2 - p0) / 6;
      final c2 = p2 - (p3 - p1) / 6;
      p.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final progColor = c.isDusk ? c.peach : c.peachInk;
    final pill = mode == CycleVisualMode.pill;
    final chart = Rect.fromLTWH(size.width * 0.03, size.height * 0.08, size.width * 0.94, size.height * 0.84);
    canvas.drawLine(chart.bottomLeft, chart.bottomRight, Paint()
      ..color = c.line
      ..strokeWidth = 1);
    double est(double d) => pill ? 0.32 : estrogenAt(d, length);
    double prog(double d) => pill ? 0.36 : progesteroneAt(d, length);
    Offset at(double d, double v) => Offset(chart.left + chart.width * (d - 1) / (length - 1), chart.bottom - chart.height * 0.92 * v);
    List<Offset> pts(double Function(double) f) => [for (var i = 0; i <= 28; i++) at(1 + (length - 1) * i / 28, f(1 + (length - 1) * i / 28))];
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(spline(pts(est)), stroke..color = c.rose);
    canvas.drawPath(spline(pts(prog)), stroke..color = progColor);
    final x = chart.left + chart.width * ((day - 1) / (length - 1)).clamp(0.0, 1.0);
    canvas.drawLine(Offset(x, chart.top), Offset(x, chart.bottom), Paint()
      ..color = c.ink.withValues(alpha: 0.5)
      ..strokeWidth = 1.5);
    canvas.drawCircle(at(day.clamp(1, length.toDouble()), est(day)), 5, Paint()..color = c.rose);
    canvas.drawCircle(at(day.clamp(1, length.toDouble()), prog(day)), 5, Paint()..color = progColor);
  }

  @override
  bool shouldRepaint(CycleVisualPainter old) => old.day != day || old.length != length || old.mode != mode || old.colors != colors;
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
    return ValueListenableBuilder<double>(
      valueListenable: position,
      builder: (context, val, _) {
        final week = val.round().clamp(4, 40);
        final f = fetalWeek(week);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            liveRegion: true,
            child: Text('Week $week · Size of ${f.article} ${f.fruit}',
                key: const ValueKey('baby-title'), textAlign: TextAlign.center, style: TextStyle(fontFamily: LaineType.display, fontSize: 20, fontWeight: FontWeight.w700, color: c.ink)),
          ),
          Text('${f.lengthLabel} · ${f.weightLabel}', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c.mute)),
          const SizedBox(height: 8),
          RepaintBoundary(
            child: Consumer(builder: (context, ref, _) {
              final frames = ref.watch(pregnancyFramesProvider).value ?? const <(int, String)>[];
              final silhouette = AspectRatio(
                aspectRatio: 1.2,
                child: CustomPaint(key: const ValueKey('baby-canvas'), painter: BabyVisualPainter(week: val, colors: c)),
              );
              if (frames.length < 2) return silhouette;
              return AnatomicalScrubber(
                key: const ValueKey('baby-scrubber'),
                frames: [for (final f in frames) f.$2],
                position: pregnancyFrameFor(val, [for (final f in frames) f.$1]),
                fallback: silhouette,
              );
            }),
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
                value: val.clamp(minValue, maxValue),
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
          Text('Educational guide only · sizes are averages', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mute)),
        ]);
      },
    );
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

/// A warmly shaded, anatomically respectful curled fetal silhouette in a soft amniotic glow
/// (no stick limbs), morphing smoothly by week. Used until 3D pregnancy renders are added.
class BabyVisualPainter extends CustomPainter {
  const BabyVisualPainter({required this.week, required this.colors});
  final double week;
  final LaineColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final center = size.center(Offset.zero);
    final r = math.min(size.width, size.height) * 0.46;
    // Amniotic glow.
    canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [c.peachTint, c.roseTint, c.roseTint.withValues(alpha: 0)],
            stops: const [0, 0.72, 1],
          ).createShader(Rect.fromCircle(center: center, radius: r)));
    canvas.drawCircle(
        center,
        r * 0.86,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = c.rose.withValues(alpha: 0.18));

    final s = fetalShapeAt(week);
    final len = r * 1.5 * s.size;
    final headR = len * s.headRatio * 0.5;
    final skin = Color.lerp(c.peach, c.rose, 0.25)!;
    final body = Rect.fromCenter(center: center + Offset(len * 0.06, len * 0.08), width: len * (0.62 + 0.1 * s.curl), height: len * 0.78);
    final shade = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.4),
        radius: 0.9,
        colors: [Color.lerp(skin, const Color(0xFFFFFFFF), 0.35)!, skin, Color.lerp(skin, c.mauve, 0.35)!],
        stops: const [0, 0.6, 1],
      ).createShader(body.inflate(len * 0.2));

    // Curled torso: a smooth bean whose curve relaxes slightly with age.
    final torso = Path()
      ..moveTo(body.center.dx - body.width * 0.1, body.top)
      ..cubicTo(body.right + body.width * 0.15 * s.curl, body.top + body.height * 0.05, body.right + body.width * 0.1, body.bottom,
          body.center.dx, body.bottom)
      ..cubicTo(body.left - body.width * 0.05, body.bottom, body.left - body.width * 0.12 * s.curl, body.center.dy,
          body.left + body.width * 0.12, body.center.dy - body.height * 0.05)
      ..cubicTo(body.left + body.width * 0.3, body.center.dy - body.height * 0.2, body.left + body.width * 0.05, body.top + body.height * 0.05,
          body.center.dx - body.width * 0.1, body.top)
      ..close();
    canvas.drawPath(torso, shade);

    // Head tucked toward the chest.
    final head = Offset(body.center.dx - body.width * 0.18, body.top - headR * 0.45);
    canvas.drawCircle(head, headR, shade);

    // Softly tucked limbs as rounded shapes (they grow from buds after week 7).
    if (s.limbs > 0) {
      final limb = Paint()..color = Color.lerp(skin, c.mauve, 0.12)!.withValues(alpha: 0.95);
      final arm = Rect.fromCenter(
          center: Offset(body.left + body.width * 0.32, body.center.dy - body.height * 0.02),
          width: body.width * 0.42 * s.limbs + 2,
          height: body.width * 0.18 * s.limbs + 2);
      canvas.drawRRect(RRect.fromRectAndRadius(arm, Radius.circular(arm.height / 2)), limb);
      final leg = Rect.fromCenter(
          center: Offset(body.left + body.width * 0.42, body.bottom - body.height * 0.18),
          width: body.width * 0.55 * s.limbs + 2,
          height: body.width * 0.24 * s.limbs + 2);
      canvas.drawRRect(RRect.fromRectAndRadius(leg, Radius.circular(leg.height / 2)), limb);
    }
    // Umbilical cord, softly curved.
    final cord = Path()
      ..moveTo(body.center.dx - body.width * 0.05, body.center.dy + body.height * 0.12)
      ..quadraticBezierTo(center.dx - r * 0.25, center.dy + r * 0.55, center.dx - r * 0.55, center.dy + r * 0.6);
    canvas.drawPath(
        cord,
        Paint()
          ..color = c.rose.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(2, len * 0.03));
  }

  @override
  bool shouldRepaint(BabyVisualPainter old) => old.week != week || old.colors != colors;
}
