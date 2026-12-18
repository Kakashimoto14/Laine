/// Mouth movement synchronized to what Laine is "saying". Ask Laine answers in text (there
/// is no audio output), so the mouth follows the exact word-by-word reveal of the reply:
/// the same words, in the same order, on the same timeline. Open vowels open the mouth
/// wide, rounded vowels make a smaller round shape, lip consonants (m, b, p) close it, and
/// spaces and punctuation are short rests. When the reveal ends the mouth closes.
library;

import 'dart:math' as math;

class SpeechTrack {
  SpeechTrack(this.words);

  /// Builds the track for a reply the way the chat reveals it: the answer, then its points.
  factory SpeechTrack.forReply(String text, [List<String> points = const []]) =>
      SpeechTrack([for (final t in [text, ...points]) ...t.split(' ').where((w) => w.isNotEmpty)]);

  final List<String> words;

  static bool _isLetter(String ch) => RegExp(r'[a-zA-ZÀ-ž]').hasMatch(ch);

  /// Openness (0 closed … 1 wide) for one character.
  static double shapeOf(String ch) {
    final c = ch.toLowerCase();
    if ('ao'.contains(c)) return 1.0;
    if ('e'.contains(c)) return 0.75;
    if ('i'.contains(c)) return 0.55;
    if ('u'.contains(c)) return 0.5;
    if ('mbp'.contains(c)) return 0.0;
    if ('fv'.contains(c)) return 0.15;
    return _isLetter(c) ? 0.3 : 0.05;
  }

  /// Whether the character is a rounded vowel (o, u), drawn as a round mouth.
  static bool roundAt(String ch) => 'ou'.contains(ch.toLowerCase());

  /// The character being "spoken" at [progress] (0–1 of the reveal), or null at a rest.
  String? charAt(double progress) {
    if (words.isEmpty || progress <= 0 || progress >= 1) return null;
    final pos = progress * words.length;
    final w = words[pos.floor().clamp(0, words.length - 1)];
    final frac = pos - pos.floor();
    // The last 15% of each word slot is the gap between words.
    if (frac > 0.85) return null;
    final letters = w.split('');
    return letters[((frac / 0.85) * letters.length).floor().clamp(0, letters.length - 1)];
  }

  /// Mouth openness at [progress]: the character's shape times a short per-character
  /// envelope, so consecutive vowels still read as separate syllables.
  double openAt(double progress) {
    final ch = charAt(progress);
    if (ch == null) return 0;
    final pos = progress * words.length;
    final w = words[pos.floor().clamp(0, words.length - 1)];
    final frac = (pos - pos.floor()) / 0.85;
    final slot = (frac * w.length) - (frac * w.length).floor();
    final envelope = 0.55 + 0.45 * math.sin(math.pi * slot);
    return (shapeOf(ch) * envelope).clamp(0.0, 1.0);
  }

  bool roundOpenAt(double progress) {
    final ch = charAt(progress);
    return ch != null && roundAt(ch);
  }

  /// 0–1: how round (o, u) the mouth is at [progress].
  double roundnessAt(double progress) => roundOpenAt(progress) ? 1 : 0;

  /// 0–1: how wide and flat (e, i) the mouth is at [progress].
  double widthAt(double progress) {
    final ch = charAt(progress)?.toLowerCase();
    return ch == 'e' || ch == 'i' ? 1 : 0;
  }
}
