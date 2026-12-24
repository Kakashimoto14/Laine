import 'dart:math' as math;

import 'models.dart';
import 'predictor.dart';

/// Something she logged around this point of earlier cycles: "4 of 6".
class UsualSymptom {
  const UsualSymptom(this.code, this.hits, this.cycles);
  final String code;

  /// Earlier cycles that had it, out of the [cycles] looked at.
  final int hits, cycles;
}

/// What she has logged within a day of this cycle day, in up to her last six full cycles.
/// Counting only, no guessing: a symptom needs at least two earlier cycles to be listed.
List<UsualSymptom> usualAround({required Map<int, DayLog> logs, required List<int> starts, required int day, int limit = 4}) {
  final s = starts.toSet().toList()..sort();
  final i = s.lastIndexWhere((x) => x <= day);
  if (i < 1) return const [];
  final offset = day - s[i];
  final hits = <String, int>{};
  var cycles = 0;
  for (var k = i - 1; k >= 0 && cycles < 6; k--) {
    // A shorter cycle that had already ended by this day has nothing to compare.
    if (s[k] + offset >= s[k + 1]) continue;
    cycles++;
    final seen = <String>{
      for (var d = s[k] + offset - 1; d <= s[k] + offset + 1; d++)
        if (d >= s[k] && d < s[k + 1]) ...?logs[d]?.symptoms,
    };
    for (final x in seen) {
      hits[x] = (hits[x] ?? 0) + 1;
    }
  }
  final out = [
    for (final MapEntry(key: code, value: n) in hits.entries)
      if (n >= 2) UsualSymptom(code, n, cycles),
  ]..sort((a, b) => b.hits != a.hits ? b.hits - a.hits : a.code.compareTo(b.code));
  return out.take(limit).toList();
}

/// The next few expected windows. Each is one typical cycle after the last, and the range grows
/// with the square root of how many cycles ahead it is, because small differences add up.
List<PredictedWindow> nextWindows(Prediction p, {int count = 3}) {
  final first = p.next;
  if (!p.live || first == null) return const [];
  return [
    for (var k = 1; k <= count; k++)
      () {
        final mid = first.mid + (k - 1) * p.typical;
        final grow = math.sqrt(k);
        return PredictedWindow(mid - ((first.mid - first.lo) * grow).round(), mid + ((first.hi - first.mid) * grow).round(), mid);
      }(),
  ];
}
