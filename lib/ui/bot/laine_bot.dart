import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/laine_theme.dart';

/// What Laine is doing. Every change blends smoothly from the current pose.
enum BotState { idle, happy, excited, thinking, listening, speaking, concerned }

/// Drives a [LaineBot]: its state, the live mouth signal while speaking, and one-off
/// reactions. Owned by the screen that knows the context (Ask Laine, the Check-In, …).
class BotController extends ChangeNotifier {
  BotController([BotState initial = BotState.idle]) : _state = initial;

  BotState _state;
  BotState get state => _state;

  double _mouth = 0;
  bool _round = false;

  /// Live mouth openness (0–1) while speaking, from the speech track.
  double get mouth => _mouth;
  bool get roundMouth => _round;

  int _reaction = 0;
  BotState? _reactionKind;

  /// Increments for every one-off reaction (a hop of joy, a startled blink).
  int get reaction => _reaction;
  BotState? get reactionKind => _reactionKind;

  set state(BotState s) {
    if (s == _state) return;
    _state = s;
    if (s != BotState.speaking) {
      _mouth = 0;
      _round = false;
    }
    notifyListeners();
  }

  /// Updates the mouth from the speech track (called on each frame of the text reveal).
  void speak(double openness, {bool round = false}) {
    if (_state != BotState.speaking) _state = BotState.speaking;
    _mouth = openness.clamp(0, 1);
    _round = round;
    notifyListeners();
  }

  /// A short, finite reaction layered on the current state.
  void react(BotState kind) {
    _reaction++;
    _reactionKind = kind;
    notifyListeners();
  }
}

/// The pose the painter draws. Every field blends toward its target each frame.
class BotPose {
  BotPose();
  double float = 0, breathe = 0, tilt = 0;
  double eyeOpen = 1, lookX = 0, lookY = 0, eyeScale = 1;
  double happy = 0, sad = 0, mouth = 0, smile = 0.6, round = 0;
  double glow = 0.85, ears = 0, think = 0, hop = 0;

  List<double> get values => [float, breathe, tilt, eyeOpen, lookX, lookY, eyeScale, happy, sad, mouth, smile, round, glow, ears, think, hop];

  void set(List<double> v) {
    float = v[0];
    breathe = v[1];
    tilt = v[2];
    eyeOpen = v[3];
    lookX = v[4];
    lookY = v[5];
    eyeScale = v[6];
    happy = v[7];
    sad = v[8];
    mouth = v[9];
    smile = v[10];
    round = v[11];
    glow = v[12];
    ears = v[13];
    think = v[14];
    hop = v[15];
  }
}

/// Laine's companion: a small pearl-pink robot with a dark visor, glowing digital eyes and
/// a digital mouth. Animation is battery-aware: one ticker runs while Laine is doing
/// something (listening, thinking, speaking, reacting) and for a short idle stretch after
/// it appears or is touched (breathing, floating, blinking, glancing). Then it comes to rest
/// and stops ticking until something happens. Hidden routes mute it (TickerMode) and
/// reduced motion shows a still pose.
class LaineBot extends StatefulWidget {
  const LaineBot({super.key, this.controller, this.state = BotState.idle, this.size = 96, this.onTap, this.semanticLabel, this.idleFor = const Duration(seconds: 8)});

  final BotController? controller;

  /// Used when there is no [controller].
  final BotState state;
  final double size;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// How long the idle life (breathing, blinking) runs before resting.
  final Duration idleFor;

  @override
  State<LaineBot> createState() => _LaineBotState();
}

class _LaineBotState extends State<LaineBot> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _pose = BotPose();
  final _rng = math.Random();
  Duration _last = Duration.zero;
  double _t = 0;
  double _awakeUntil = 0;
  double _nextBlink = 1.2;
  double _blinkAt = -10;
  double _nextGlance = 2;
  double _glanceX = 0, _glanceY = 0;
  double _reactAt = -10;
  BotState? _reactKind;
  int _seenReaction = 0;

  BotState get _state => widget.controller?.state ?? widget.state;
  bool get _reduce => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onController);
    _seenReaction = widget.controller?.reaction ?? 0;
    _awakeUntil = widget.idleFor.inMilliseconds / 1000;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_reduce) {
        _snap();
      } else {
        _wake();
      }
    });
  }

  @override
  void didUpdateWidget(LaineBot old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?.removeListener(_onController);
      widget.controller?.addListener(_onController);
    }
    if (old.state != widget.state) _wake();
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onController);
    _ticker.dispose();
    super.dispose();
  }

  void _onController() {
    final c = widget.controller!;
    if (c.reaction != _seenReaction) {
      _seenReaction = c.reaction;
      _reactKind = c.reactionKind;
      _reactAt = _t;
    }
    if (_reduce) {
      _snap();
      return;
    }
    _wake();
  }

  /// Starts (or extends) the animated stretch.
  void _wake() {
    if (_reduce) return _snap();
    _awakeUntil = math.max(_awakeUntil, _t + widget.idleFor.inMilliseconds / 1000);
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _snap() {
    if (_ticker.isActive) _ticker.stop();
    _pose.set(_target(still: true));
    if (mounted) setState(() {});
  }

  bool get _busy => switch (_state) {
        BotState.speaking || BotState.thinking || BotState.listening => true,
        _ => false,
      };

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    _t += dt;
    if (_t >= _nextBlink) {
      _blinkAt = _t;
      // Natural blinks: every 2.5–6 s, with an occasional double blink.
      _nextBlink = _t + (_rng.nextDouble() < 0.18 ? 0.32 : 2.5 + _rng.nextDouble() * 3.5);
    }
    if (_t >= _nextGlance) {
      _glanceX = (_rng.nextDouble() * 2 - 1) * 0.6;
      _glanceY = (_rng.nextDouble() * 2 - 1) * 0.3;
      _nextGlance = _t + 1.4 + _rng.nextDouble() * 2.6;
    }
    final target = _target();
    final cur = _pose.values;
    final k = 1 - math.exp(-dt * 11);
    var delta = 0.0;
    for (var i = 0; i < cur.length; i++) {
      final d = target[i] - cur[i];
      // The mouth follows speech almost instantly; everything else eases.
      cur[i] += d * (i == 9 ? math.min(1, k * 2.4) : k);
      delta = math.max(delta, d.abs());
    }
    _pose.set(cur);
    final awake = _t < _awakeUntil || _busy || _t - _reactAt < 1.0 || _t - _blinkAt < 0.25;
    if (!awake && delta < 0.003) {
      _ticker.stop();
      _pose.set(_target(still: true));
    }
    setState(() {});
  }

  /// The target pose for the current state at time [_t].
  List<double> _target({bool still = false}) {
    final p = BotPose();
    final s = _state;
    final t = still ? 0.0 : _t;
    final live = !still && (_t < _awakeUntil || _busy);
    // Breathing and floating while awake.
    final calm = s == BotState.concerned ? 0.5 : 1.0;
    if (live) {
      p.float = math.sin(t * 2 * math.pi / 3.4) * 1.6 * calm;
      p.breathe = math.sin(t * 2 * math.pi / 3.4 + 0.8) * calm;
      p.lookX = _glanceX;
      p.lookY = _glanceY;
    }
    switch (s) {
      case BotState.idle:
        p.smile = 0.6;
      case BotState.happy:
        p.happy = 1;
        p.smile = 1;
        p.glow = 1;
      case BotState.excited:
        p.happy = 1;
        p.smile = 1;
        p.eyeScale = 1.12;
        p.glow = 1;
        if (live) p.hop = math.max(0, math.sin(t * 2 * math.pi / 0.9)) * 3;
      case BotState.thinking:
        p.lookX = 0.55;
        p.lookY = -0.6;
        p.eyeOpen = 0.82;
        p.smile = 0.15;
        p.tilt = 0.07;
        p.think = live ? (t % 1.2) / 1.2 : 0.0;
      case BotState.listening:
        p.lookX = 0;
        p.lookY = 0.25;
        p.eyeScale = 1.06;
        p.smile = 0.45;
        p.tilt = live ? -0.05 + math.sin(t * 2 * math.pi / 2.6) * 0.025 : -0.05;
        p.ears = live ? 0.55 + 0.45 * math.sin(t * 2 * math.pi / 1.4) : 0.6;
      case BotState.speaking:
        final c = widget.controller;
        p.mouth = c?.mouth ?? 0;
        p.round = (c?.roundMouth ?? false) ? 1 : 0;
        p.smile = 0.5;
        p.happy = 0.15;
        p.lookX = 0;
        p.lookY = 0.05;
        // A tiny nod that follows the syllables.
        p.tilt = (c?.mouth ?? 0) * 0.03;
      case BotState.concerned:
        p.sad = 1;
        p.smile = -0.35;
        p.eyeOpen = 0.9;
        p.tilt = -0.07;
        p.glow = 0.7;
        p.lookY = 0.2;
    }
    // Blink (70 ms close, 110 ms open).
    final b = t - _blinkAt;
    if (!still && b >= 0 && b < 0.18) {
      p.eyeOpen *= b < 0.07 ? 1 - b / 0.07 : (b - 0.07) / 0.11;
    }
    // One-off reactions.
    final r = t - _reactAt;
    if (!still && r >= 0 && r < 0.9) {
      final e = math.sin(math.pi * (r / 0.9));
      switch (_reactKind) {
        case BotState.excited || BotState.happy:
          p.hop = math.max(p.hop, math.sin(math.pi * (r / 0.9).clamp(0, 1)) * 6);
          p.happy = math.max(p.happy, e);
          p.smile = math.max(p.smile, e);
          p.eyeScale = math.max(p.eyeScale, 1 + 0.1 * e);
        case BotState.concerned:
          p.sad = math.max(p.sad, e);
        default:
          break;
      }
    }
    return p.values;
  }

  @override
  Widget build(BuildContext context) {
    final dusk = context.laine.bg == LaineColors.dusk.bg;
    final art = CustomPaint(
      size: Size.square(widget.size),
      painter: LaineBotPainter(_pose.values, dusk: dusk, state: _state),
    );
    return Semantics(
      label: widget.semanticLabel ?? 'Laine, your assistant',
      button: widget.onTap != null,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          _reactKind = BotState.excited;
          _reactAt = _t;
          _wake();
          widget.onTap?.call();
        },
        child: RepaintBoundary(child: SizedBox.square(dimension: widget.size, child: art)),
      ),
    );
  }
}

/// Draws the robot on a 120-unit grid from a pose snapshot. Gradients and shapes only:
/// no blur, no image filters.
class LaineBotPainter extends CustomPainter {
  LaineBotPainter(this.v, {this.dusk = false, this.state = BotState.idle});
  final List<double> v;
  final bool dusk;
  final BotState state;

  static const shellTop = Color(0xFFFFF4F6);
  static const shellMid = Color(0xFFF7D3DC);
  static const shellLow = Color(0xFFE9AFBF);
  static const visorTop = Color(0xFF3A2230);
  static const visorLow = Color(0xFF1E1219);
  static const glow = Color(0xFFFF8DB3);
  static const goldLight = Color(0xFFF3D9A8);
  static const goldDeep = Color(0xFFC9955A);

  @override
  void paint(Canvas canvas, Size size) {
    final p = BotPose()..set(v);
    final s = size.shortestSide / 120;
    canvas.save();
    canvas.scale(s);

    final lift = -p.float - p.hop;
    // Ground shadow shrinks as Laine floats up.
    final shadowW = 20 - (lift.abs() * 0.8);
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(60, 111), width: shadowW * 2, height: 6),
      Paint()..color = (dusk ? const Color(0xFF000000) : visorTop).withValues(alpha: dusk ? 0.35 : 0.12),
    );

    canvas.translate(0, lift);
    canvas.translate(60, 70);
    canvas.rotate(p.tilt);
    canvas.translate(-60, -70);

    final shell = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [shellTop, shellMid, shellLow],
        stops: [0, 0.55, 1],
      ).createShader(const Rect.fromLTWH(20, 16, 80, 90));
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xFFB9475F).withValues(alpha: dusk ? 0.0 : 0.16);

    // Body (breathes a little).
    final bh = 28 + p.breathe * 0.9;
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(43, 102 - bh, 34, bh), const Radius.circular(14));
    canvas.drawRRect(body, shell);
    canvas.drawRRect(body, rim);
    canvas.drawCircle(Offset(60, 102 - bh / 2), 3.2, Paint()..color = glow.withValues(alpha: 0.55 + 0.4 * p.glow));
    // Arms.
    for (final (x, a) in [(38.5, 0.25), (81.5, -0.25)]) {
      canvas.save();
      canvas.translate(x, 80);
      canvas.rotate(a - (p.hop > 0.5 ? a * 1.6 : 0));
      final arm = RRect.fromRectAndRadius(const Rect.fromLTWH(-4.5, 0, 9, 18), const Radius.circular(4.5));
      canvas.drawRRect(arm, shell);
      canvas.drawRRect(arm, rim);
      canvas.restore();
    }

    // Ear pods (glow pink while listening).
    final ear = Paint()
      ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [goldLight, goldDeep])
          .createShader(const Rect.fromLTWH(18, 38, 84, 20));
    for (final x in [18.0, 93.0]) {
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(x, 38, 9, 20), const Radius.circular(4.5));
      canvas.drawRRect(r, ear);
      if (p.ears > 0.01) canvas.drawRRect(r, Paint()..color = glow.withValues(alpha: 0.55 * p.ears));
    }

    // Head and visor.
    final head = RRect.fromRectAndRadius(const Rect.fromLTWH(22, 18, 76, 60), const Radius.circular(26));
    canvas.drawRRect(head, shell);
    canvas.drawRRect(head, rim);
    final visor = RRect.fromRectAndRadius(const Rect.fromLTWH(29, 27, 62, 42), const Radius.circular(18));
    canvas.drawRRect(
      visor,
      Paint()
        ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [visorTop, visorLow])
            .createShader(visor.outerRect),
    );
    canvas.drawPath(
      Path()
        ..moveTo(36, 34)
        ..quadraticBezierTo(48, 29, 64, 30),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x2EFFFFFF),
    );

    canvas.save();
    canvas.clipRRect(visor);
    final eyeColor = glow.withValues(alpha: 0.75 + 0.25 * p.glow);
    final dx = p.lookX * 3.2, dy = p.lookY * 2.4;
    for (final cx in [47.0, 73.0]) {
      final c = Offset(cx + dx, 47 + dy);
      // Soft glow from a radial gradient (no blur filters).
      canvas.drawCircle(
        c,
        10 * p.eyeScale,
        Paint()
          ..shader = RadialGradient(colors: [glow.withValues(alpha: 0.5 * p.glow), glow.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: 10 * p.eyeScale)),
      );
      final w = 9 * p.eyeScale;
      final h = math.max(1.4, 10 * p.eyeScale * p.eyeOpen * (1 - 0.55 * p.happy));
      final eye = RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: w, height: h), Radius.circular(math.min(w, h) / 2));
      canvas.drawRRect(eye, Paint()..color = eyeColor.withValues(alpha: eyeColor.a * (1 - p.happy)));
      if (p.happy > 0.02) {
        // Happy eyes: soft upward arcs.
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - 4.6, c.dy + 2)
            ..quadraticBezierTo(c.dx, c.dy - 4.5, c.dx + 4.6, c.dy + 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round
            ..color = eyeColor.withValues(alpha: eyeColor.a * p.happy),
        );
      }
      if (p.sad > 0.02) {
        // Concern: a gentle slanted lid over each eye, inner side raised.
        final inner = cx < 60 ? 1.0 : -1.0;
        canvas.drawPath(
          Path()
            ..moveTo(c.dx - 6, c.dy - 6 + (inner > 0 ? 2.5 : -1) * p.sad)
            ..lineTo(c.dx + 6, c.dy - 6 + (inner > 0 ? -1 : 2.5) * p.sad)
            ..lineTo(c.dx + 6, c.dy - 9)
            ..lineTo(c.dx - 6, c.dy - 9)
            ..close(),
          Paint()..color = visorTop.withValues(alpha: p.sad),
        );
      }
    }

    // Digital mouth: a smile line that opens into a rounded shape with speech.
    final mouthC = Offset(60 + dx * 0.4, 60 + dy * 0.3);
    final open = p.mouth;
    final mouthPaint = Paint()..color = eyeColor;
    if (state == BotState.thinking) {
      // The mouth gives way to the thinking dots.
    } else if (open > 0.04) {
      final w = 10 - 4 * p.round + 2 * open;
      final h = 1.8 + 6.2 * open;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: mouthC.translate(0, h / 2 - 1), width: w, height: h), Radius.circular(h / 2)),
        mouthPaint,
      );
    } else {
      final curve = 3.2 * p.smile;
      canvas.drawPath(
        Path()
          ..moveTo(mouthC.dx - 5, mouthC.dy)
          ..quadraticBezierTo(mouthC.dx, mouthC.dy + curve, mouthC.dx + 5, mouthC.dy),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..color = eyeColor,
      );
    }

    // Thinking: three dots that light in turn under the eyes.
    if (state == BotState.thinking) {
      for (var i = 0; i < 3; i++) {
        final on = ((p.think * 3).floor() % 3) == i;
        canvas.drawCircle(Offset(54 + i * 6.0, 63.5), 1.6, Paint()..color = glow.withValues(alpha: on ? 0.95 : 0.3));
      }
    }
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(LaineBotPainter old) {
    if (old.dusk != dusk || old.state != state) return true;
    for (var i = 0; i < v.length; i++) {
      if ((old.v[i] - v[i]).abs() > 1e-4) return true;
    }
    return false;
  }
}
