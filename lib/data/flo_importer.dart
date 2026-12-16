/// "Switch from Flo": a schema-tolerant parser for the data export Flo sends on request
/// (JSON and the plain-text "res.txt"). Runs entirely on the phone; nothing is uploaded.
///
/// Flo has not published this format. The layout read here is the one independent open-source
/// importers agree on (for example flo-export-mcp, MIT):
///   operationalData.cycles[]          {period_start_date, period_end_date, period_intensity, pregnant}
///   operationalData.notes[]           {date, text}
///   point_events_manual_v2[]          {category, subcategory, date, local_date, value}
///     (also seen top level, or under pointEventsManualData)
/// Anything it cannot read is counted, never fatal, so a slightly different export still works.
library;

import 'dart:convert';
import 'dart:math' as math;

import '../engine/catalog.dart';
import '../engine/dates.dart';
import '../engine/models.dart';

class FloImportException implements Exception {
  const FloImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One day of imported history.
class ImportedDay {
  ImportedDay(this.day);
  final int day;
  FlowLevel flow = FlowLevel.none;
  final Set<String> symptoms = {};
  String? discharge;
  String? mucus;
  double? bbt;
  String? lh;
  String? protection;
  String? libido;
  final List<String> notes = [];

  bool get hasSex => protection != null || libido != null;
  bool get hasSymptoms => symptoms.isNotEmpty || discharge != null;
}

/// What a Flo file contains, ready for the preview and the save.
class HistoryImport {
  HistoryImport({required this.source, required this.periods, required this.days, required this.skipped});

  /// 'flo-json', 'flo-txt' or 'quick-tap'.
  final String source;

  /// Period start and end days (inclusive), sorted, non-overlapping.
  final List<DayRange> periods;
  final Map<int, ImportedDay> days;

  /// Things that could not be used, counted by reason.
  final Map<String, int> skipped;

  int get cycles => periods.length < 2 ? 0 : periods.length - 1;
  int get symptomDays => days.values.where((d) => d.hasSymptoms).length;
  int get noteDays => days.values.where((d) => d.notes.isNotEmpty).length;
  int get sexDays => days.values.where((d) => d.hasSex).length;
  int get skippedCount => skipped.values.fold(0, (a, b) => a + b);
  bool get isEmpty => periods.isEmpty && days.isEmpty;

  String get summary =>
      'Found ${periods.length} ${periods.length == 1 ? 'period' : 'periods'}, $symptomDays symptom ${symptomDays == 1 ? 'day' : 'days'}'
      '${noteDays > 0 ? ', $noteDays notes' : ''} — 0 bytes sent online';
}

const int _maxPeriodDays = 20;

/// Period records whose starts are closer than this are one period (no cycle is that short).
const int _samePeriodWithin = 8;

/// Quick-tap: the longest period a pair of taps (first and last day) can describe.
const int quickTapMaxPeriod = 10;

/// Flo's names that differ from Laine's (keys lowercased, without spaces or separators).
const Map<String, String> _symptomNames = {
  'drawingpain': 'Cramps', 'cramps': 'Cramps', 'lowerabdominalpain': 'Cramps', 'abdominalpain': 'Tender belly',
  'headache': 'Headache', 'migraine': 'Migraine', 'acne': 'Acne', 'backache': 'Back pain', 'backpain': 'Back pain',
  'tenderbreasts': 'Breast tenderness', 'breasttenderness': 'Breast tenderness', 'bloating': 'Bloating',
  'fatigue': 'Fatigue', 'tiredness': 'Fatigue', 'nausea': 'Nausea', 'insomnia': 'Trouble sleeping',
  'cravings': 'Cravings', 'diarrhea': 'Diarrhea', 'constipation': 'Constipation', 'dizziness': 'Dizziness',
  'hotflashes': 'Hot flashes', 'nightsweats': 'Night sweats', 'pelvicpain': 'Pelvic pain', 'ovulationpain': 'Ovulation pain',
  'jointpain': 'Joint pain', 'musclepain': 'Sore muscles', 'chills': 'Chills', 'vaginalitching': 'Vaginal itching',
  'vaginaldryness': 'Vaginal dryness', 'calm': 'Calm', 'happy': 'Happy', 'energetic': 'Energetic', 'playful': 'Happy',
  'swings': 'Mood swings', 'moodswings': 'Mood swings', 'irritated': 'Irritable', 'irritable': 'Irritable',
  'angry': 'Angry', 'anxious': 'Anxious', 'sad': 'Sad', 'depressed': 'Low mood', 'apathetic': 'Low motivation',
  'confused': 'Brain fog', 'lowenergy': 'Fatigue', 'sensitive': 'Sensitive', 'confident': 'Confident',
  'focused': 'Focused', 'stressed': 'Stress', 'stress': 'Stress', 'overwhelmed': 'Overwhelmed', 'tearful': 'Tearful',
  'lonely': 'Lonely', 'restless': 'Restless', 'travel': 'Travel', 'illness': 'Illness', 'alcohol': 'Alcohol',
  'exercise': 'Exercise', 'sport': 'Exercise', 'yoga': 'Exercise', 'gym': 'Exercise',
};

/// Flo discharge ("Fluid") names → Laine discharge tile (and mucus type).
const Map<String, (String, String?)> _fluid = {
  'eggwhite': ('Egg-white', 'egg-white'), 'creamy': ('Creamy', 'creamy'), 'sticky': ('Sticky', 'sticky'),
  'watery': ('Watery', 'watery'), 'dry': ('Dry', 'dry'), 'none': ('Dry', 'dry'), 'clumpywhite': ('Unusual or itchy', null),
  'unusual': ('Unusual or itchy', null), 'grey': ('Unusual or itchy', null), 'gray': ('Unusual or itchy', null),
};

String _key(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');

final Set<String> _laineSymptoms = {for (final l in symptomsBySection.values) ...l};

/// "2026-01-03", "2026-01-03 00:00:00.0", "2026-01-03T23:00:00Z", or epoch seconds/ms.
int? floDay(Object? v) {
  if (v is num) {
    final ms = v < 1e11 ? v * 1000 : v;
    if (ms < 631152000000 || ms > 4102444800000) return null;
    return dayOf(DateTime.fromMillisecondsSinceEpoch(ms.toInt(), isUtc: true));
  }
  if (v is! String) return null;
  final m = RegExp(r'^\s*(\d{4})-(\d{2})-(\d{2})').firstMatch(v);
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  final dt = DateTime.utc(y, mo, d);
  if (dt.month != mo) return null;
  return dayOf(dt);
}

FlowLevel? _flow(Object? v) {
  if (v == null) return null;
  return switch (v.toString().trim().toLowerCase()) {
    '0' || 'spotting' => FlowLevel.spotting,
    '1' || 'light' => FlowLevel.light,
    '2' || 'medium' => FlowLevel.medium,
    '3' || 'heavy' => FlowLevel.heavy,
    _ => null,
  };
}

Map<String, dynamic>? _obj(Object? v) => v is Map ? v.cast<String, dynamic>() : null;

/// Reads a Flo export file's text (JSON or TXT). Throws [FloImportException] if it is not one.
HistoryImport parseFloExport(String text, {int? today}) {
  final trimmed = text.trimLeft();
  if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
    final Object? json;
    try {
      json = jsonDecode(trimmed);
    } catch (_) {
      throw const FloImportException('This file is damaged or is not a Flo export.');
    }
    return _parseJson(json, today: today);
  }
  return _parseTxt(text, today: today);
}

class _Builder {
  _Builder(this.today);
  final int? today;
  final Map<int, ImportedDay> days = {};
  final Map<String, int> skipped = {};
  final Map<int, (int, List<FlowLevel?>)> periods = {};

  void skip(String why) => skipped[why] = (skipped[why] ?? 0) + 1;
  ImportedDay at(int d) => days.putIfAbsent(d, () => ImportedDay(d));
  bool future(int d) => today != null && d > today!;

  void period(int? start, int? end, List<FlowLevel?> flow) {
    if (start == null) return skip('period_without_start_date');
    if (future(start)) return skip('future_date');
    var e = end ?? start;
    if (e < start) return skip('period_ends_before_it_starts');
    if (e - start + 1 > _maxPeriodDays) {
      skip('period_longer_than_20_days_truncated');
      e = start + _maxPeriodDays - 1;
    }
    if (periods.containsKey(start)) skip('duplicate_period');
    periods[start] = (e, flow);
  }

  void event(int? day, String category, String sub, Object? value) {
    if (day == null) return skip('event_without_date');
    if (category.isEmpty) return skip('event_without_category');
    if (future(day)) return skip('future_date');
    final c = _key(category), s = _key(sub);
    switch (c) {
      case 'period' || 'menstrualflow' || 'flow':
        final f = _flow(sub) ?? _flow(value);
        if (f == null) return skip('unknown_flow');
        at(day).flow = f;
      case 'fluid' || 'discharge' || 'vaginaldischarge':
        if (s == 'spotting') {
          at(day).flow = at(day).flow == FlowLevel.none ? FlowLevel.spotting : at(day).flow;
          return;
        }
        final f = _fluid[s];
        if (f == null) return skip('unknown_discharge');
        at(day)
          ..discharge = f.$1
          ..mucus = f.$2;
      case 'sex':
        switch (s) {
          case 'sexprotected' || 'protected':
            at(day).protection = 'protected';
          case 'sexunprotected' || 'unprotected':
            at(day).protection = 'unprotected';
          case 'highdrive':
            at(day).libido = 'High';
          case 'lowdrive':
            at(day).libido = 'Low';
          case 'sexnone' || 'neutraldrive' || 'na':
            return;
          default:
            skip('unknown_sex_event');
        }
      case 'sexdrive' || 'libido':
        if (s.contains('high')) at(day).libido = 'High';
        if (s.contains('low')) at(day).libido = 'Low';
      case 'ovulationtest':
        if (s.contains('positive') || s == 'peak' || s == 'high') {
          at(day).lh = 'positive';
        } else if (s.contains('negative') || s == 'low') {
          at(day).lh = 'negative';
        } else {
          skip('unknown_test_result');
        }
      case 'bbt' || 'temperature' || 'basaltemperature':
        final t = value is num ? value.toDouble() : double.tryParse('$value');
        if (t == null || t < 34 || t > 42) return skip('bbt_out_of_range');
        at(day).bbt = t;
      case 'symptom' || 'symptoms' || 'mood' || 'moods' || 'activity' || 'other' || 'energy':
        final name = _symptomNames[s] ?? _laineSymptoms.where((x) => _key(x) == s).firstOrNull;
        if (name == null) {
          if (s == 'everythingfine' || s == 'fine' || s == 'na') return;
          return skip('unknown_${c == 'mood' || c == 'moods' ? 'mood' : 'symptom'}');
        }
        at(day).symptoms.add(name);
      default:
        skip('unsupported_category');
    }
  }

  void note(int? day, String text) {
    if (text.trim().isEmpty) return;
    if (day == null) return skip('note_without_date');
    at(day).notes.add(text.trim());
  }

  HistoryImport build(String source) {
    final starts = periods.keys.toList()..sort();
    // Join records that are really one period: starts less than a week apart, or a record that
    // begins the day after (or during) the previous one. No real cycle is under 8 days, so
    // treating these as separate periods would invent impossible cycles.
    final merged = <(int, int, List<FlowLevel?>)>[];
    for (final s in starts) {
      final (e, flow) = periods[s]!;
      if (merged.isNotEmpty) {
        final (ps, pe, pf) = merged.last;
        if (s - ps < _samePeriodWithin || s <= pe + 1) {
          skip('split_period_joined');
          final end = math.min(math.max(pe, e), ps + _maxPeriodDays - 1);
          final off = s - ps;
          merged[merged.length - 1] = (ps, end, [
            for (var i = 0; i <= end - ps; i++)
              (i < pf.length ? pf[i] : null) ?? (i - off >= 0 && i - off < flow.length ? flow[i - off] : null),
          ]);
          continue;
        }
      }
      merged.add((s, e, flow));
    }
    final ranges = <DayRange>[];
    for (final (s, e, flow) in merged) {
      ranges.add(DayRange(s, e));
      for (var d = s; d <= e; d++) {
        final day = at(d);
        if (day.flow != FlowLevel.none) continue;
        final idx = d - s;
        final f = idx < flow.length ? flow[idx] : null;
        // A period day with no level reads as medium on the first days and light at the end.
        day.flow = f ?? (idx < 3 ? FlowLevel.medium : FlowLevel.light);
      }
    }
    return HistoryImport(source: source, periods: ranges, days: days, skipped: skipped);
  }
}

HistoryImport _parseJson(Object? json, {int? today}) {
  final root = _obj(json);
  if (root == null) throw const FloImportException('This file is not a Flo export.');
  final op = _obj(root['operationalData']);
  final cycles = op?['cycles'];
  final events = op?['point_events_manual_v2'] ?? root['point_events_manual_v2'] ?? _obj(root['pointEventsManualData'])?['point_events_manual_v2'];
  if (cycles is! List && events is! List) {
    throw const FloImportException('This JSON file is not a Flo export. Choose the JSON file from the archive Flo emailed you.');
  }
  final b = _Builder(today);
  for (final raw in cycles is List ? cycles : const []) {
    final c = _obj(raw);
    if (c == null) {
      b.skip('cycle_not_an_object');
      continue;
    }
    final intensity = <FlowLevel?>[];
    Object? pi = c['period_intensity'];
    if (pi is String) {
      try {
        pi = jsonDecode(pi);
      } catch (_) {
        pi = null;
      }
    }
    if (pi is Map) {
      for (final e in pi.entries) {
        final i = int.tryParse('${e.key}');
        final f = _flow(e.value);
        if (i == null || i < 0 || i > _maxPeriodDays || f == null) continue;
        while (intensity.length <= i) {
          intensity.add(null);
        }
        intensity[i] = f;
      }
    }
    b.period(floDay(c['period_start_date']), floDay(c['period_end_date']), intensity);
  }
  for (final raw in events is List ? events : const []) {
    final e = _obj(raw);
    if (e == null) {
      b.skip('event_not_an_object');
      continue;
    }
    final day = floDay(e['local_date']) ?? floDay(e['date']);
    b.event(day, (e['category'] as Object? ?? '').toString().trim(), (e['subcategory'] as Object? ?? '').toString().trim(), e['value']);
  }
  for (final raw in op?['notes'] is List ? op!['notes'] as List : const []) {
    final n = _obj(raw);
    final text = n?['text'];
    if (text is String) b.note(floDay(n?['date']), text);
  }
  return b.build('flo-json');
}

/// res.txt: cycle blocks separated by dashes ("Period start date: 2026-01-03" …), then a
/// "manual events" section with lines like "1 - 2026-01-04 00:00:00 - Symptom - DrawingPain".
HistoryImport _parseTxt(String text, {int? today}) {
  final starts = RegExp(r'Period start date:\s*(\S+)', caseSensitive: false).allMatches(text).toList();
  final manualAt = text.toLowerCase().indexOf('manual events');
  if (starts.isEmpty && manualAt < 0) {
    throw const FloImportException('This file is not a Flo export. Choose the .json or .txt file Flo sent you.');
  }
  final b = _Builder(today);
  final cyclePart = manualAt < 0 ? text : text.substring(0, manualAt);
  for (final block in cyclePart.split(RegExp(r'-{5,}'))) {
    final s = RegExp(r'Period start date:\s*(\S+)', caseSensitive: false).firstMatch(block);
    if (s == null) continue;
    final e = RegExp(r'Period end date:\s*(\S+)', caseSensitive: false).firstMatch(block);
    b.period(floDay(s[1]), floDay(e?[1]), const []);
  }
  if (manualAt >= 0) {
    for (final line in text.substring(manualAt).split('\n')) {
      final parts = line.split(' - ').map((p) => p.trim()).toList();
      if (parts.length < 4) continue;
      final dateAt = parts.indexWhere((p) => floDay(p) != null);
      if (dateAt < 0 || dateAt + 2 >= parts.length) {
        b.skip('event_without_date');
        continue;
      }
      final value = dateAt + 3 < parts.length ? parts[dateAt + 3] : null;
      b.event(floDay(parts[dateAt]), parts[dateAt + 1], parts[dateAt + 2], value);
    }
  }
  return b.build('flo-txt');
}

/// The 30-second "Quick-tap past periods" path: start days plus a usual period length.
/// Turns quick-tap taps into periods. A lone tap is a first day, filled to her usual
/// [periodLength]. More taps within [quickTapMaxPeriod] days of a first day (every day she
/// bled, or just the first and last day) are the same period, kept exactly as tapped. So
/// tapping the 1st, 2nd, 3rd and 4th means one 4-day period, never four overlapping ones.
List<DayRange> quickTapPeriods(Iterable<int> taps, int periodLength, {int? today}) {
  final len = periodLength.clamp(2, 10);
  final sorted = taps.toSet().where((d) => today == null || d <= today).toList()..sort();
  final groups = <List<int>>[];
  for (final d in sorted) {
    if (groups.isNotEmpty && (d - groups.last.first < quickTapMaxPeriod || d - groups.last.last <= 1)) {
      groups.last.add(d);
    } else {
      groups.add([d]);
    }
  }
  final out = <DayRange>[];
  for (var i = 0; i < groups.length; i++) {
    final g = groups[i];
    var hi = g.length == 1 ? g.first + len - 1 : g.last;
    if (i + 1 < groups.length) hi = math.min(hi, groups[i + 1].first - 1);
    if (today != null) hi = math.min(hi, today);
    hi = math.min(hi, g.first + _maxPeriodDays - 1);
    out.add(DayRange(g.first, math.max(hi, g.first)));
  }
  return out;
}

/// Gentle checks on quick-tap results before saving: cycles that look too short or too long.
List<String> quickTapWarnings(List<DayRange> periods) {
  final out = <String>[];
  for (var i = 1; i < periods.length; i++) {
    final gap = periods[i].lo - periods[i - 1].lo;
    if (gap < 18) {
      out.add('Two periods start only $gap days apart (${fmtDay(periods[i - 1].lo)} and ${fmtDay(periods[i].lo)}). Check these dates.');
    }
  }
  for (final p in periods) {
    if (p.hi - p.lo + 1 > 8) out.add('The period from ${fmtDay(p.lo)} is ${p.hi - p.lo + 1} days long. Is that right?');
  }
  return out;
}

HistoryImport quickTapImport(Iterable<int> taps, int periodLength, {int? today}) {
  final b = _Builder(today);
  for (final p in quickTapPeriods(taps, periodLength, today: today)) {
    b.period(p.lo, p.hi, const []);
  }
  return b.build('quick-tap');
}

/// The result of saving an import, for the confirmation toast.
class ImportResult {
  const ImportResult({required this.newDays, required this.mergedDays, required this.newPeriods, required this.duplicatePeriods});
  final int newDays;
  final int mergedDays;
  final int newPeriods;
  final int duplicatePeriods;
}

/// The message sent to Flo support (step 3 of the guide).
const String floExportRequestMessage =
    'Hello Flo team, under my data protection rights I would like to request a full export of my personal data, '
    'including my cycles, period dates, symptoms, moods and notes, in JSON format. Thank you!';
