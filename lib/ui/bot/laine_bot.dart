import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/laine_theme.dart';
import 'bot_painter.dart';
import 'bot_state.dart';

export 'bot_painter.dart' show LaineBotPainter;
export 'bot_state.dart';

/// Laine's companion: a small floating robot with a digital face.
///
/// Lifecycle (battery-aware):
/// - One ticker runs only while Laine is busy (listening, thinking or speaking), during
///   a reaction, or for a short idle stretch after it appears or is touched. In that
///   stretch it breathes, floats, blinks and glances.
/// - Then it settles into a still pose and stops ticking until something happens.
/// - Hidden routes mute it (TickerMode). Reduced motion shows the still pose of each state.
/// - Each frame updates a [ValueNotifier] that only the painter listens to, so the widget
///   tree never rebuilds per frame.
class LaineBot extends StatefulWidget {
  const LaineBot({
    super.key,
    this.controller,
    this.state = BotState.idle,
    this.size = 96,
    this.onTap,
    this.semanticLabel,
    this.idleFor = const Duration(seconds: 8),
    this.greet = false,
    this.interactive = true,
  });

  final BotController? controller;

  /// Used when there is no [controller].
  final BotState state;
  final double size;
  final VoidCallback? onTap;
  final String? semanticLabel;

  /// How long breathing, blinking and glancing run before it rests.
  final Duration idleFor;

  /// Play a short greeting reaction when it first appears.
  final bool greet;

  /// Set false when nested inside an already-clickable card so the bot does not steal taps.
  final bool interactive;

  @override
  State<LaineBot> createState() => LaineBotState();
}

class LaineBotState extends State<LaineBot> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _rng = math.Random();
  late final ValueNotifier<List<double>> _pose =
      ValueNotifier(targetPose(widget.controller?.state ?? widget.state, t: 0, live: false).values);
  Duration _last = Duration.zero;
  double _t = 0, _awakeUntil = 0, _nextBlink = 1.4, _blinkAt = -10, _nextGlance = 2.2;
  /// A wave needs longer than a hop or a nod.
  static const double _greetFor = 1.7;

  double _glanceX = 0, _glanceY = 0, _reactAt = -10;
  BotReaction? _react;
  int _seen = 0;

  /// The pose currently shown (for tests and diagnostics).
  List<double> get pose => _pose.value;

  /// The most recent reaction triggered on this bot (for tests and diagnostics).
  BotReaction? get activeReaction => _react;

  /// Whether the animation ticker is running.
  bool get animating => _ticker.isActive;

  BotState get _state => widget.controller?.state ?? widget.state;
  bool get _reduce => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  @override
  void initState() {
    super.initState();
    widget.controller?.addListener(_onController);
    _seen = widget.controller?.reactionCount ?? 0;
    _awakeUntil = widget.idleFor.inMilliseconds / 1000;
    if (widget.greet) {
      _react = BotReaction.greet;
      _reactAt = 0.15;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_reduce || !TickerMode.valuesOf(context).enabled || (widget.idleFor == Duration.zero && !widget.greet && !_busy)) {
        _snap();
      } else {
        _wake();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_reduce || !TickerMode.valuesOf(context).enabled) {
      if (_ticker.isActive) _snap();
    }
  }

  @override
  void didUpdateWidget(LaineBot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onController);
      widget.controller?.addListener(_onController);
      _seen = widget.controller?.reactionCount ?? 0;
    }
    if (oldWidget.state != widget.state || oldWidget.controller != widget.controller) {
      if (_reduce || !TickerMode.valuesOf(context).enabled) {
        _snap();
      } else {
        _wake();
      }
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onController);
    _ticker.dispose();
    _pose.dispose();
    super.dispose();
  }

  void _onController() {
    final c = widget.controller!;
    if (c.reactionCount != _seen) {
      _seen = c.reactionCount;
      _react = c.reaction;
      _reactAt = _t;
    }
    if (_reduce || !TickerMode.valuesOf(context).enabled) {
      _snap();
    } else {
      _wake();
    }
  }

  void _wake() {
    if (_reduce || !TickerMode.valuesOf(context).enabled) return _snap();
    final budget = widget.idleFor.inMilliseconds / 1000;
    if (budget > 0) _awakeUntil = math.max(_awakeUntil, _t + budget);
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  /// Still pose for the current state (reduced motion, and at rest).
  void _snap() {
    if (_ticker.isActive) _ticker.stop();
    final c = widget.controller;
    _pose.value = targetPose(
      _state,
      t: 0,
      live: false,
      mouth: c?.mouth ?? 0,
      round: c?.round ?? 0,
      wide: c?.wide ?? 0,
      serious: c?.serious ?? false,
    ).values;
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
    final sleeping = _state == BotState.sleeping;
    if (_t >= _nextBlink && !sleeping) {
      _blinkAt = _t;
      // Natural blinks every 2.5–6 s, sometimes a double blink.
      _nextBlink = _t + (_rng.nextDouble() < 0.18 ? 0.32 : 2.5 + _rng.nextDouble() * 3.5);
    }
    if (_t >= _nextGlance) {
      _glanceX = (_rng.nextDouble() * 2 - 1) * 0.55;
      _glanceY = (_rng.nextDouble() * 2 - 1) * 0.28;
      _nextGlance = _t + 1.6 + _rng.nextDouble() * 2.8;
    }
    final live = _t < _awakeUntil || _busy;
    final target = _decorate(_targetNow(live: live));
    final cur = [..._pose.value];
    final k = 1 - math.exp(-dt * 10);
    var delta = 0.0;
    for (var i = 0; i < cur.length; i++) {
      if (i == BotPose.thinkIndex) {
        cur[i] = target[i];
        continue;
      }
      final d = target[i] - cur[i];
      cur[i] += d * (BotPose.fast.contains(i) ? math.min(1, k * 2.6) : k);
      delta = math.max(delta, d.abs());
    }
    _pose.value = cur;
    final active = live || _t - _reactAt < (_react == BotReaction.greet ? _greetFor : 0.9) + 0.1 || _t - _blinkAt < 0.25;
    if (!active && delta < 0.003) {
      _ticker.stop();
      _pose.value = _targetNow(live: false).values;
    }
  }

  BotPose _targetNow({required bool live}) {
    final c = widget.controller;
    return targetPose(
      _state,
      t: _t,
      live: live,
      glanceX: _glanceX,
      glanceY: _glanceY,
      mouth: c?.mouth ?? 0,
      round: c?.round ?? 0,
      wide: c?.wide ?? 0,
      serious: c?.serious ?? false,
    );
  }

  /// Blinks and reactions on top of the state's expression.
  List<double> _decorate(BotPose p) {
    final b = _t - _blinkAt;
    if (b >= 0 && b < 0.18) p.eyeOpen *= b < 0.07 ? 1 - b / 0.07 : (b - 0.07) / 0.11;
    final r = _t - _reactAt;
    final long = _react == BotReaction.greet ? _greetFor : 0.9;
    if (r >= 0 && r < long) {
      final e = math.sin(math.pi * (r / long));
      switch (_react) {
        case BotReaction.cheer:
          p.hop = math.max(p.hop, e * 6);
          p.happy = math.max(p.happy, e);
          p.smile = math.max(p.smile, e);
          p.blush = math.max(p.blush, e * 0.7);
        case BotReaction.nod:
          p.tilt += math.sin(math.pi * 2 * (r / 0.9)) * 0.06;
          p.soft = math.max(p.soft, e * 0.6);
        case BotReaction.greet:
          p.eyeScale = math.max(p.eyeScale, 1 + 0.12 * e);
          // Arm up, then side to side: the painter raises her arm with the hop.
          p.hop = math.max(p.hop, math.min(1, e * 1.6) * (2.4 + 0.9 * math.sin(r * 13)));
          p.smile = math.max(p.smile, 0.6 + 0.4 * e);
        case null:
          break;
      }
    }
    return p.values;
  }

  @override
  Widget build(BuildContext context) {
    final dusk = context.laine.isDusk;
    final paint = RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: LaineBotPainter(_pose, dusk: dusk, showThink: _state == BotState.thinking),
      ),
    );
    if (!widget.interactive) {
      return ExcludeSemantics(child: paint);
    }
    return Semantics(
      label: widget.semanticLabel ?? 'Laine companion, ${_state.name}',
      button: widget.onTap != null,
      excludeSemantics: true,
      onTap: () {
        HapticFeedback.selectionClick();
        _react = _state == BotState.concerned || _state == BotState.caring ? BotReaction.nod : BotReaction.cheer;
        _reactAt = _t;
        _wake();
        widget.onTap?.call();
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          _react = _state == BotState.concerned || _state == BotState.caring ? BotReaction.nod : BotReaction.cheer;
          _reactAt = _t;
          _wake();
          widget.onTap?.call();
        },
        child: paint,
      ),
    );
  }
}
