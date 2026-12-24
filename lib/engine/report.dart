/// The one-page OB-GYN report, built from the same prediction, flags and mood diary that the
/// Today and Insights screens use, so "Things to ask about" always matches them. Pure Dart.
library;

import 'catalog.dart' show symptomLabel;
import 'copy.dart';
import 'dates.dart';
import 'models.dart';
import 'predictor.dart';
import 'rules.dart';

class DoctorReport {
  const DoctorReport({required this.prepared, required this.rows, required this.asks});

  final int prepared;
  final List<(String, String)> rows;

  /// Never empty while a clinical flag or the PMDD pattern exists.
  final List<String> asks;

  static const String title = 'Cycle summary for my doctor';
  static const String noteLine = 'Self-tracked data; not a diagnosis.';

  String get preparedLine => 'Prepared ${fmtDay(prepared)} with Laine. $noteLine';

  String get plainText => [
        title,
        preparedLine,
        '',
        for (final (k, v) in rows) '$k: $v',
        '',
        'Things I want to ask about:',
        if (asks.isEmpty) '- Nothing flagged' else ...asks.map((a) => '- $a'),
      ].join('\n');
}

String timesLabel(int n) => n == 1 ? '1 time' : '$n times';

DoctorReport buildDoctorReport({
  required int today,
  required LifeMode mode,
  required List<int> starts,
  required Iterable<DayLog> logs,
  required List<IntimacyEntry> intimacy,
  required Prediction prediction,
  required List<Flag> flags,
  required List<int> cycleLengths,
  required PmddSummary pmdd,
  List<String> extraAsks = const [],
  List<(int, double)> weights = const [],
}) {
  final p = prediction;
  final lens = p.live ? cycleLengths : gapsFrom(starts).gaps.map((g) => g.len).toList();
  final counts = <String, int>{};
  for (final l in logs.where((l) => today - l.day <= 90 && l.day <= today)) {
    for (final s in l.symptoms) {
      counts[s] = (counts[s] ?? 0) + 1;
    }
  }
  final top = counts.entries.toList()
    ..sort((a, b) => b.value != a.value ? b.value.compareTo(a.value) : a.key.compareTo(b.key));
  final sexIssues = intimacy.where((x) => x.pain || x.bleeding).toList()..sort((a, b) => a.day.compareTo(b.day));
  final sorted = [...starts]..sort();
  final logsByDay = {for (final l in logs) l.day: l};
  final periodLens = [
    for (final s in sorted)
      () {
        var n = 0;
        while (logsByDay[s + n]?.bleeding ?? false) {
          n++;
        }
        return n;
      }(),
  ].where((n) => n > 0).toList();

  final rows = <(String, String)>[
    ('Life stage', lifeStageName(mode)),
    if (mode == LifeMode.pill) ('Birth control', p.method.label),
    if (p.steady) ('Bleeding days, 90 days', '${logs.where((l) => l.bleeding && today - l.day < 90 && l.day <= today).length}'),
    ('Cycles logged', '${lens.length}'),
    (
      'Typical cycle',
      lens.isEmpty
          ? 'Not enough data'
          : '${p.live ? p.typical : (lens.reduce((a, b) => a + b) / lens.length).round()} days '
              '(range ${lens.reduce((a, b) => a < b ? a : b)}–${lens.reduce((a, b) => a > b ? a : b)})',
    ),
    (
      'Typical period',
      periodLens.isEmpty ? 'Not enough data' : '${(periodLens.reduce((a, b) => a + b) / periodLens.length).round()} days',
    ),
    ('Last period started', sorted.isEmpty ? '-' : fmtDay(sorted.last)),
    (
      'Top symptoms, 90 days',
      top.isEmpty ? 'None logged' : top.take(6).map((e) => '${symptomLabel(e.key)} (${e.value})').join(', '),
    ),
    (
      'Pain or bleeding with sex',
      sexIssues.isEmpty
          ? 'None logged'
          : '${timesLabel(sexIssues.length)} (${sexIssues.map((x) => fmtDay(x.day)).join(', ')})',
    ),
    (
      'Mood diary',
      pmdd.ready
          ? 'Before period ${pmdd.pre?.toStringAsFixed(1) ?? '-'} vs after ${pmdd.fol?.toStringAsFixed(1) ?? '-'} (0–4 scale)'
          : 'Fewer than 2 cycles',
    ),
    if (weights.isNotEmpty)
      (
        'Pregnancy weight',
        '${weights.last.$2.toStringAsFixed(1)} kg on ${fmtDay(weights.last.$1)}'
            '${weights.length > 1 ? ' (${(weights.last.$2 - weights.first.$2) >= 0 ? '+' : ''}${(weights.last.$2 - weights.first.$2).toStringAsFixed(1)} kg since ${fmtDay(weights.first.$1)})' : ''}',
      ),
  ];
  // Questions from the Guided Symptom Pattern Check come after the flagged items.
  final asks = [...reportAsks(flags, pmdd), for (final q in extraAsks) if (!reportAsks(flags, pmdd).contains(q)) q];
  return DoctorReport(prepared: today, rows: rows, asks: asks);
}
