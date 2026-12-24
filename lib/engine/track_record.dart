/// "How close Laine was": every finished cycle, predicted again with only what was logged before
/// it began, next to what then happened. Pure Dart; nothing is stored or sent.
library;

import 'models.dart';
import 'predictor.dart';

class PastPrediction {
  const PastPrediction({required this.from, required this.window, required this.actual});

  /// The period start Laine predicted from.
  final int from;
  final PredictedWindow window;

  /// When the next period really started.
  final int actual;

  /// Days after (+) or before (−) the most likely date.
  int get off => actual - window.mid;
  bool get inRange => actual >= window.lo && actual <= window.hi;
}

class TrackRecord {
  const TrackRecord(this.rows);

  /// Oldest first.
  final List<PastPrediction> rows;

  int get close => rows.where((r) => r.off.abs() <= 2).length;
  int get inRange => rows.where((r) => r.inRange).length;

  /// Two is the least that says anything.
  bool get ready => rows.length >= 2;
}

/// Replays up to the last [limit] finished cycles. The first cycle is left out, since Laine knew
/// nothing about her then, and so are gaps that look like a missed log or a slip.
TrackRecord trackRecord({
  required List<int> starts,
  LifeMode mode = LifeMode.cycling,
  Set<String> conditions = const {},
  Set<String> confirmedGaps = const {},
  int limit = 6,
}) {
  if (mode == LifeMode.pill || mode == LifeMode.pregnant || mode == LifeMode.postpartum) return const TrackRecord([]);
  final g = gapsFrom(starts);
  final usable = splitSkips(g.gaps, confirmedGaps).usable.map((x) => x.key).toSet();
  final rows = <PastPrediction>[];
  for (var i = g.gaps.length - 1; i >= 1 && rows.length < limit; i--) {
    final gap = g.gaps[i];
    if (!usable.contains(gap.key)) continue;
    final next = predict(PredictInput(
      today: gap.from,
      starts: g.days.sublist(0, i + 1),
      mode: mode,
      conditions: conditions,
      confirmedGaps: confirmedGaps,
    )).next;
    if (next != null) rows.add(PastPrediction(from: gap.from, window: next, actual: gap.to));
  }
  return TrackRecord(rows.reversed.toList());
}
