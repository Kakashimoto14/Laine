import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart' show Tone;
import '../theme/laine_theme.dart';
import 'yarn_face.dart';

/// The Today dial. One turn is one cycle. A ball of yarn sits on the day she is looking at and
/// leaves its thread behind it; dragging it shows any other day. Liquid in the middle rises as
/// the next period gets closer.
///
/// Every kind of day has its own shape as well as its colour: solid thread for days so far,
/// dots for likely fertile days ahead, open rings for the expected period.
///
/// Battery: the liquid moves for a few seconds when the dial appears or the day changes, then
/// rests. Reduced motion keeps it still.
class YarnDial extends StatefulWidget {
  const YarnDial({
    super.key,
    required this.length,
    required this.day,
    required this.bled,
    required this.expected,
    required this.level,
    required this.tone,
    required this.label,
    required this.value,
    required this.onDay,
    this.fertile,
    this.child,
    this.maxSize = 340,
  });

  /// Days on the ring, from the first day of the last period to the end of the expected window.
  final int length;

  /// The selected cycle day (1-based), or null when it is not in this cycle.
  final int? day;

  /// Days of bleeding at the start.
  final int bled;
  final (int, int)? fertile;
  final (int, int) expected;

  /// How full the middle is, 0 to 1.
  final double level;
  final Tone tone;

  /// What the picture says, for a screen reader, and the selected day in words.
  final String label, value;
  final ValueChanged<int> onDay;

  /// The words in the middle.
  final Widget? child;
  final double maxSize;

  @override
  State<YarnDial> createState() => _YarnDialState();
}

class _YarnDialState extends State<YarnDial> with SingleTickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(vsync: this, duration: const Duration(seconds: 8));
  double _size = 340;
  int? _dragDay;

  double get _ring => _size * 0.418;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _wave.value = 1;
    } else if (_wave.value == 0) {
      _wave.forward();
    }
  }

  @override
  void didUpdateWidget(YarnDial old) {
    super.didUpdateWidget(old);
    if (old.day != widget.day && !_wave.isAnimating && !MediaQuery.disableAnimationsOf(context)) _wave.forward(from: 0);
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  Offset _at(num day) {
    final a = (day - 0.5) / widget.length * 2 * math.pi;
    return Offset(_size / 2 + _ring * math.sin(a), _size / 2 - _ring * math.cos(a));
  }

  int _dayAt(Offset p) {
    var a = math.atan2(p.dx - _size / 2, _size / 2 - p.dy);
    if (a < 0) a += 2 * math.pi;
    return math.min(widget.length, (a / (2 * math.pi) * widget.length).floor() + 1);
  }

  bool _onBall(Offset p) => widget.day != null && (p - _at(widget.day!)).distance <= 36;
  bool _onRing(Offset p) => ((p - Offset(_size / 2, _size / 2)).distance - _ring).abs() <= 24;

  void _pick(int d) {
    if (d == widget.day) return;
    HapticFeedback.selectionClick();
    widget.onDay(d);
  }

  void _drag(Offset p) {
    final d = _dayAt(p);
    // Stops at both ends instead of jumping from the last day to the first.
    if (_dragDay != null && (d - _dragDay!).abs() > widget.length / 2) return;
    _dragDay = d;
    _pick(d);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final d = widget.day;
    return LayoutBuilder(builder: (context, box) {
      _size = math.min(widget.maxSize, box.maxWidth);
      return Semantics(
        slider: true,
        label: widget.label,
        value: widget.value,
        increasedValue: 'Next day',
        decreasedValue: 'Previous day',
        onIncrease: d == null || d >= widget.length ? null : () => _pick(d + 1),
        onDecrease: d == null || d <= 1 ? null : () => _pick(d - 1),
        excludeSemantics: true,
        child: Center(
          heightFactor: 1,
          child: RawGestureDetector(
            behavior: HitTestBehavior.opaque,
            gestures: {
              _BallDrag: GestureRecognizerFactoryWithHandlers<_BallDrag>(
                () => _BallDrag(_onBall),
                (g) => g
                  ..onStart = ((_) => _dragDay = widget.day)
                  ..onUpdate = ((e) => _drag(e.localPosition))
                  ..onEnd = ((_) => _dragDay = null),
              ),
              TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (g) => g.onTapUp = (e) {
                  if (_onRing(e.localPosition)) _pick(_dayAt(e.localPosition));
                },
              ),
            },
            child: TweenAnimationBuilder<Offset>(
              tween: Tween(end: Offset((d ?? 1).toDouble(), widget.level)),
              duration: context.motion(240),
              curve: Curves.easeOut,
              builder: (context, v, child) => RepaintBoundary(
                child: CustomPaint(
                  size: Size.square(_size),
                  painter: _DialPainter(this, wave: _wave, day: d == null ? null : v.dx, level: v.dy, colors: c),
                  child: child,
                ),
              ),
              child: SizedBox.square(
                dimension: _size,
                child: widget.child == null
                    ? null
                    : Center(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: _size * 0.05),
                          child: SizedBox(
                            width: _size * 0.6,
                            height: _size * 0.42,
                            // Always whole, even with a long date or large text.
                            child: FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: _size * 0.6, child: widget.child)),
                          ),
                        ),
                      ),
              ),
            ),
          ),
        ),
      );
    });
  }
}

/// Claims a drag only when it starts on the ball, so the page still scrolls from anywhere else.
class _BallDrag extends PanGestureRecognizer {
  _BallDrag(this.onBall);
  final bool Function(Offset local) onBall;

  @override
  bool isPointerAllowed(PointerEvent event) => event is PointerDownEvent && onBall(event.localPosition) && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter(this.s, {required this.wave, required this.day, required this.level, required this.colors})
      : length = s.widget.length,
        bled = s.widget.bled,
        fertile = s.widget.fertile,
        expected = s.widget.expected,
        tone = s.widget.tone,
        super(repaint: wave);
  final _YarnDialState s;
  final Animation<double> wave;
  final double? day;
  final double level;
  final LaineColors colors;
  final int length, bled;
  final (int, int)? fertile;
  final (int, int) expected;
  final Tone tone;

  @override
  void paint(Canvas canvas, Size size) {
    final c = colors;
    final mid = size.center(Offset.zero);
    final k = size.width / 340;
    final bowl = 117 * k;
    canvas.drawCircle(mid, bowl, Paint()..color = c.card);

    // Liquid. The two layers drift apart and settle where they started, so there is no jump.
    final (back, front) = c.liquid(tone);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: mid, radius: bowl)));
    canvas.translate(mid.dx - bowl, mid.dy - bowl);
    final w = bowl * 2, y = w * (1 - level);
    final t = Curves.easeOut.transform(wave.value);
    canvas.drawPath(wavePath(w, w, y - 5 * k, 6 * k, 0.45 - t), Paint()..color = back);
    canvas.drawPath(wavePath(w, w, y + 2 * k, 6 * k, t * 2), Paint()..color = front);
    canvas.restore();

    // Days still ahead.
    final now = day ?? 0;
    for (var i = 1; i <= length; i++) {
      if (i <= now) continue;
      final o = s._at(i);
      final due = i >= expected.$1 && i <= expected.$2;
      final f = fertile != null && i >= fertile!.$1 && i <= fertile!.$2;
      if (due) {
        canvas.drawCircle(
            o,
            5.6 * k,
            Paint()
              ..color = c.rose
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2);
      } else {
        canvas.drawCircle(o, (f ? 4.6 : 3) * k, Paint()..color = f ? c.sage : c.inputBorder.withValues(alpha: 0.45));
      }
    }
    if (day == null) return;

    // The thread so far, one colour per stretch, with a light twist so it reads as yarn.
    final ring = Rect.fromCircle(center: mid, radius: s._ring);
    void arc(double from, double to, Color color, double width) {
      if (to <= from) return;
      final a = from / length * 2 * math.pi - math.pi / 2;
      canvas.drawArc(
          ring,
          a,
          (to - from) / length * 2 * math.pi,
          false,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = width * k);
    }

    final end = now - 0.5;
    arc(0, end, c.thread, 11);
    if (fertile != null) arc(fertile!.$1 - 1.0, math.min(end, fertile!.$2.toDouble()), c.threadFertile, 11);
    arc(0, math.min(end, bled.toDouble()), c.roseSolid, 11);
    final twist = Paint()
      ..color = c.bg.withValues(alpha: 0.5)
      ..strokeWidth = 2 * k
      ..strokeCap = StrokeCap.round;
    for (var x = 0.35; x < end - 0.6; x += 0.5) {
      final a = x / length * 2 * math.pi, b = a + 0.03;
      Offset at(double t, double r) => mid + Offset(math.sin(t) * r, -math.cos(t) * r);
      canvas.drawLine(at(a, s._ring - 3 * k), at(b, s._ring + 3 * k), twist);
    }

    final ball = s._at(now);
    canvas.drawCircle(ball, 25 * k, Paint()..color = c.bg);
    paintYarn(canvas, ball, 21 * k, look: YarnLook.hello, roll: now / length * 6 * math.pi);
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.day != day || old.level != level || old.colors != colors || old.length != length || old.bled != bled || old.fertile != fertile || old.expected != expected || old.tone != tone;
}
