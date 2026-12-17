/// Symptom history from her own logs: frequency, episodes (onset to resolution), duration,
/// severity, time of day, and cycle-to-cycle comparisons. Pure Dart and descriptive only:
/// it counts what she logged and never labels a condition.
library;

import 'catalog.dart' show symptomLabel;
import 'models.dart';

/// A run of consecutive days with the same symptom.
class SymptomEpisode {
  const SymptomEpisode(this.start, this.end, this.maxSeverity, {this.ongoing = false});

  /// Onset day.
  final int start;

  /// Resolution day (the last logged day of the run).
  final int end;
  final int? maxSeverity;

  /// Still logged today or yesterday.
  final bool ongoing;
  int get days => end - start + 1;
}

/// Consecutive logged days form one episode; a day without the symptom ends it.
List<SymptomEpisode> episodesOf(String code, Map<int, DayLog> logs, {required int today}) {
  final days = [for (final e in logs.entries) if (e.value.symptoms.contains(code)) e.key]..sort();
  final out = <SymptomEpisode>[];
  var i = 0;
  while (i < days.length) {
    var j = i;
    while (j + 1 < days.length && days[j + 1] == days[j] + 1) {
      j++;
    }
    int? sev;
    for (var k = i; k <= j; k++) {
      final s = logs[days[k]]!.details[code]?.severity;
      if (s != null && (sev == null || s > sev)) sev = s;
    }
    out.add(SymptomEpisode(days[i], days[j], sev, ongoing: days[j] >= today - 1));
    i = j + 1;
  }
  return out;
}

class CycleCount {
  const CycleCount(this.start, this.days);

  /// Start day of the cycle.
  final int start;

  /// Days the symptom was logged in that cycle.
  final int days;
}

class SymptomSummary {
  const SymptomSummary({
    required this.code,
    required this.totalDays,
    required this.episodes,
    required this.perCycle,
    required this.severity,
    this.commonTime,
    this.lastDay,
  });
  final String code;
  final int totalDays;
  final List<SymptomEpisode> episodes;

  /// Oldest first, the current cycle last.
  final List<CycleCount> perCycle;

  /// Days logged as mild, moderate and severe (unrated days are not counted here).
  final List<int> severity;
  final String? commonTime;
  final int? lastDay;

  String get label => symptomLabel(code);

  double? get avgEpisodeDays => episodes.isEmpty ? null : episodes.fold<int>(0, (a, e) => a + e.days) / episodes.length;

  /// Complete cycles (all but the current one) available for comparison.
  List<CycleCount> get completed => perCycle.length <= 1 ? const [] : perCycle.sublist(0, perCycle.length - 1);

  /// "This cycle vs your usual", only once there are at least 2 completed cycles.
  String comparison() {
    if (perCycle.isEmpty) return 'Not logged yet.';
    final now = perCycle.last.days;
    final done = completed;
    if (done.length < 2) return 'Logged on $now ${now == 1 ? 'day' : 'days'} this cycle. A comparison appears after 2 full cycles.';
    final usual = done.fold<int>(0, (a, c) => a + c.days) / done.length;
    final u = usual.toStringAsFixed(usual == usual.roundToDouble() ? 0 : 1);
    final last = done.last.days;
    return 'This cycle: $now ${now == 1 ? 'day' : 'days'} · last cycle: $last · your usual: $u (over ${done.length} cycles)';
  }
}

/// Builds the summary for one symptom code. [starts] are period starts, oldest first.
SymptomSummary summarizeSymptom(String code, Map<int, DayLog> logs, List<int> starts, {required int today}) {
  final logged = [for (final e in logs.entries) if (e.value.symptoms.contains(code)) e.value]..sort((a, b) => a.day.compareTo(b.day));
  final sev = [0, 0, 0];
  final times = <String, int>{};
  for (final l in logged) {
    final d = l.details[code];
    if (d?.severity != null && d!.severity! >= 1 && d.severity! <= 3) sev[d.severity! - 1]++;
    if (d?.timeOfDay != null) times[d!.timeOfDay!] = (times[d.timeOfDay!] ?? 0) + 1;
  }
  String? common;
  if (times.isNotEmpty) {
    final best = times.entries.reduce((a, b) => b.value > a.value ? b : a);
    // Only call it "usual" when it is most of the rated days.
    if (best.value * 2 > times.values.fold<int>(0, (a, b) => a + b)) common = best.key;
  }
  final s = [...starts]..sort();
  final perCycle = <CycleCount>[];
  for (var i = 0; i < s.length; i++) {
    final end = i + 1 < s.length ? s[i + 1] - 1 : today;
    perCycle.add(CycleCount(s[i], logged.where((l) => l.day >= s[i] && l.day <= end).length));
  }
  return SymptomSummary(
    code: code,
    totalDays: logged.length,
    episodes: episodesOf(code, logs, today: today),
    perCycle: perCycle.length > 7 ? perCycle.sublist(perCycle.length - 7) : perCycle,
    severity: sev,
    commonTime: common,
    lastDay: logged.isEmpty ? null : logged.last.day,
  );
}

/// Every symptom she has logged, most frequent first, optionally filtered by [query].
List<(String, int)> loggedSymptoms(Map<int, DayLog> logs, {String query = ''}) {
  final counts = <String, int>{};
  for (final l in logs.values) {
    for (final s in l.symptoms.toSet()) {
      counts[s] = (counts[s] ?? 0) + 1;
    }
  }
  final q = query.trim().toLowerCase();
  final out = [
    for (final e in counts.entries)
      if (q.isEmpty || symptomLabel(e.key).toLowerCase().contains(q)) (e.key, e.value),
  ]..sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : symptomLabel(a.$1).compareTo(symptomLabel(b.$1)));
  return out;
}

/// Tracking sets for health conditions she has added in You → Health. These only bring the
/// relevant symptoms to the top of the logger and group them in Insights. They are what
/// clinicians commonly ask people to track; they are not diagnostic criteria.
class ConditionDiary {
  const ConditionDiary(this.id, this.title, this.symptoms, this.tip);
  final String id;
  final String title;
  final List<String> symptoms;
  final String tip;
}

const List<ConditionDiary> conditionDiaries = [
  ConditionDiary('pcos', 'PMOS (PCOS) diary', ['Acne', 'Extra hair growth', 'Hair loss', 'Weight change', 'Fatigue', 'Low mood'],
      'Cycle length matters most here, so log every period start.'),
  ConditionDiary('endo', 'Endometriosis diary',
      ['Pelvic pain', 'Cramps', 'Pain with bowel movements', 'Pain when peeing', 'Back pain', 'Fatigue', 'Missed school or work'],
      'Rate pain each day and log days missed. Doctors ask about both.'),
  ConditionDiary('fibroids', 'Fibroids diary', ['Clots', 'Heavy flow at night', 'Pelvic pressure', 'Frequent peeing', 'Bloating', 'Fatigue', 'Back pain'],
      'Log flow and flooding on heavy days. It shows how heavy periods are over time.'),
  ConditionDiary('pmdd', 'PMDD diary', ['Low mood', 'Hopeless', 'Anxious', 'Irritable', 'Angry', 'Mood swings', 'Overwhelmed', 'Trouble sleeping'],
      'Log mood every day, not only on bad days, so the timing shows clearly.'),
  ConditionDiary('peri', 'Perimenopause diary', ['Hot flashes', 'Night sweats', 'Trouble sleeping', 'Brain fog', 'Joint pain', 'Vaginal dryness', 'Mood swings'],
      'Log bleeding whenever it happens, even spotting. Gaps are part of the picture.'),
];

/// The diaries that apply: conditions she added, plus perimenopause as a life stage.
List<ConditionDiary> diariesFor(Set<String> conditions, LifeMode mode) => [
      for (final d in conditionDiaries)
        if (conditions.contains(d.id) || (d.id == 'peri' && mode == LifeMode.peri)) d,
    ];
