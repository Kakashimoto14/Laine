import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Laine's companion states. Exactly one is active; changes blend from the current pose,
/// so any change can interrupt any other safely.
enum BotState { idle, happy, curious, thinking, listening, speaking, caring, concerned, sleeping }

/// One-off reactions layered on top of the current state for under a second.
enum BotReaction {
  /// A small happy hop: a finished log, a tap.
  cheer,

  /// A slow, gentle nod: something sensitive was shared.
  nod,

  /// A quick bright blink: waking up or greeting.
  greet,
}

/// The conversational side: what Laine is doing and saying. It knows nothing about
/// drawing; [LaineBot] renders whatever this says.
class BotController extends ChangeNotifier {
  BotController([BotState initial = BotState.idle]) : _state = initial;

  BotState _state;
  BotState get state => _state;

  double _mouth = 0, _round = 0, _wide = 0;
  bool _serious = false;

  /// Live mouth shape while speaking, from the speech track: openness, roundness (o, u)
  /// and width (e, i), each 0–1.
  double get mouth => _mouth;
  double get round => _round;
  double get wide => _wide;
  bool get serious => _serious;

  /// Back-compat for callers that only need the yes/no roundness.
  bool get roundMouth => _round > 0.5;

  int _reactions = 0;
  BotReaction? _reaction;
  int get reactionCount => _reactions;
  BotReaction? get reaction => _reaction;

  set state(BotState s) {
    if (s == _state) return;
    _state = s;
    if (s != BotState.speaking) {
      _mouth = _round = _wide = 0;
      _serious = false;
    }
    notifyListeners();
  }

  /// Sets the mouth from the speech track. Only valid while speaking.
  /// Pass [serious: true] for urgent medical/safety replies so eyes remain calm/concerned.
  void speak(double openness, {double round = 0, double wide = 0, bool serious = false}) {
    if (_state != BotState.speaking) _state = BotState.speaking;
    _mouth = openness.clamp(0, 1);
    _round = round.clamp(0, 1);
    _wide = wide.clamp(0, 1);
    _serious = serious;
    notifyListeners();
  }

  void react(BotReaction r) {
    _reactions++;
    _reaction = r;
    notifyListeners();
  }
}

/// Every value the renderer needs. Blended toward a target each frame.
class BotPose {
  BotPose();
  factory BotPose.from(List<double> v) => BotPose()..set(v);

  double float = 0, breathe = 0, tilt = 0, lean = 0;
  double eyeOpen = 1, lookX = 0, lookY = 0, eyeScale = 1, eyeAsym = 0;
  double happy = 0, sad = 0, soft = 0, sleep = 0;
  double mouth = 0, round = 0, wide = 0, smile = 0.6;
  double glow = 0.85, blush = 0, ears = 0, think = 0, hop = 0;

  static const int length = 22;

  List<double> get values => [
        float, breathe, tilt, lean, eyeOpen, lookX, lookY, eyeScale, eyeAsym, //
        happy, sad, soft, sleep, mouth, round, wide, smile, glow, blush, ears, think, hop,
      ];

  void set(List<double> v) {
    float = v[0];
    breathe = v[1];
    tilt = v[2];
    lean = v[3];
    eyeOpen = v[4];
    lookX = v[5];
    lookY = v[6];
    eyeScale = v[7];
    eyeAsym = v[8];
    happy = v[9];
    sad = v[10];
    soft = v[11];
    sleep = v[12];
    mouth = v[13];
    round = v[14];
    wide = v[15];
    smile = v[16];
    glow = v[17];
    blush = v[18];
    ears = v[19];
    think = v[20];
    hop = v[21];
  }

  /// Index of the mouth fields: they follow speech almost instantly.
  static const Set<int> fast = {13, 14, 15};

  /// Index of the thinking phase field: updated directly without backward-wrapping lerp.
  static const int thinkIndex = 20;
}

/// The expression for a state. [t] is seconds since the bot woke; [live] is false at rest
/// (no breathing or glancing). Pure, so expressions are unit-testable.
BotPose targetPose(
  BotState s, {
  required double t,
  required bool live,
  double glanceX = 0,
  double glanceY = 0,
  double mouth = 0,
  double round = 0,
  double wide = 0,
  bool serious = false,
}) {
  final p = BotPose();
  final calm = switch (s) {
    BotState.sleeping => 0.25,
    BotState.concerned || BotState.caring => 0.55,
    _ => 1.0,
  };
  if (live) {
    // One slow breath every 3.6 s; floating follows it, a little out of phase.
    p.float = math.sin(t * 2 * math.pi / 3.6) * 1.8 * calm;
    p.breathe = math.sin(t * 2 * math.pi / 3.6 + 0.9) * calm;
    p.lookX = glanceX;
    p.lookY = glanceY;
  }
  switch (s) {
    case BotState.idle:
      p.smile = 0.55;
    case BotState.happy:
      p.happy = 1;
      p.smile = 1;
      p.glow = 1;
      p.blush = 0.7;
      if (live) p.hop = math.max(0, math.sin(t * 2 * math.pi / 1.8)) * 1.6;
    case BotState.curious:
      p.tilt = 0.12;
      p.eyeScale = 1.08;
      p.eyeAsym = 0.18;
      p.lookX = live ? 0.35 + glanceX * 0.3 : 0.35;
      p.lookY = -0.25;
      p.round = 1;
      p.mouth = 0.22;
      p.smile = 0.3;
    case BotState.thinking:
      p.lookX = 0.55;
      p.lookY = -0.65;
      p.eyeOpen = 0.78;
      p.smile = 0.1;
      p.tilt = 0.06;
      // Values >= 1.0 encode active thinking + normalized phase in [0, 1).
      p.think = live ? 1.0 + (t % 1.2) / 1.2 : 1.0;
    case BotState.listening:
      p.lookX = 0;
      p.lookY = 0.2;
      p.eyeScale = 1.07;
      p.lean = 1;
      p.smile = 0.45;
      p.tilt = live ? -0.05 + math.sin(t * 2 * math.pi / 2.8) * 0.02 : -0.05;
      p.ears = live ? 0.6 + 0.4 * math.sin(t * 2 * math.pi / 1.4) : 0.7;
    case BotState.speaking:
      p.mouth = mouth;
      p.round = round;
      p.wide = wide;
      p.smile = serious ? -0.15 : 0.45;
      p.sad = serious ? 0.65 : 0;
      p.lookX = 0;
      p.lookY = serious ? 0.15 : 0.05;
      p.tilt = serious ? -0.04 : mouth * 0.025;
    case BotState.caring:
      p.soft = 1;
      p.eyeOpen = 0.72;
      p.smile = 0.6;
      p.tilt = -0.06;
      p.blush = 0.45;
      p.glow = 0.8;
    case BotState.concerned:
      p.sad = 1;
      p.smile = -0.3;
      p.eyeOpen = 0.9;
      p.tilt = -0.07;
      p.glow = 0.7;
      p.lookY = 0.2;
    case BotState.sleeping:
      p.sleep = 1;
      p.eyeOpen = 0;
      p.smile = 0.2;
      p.glow = 0.45;
      p.lookX = 0;
      p.lookY = 0;
  }
  return p;
}
