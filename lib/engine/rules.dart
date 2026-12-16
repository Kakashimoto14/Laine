/// Deterministic, clinician-authorable rules ported from the verified v2.4 prototype:
/// red flags (crisis help always first), Philippines emergency contraception guidance,
/// PMDD mood-diary summary and its doctor-report bullet, pregnancy gating and
/// the logged-items count. Pure Dart.
library;

import 'dart:math' as math;

import 'dates.dart';
import 'models.dart';
import 'predictor.dart';

// ---------------------------------------------------------------------------
// Crisis resources
// ---------------------------------------------------------------------------

class CrisisLine {
  const CrisisLine(this.name, this.numbers);
  final String name;
  final List<String> numbers;
}

class Crisis {
  static const String title = 'You do not have to go through this alone';
  static const String body =
      'If you are thinking about hurting yourself, please reach out now. Talking to someone can help.';

  // Numbers checked Dec 2026 against DOH/NCMH sources. Re-verify every quarter before release.
  // Internal reminder only: never show it in the UI.
  static const List<CrisisLine> lines = [
    CrisisLine('NCMH Crisis Hotline (24/7, free)', ['1553', '0919 057 1553', '0917 899 8727']),
    CrisisLine('Emergency', ['911']),
  ];
}

// ---------------------------------------------------------------------------
// Red flags
// ---------------------------------------------------------------------------

enum FlagLevel { crisis, doctor, info }

class Flag {
  const Flag({
    required this.id,
    required this.level,
    required this.title,
    required this.body,
    this.report = false,
    this.hoursLeft,
  });

  final String id;
  final FlagLevel level;
  final String title;
  final String body;

  /// Added to the doctor report's "Things to ask about".
  final bool report;

  /// Hours remaining in the 5-day emergency contraception window (EC flag only).
  final double? hoursLeft;

  bool get isCrisis => level == FlagLevel.crisis;
}

class RulesInput {
  const RulesInput({
    required this.today,
    required this.mode,
    this.logs = const [],
    this.intimacy = const [],
    this.pills = const [],
    this.fertile,
    this.prediction,
    this.cycleLengths = const [],
    this.monthsSinceLastPeriod = 0,
  });

  final int today;
  final LifeMode mode;
  final List<DayLog> logs;
  final List<IntimacyEntry> intimacy;
  final List<PillDay> pills;
  final DayRange? fertile;
  final Prediction? prediction;

  /// Usable cycle lengths (skipped gaps already removed).
  final List<int> cycleLengths;
  final int monthsSinceLastPeriod;
}

bool _within(int day, int today, int n) => today - day <= n && today - day >= 0;

int longestBleed(List<DayLog> logs) {
  final days = logs.where((l) => l.bleeding).map((l) => l.day).toList()..sort();
  var best = 0, run = 0;
  int? prev;
  for (final d in days) {
    run = prev != null && d - prev == 1 ? run + 1 : 1;
    best = math.max(best, run);
    prev = d;
  }
  return best;
}

/// All active flags. The crisis flag, when present, is always first.
List<Flag> redFlags(RulesInput s) {
  final today = s.today;
  final out = <Flag>[];

  if (s.logs.any((l) => l.selfHarm && _within(l.day, today, 14))) {
    out.add(const Flag(id: 'crisis', level: FlagLevel.crisis, title: Crisis.title, body: Crisis.body));
  }

  if (s.logs.any((l) => l.flooding && _within(l.day, today, 45))) {
    out.add(const Flag(
      id: 'flooding',
      level: FlagLevel.doctor,
      report: true,
      title: 'Very heavy bleeding is worth checking',
      body:
          'Soaking through a pad or tampon every 1 to 2 hours can lower your iron and sometimes has a treatable cause. Please see a doctor soon. Go to an emergency room if you feel faint or dizzy.',
    ));
  }

  final bleedRun = longestBleed(s.logs);
  if (bleedRun > 7) {
    out.add(Flag(
      id: 'long',
      level: FlagLevel.doctor,
      report: true,
      title: 'Your period lasted more than 7 days',
      body: 'Your last bleed ran $bleedRun days. A doctor can help find out why.',
    ));
  }

  if (s.logs.any((l) => l.pain >= 8 && l.missedActivity && _within(l.day, today, 60))) {
    out.add(const Flag(
      id: 'pain',
      level: FlagLevel.doctor,
      report: true,
      title: 'Pain that stops your day deserves care',
      body:
          'Period pain that keeps you from school or work is common, but it is not something you have to live with. A doctor can talk through options.',
    ));
  }

  if (s.mode == LifeMode.peri &&
      s.monthsSinceLastPeriod >= 12 &&
      s.logs.any((l) => l.flow != FlowLevel.none && _within(l.day, today, 30))) {
    out.add(const Flag(
      id: 'pmb',
      level: FlagLevel.doctor,
      report: true,
      title: 'Bleeding after menopause should be checked',
      body:
          'Any bleeding after 12 months without a period should be checked by a doctor. Most causes are not serious, but it is important to rule things out.',
    ));
  }

  // Intimacy: emergency contraception guidance (Philippines-specific, no dosing).
  final recent = s.intimacy.where((x) => _within(x.day, today, 5));
  final missedPill = s.pills.any((p) => p.missed && _within(p.day, today, 7));
  bool inFertile(int d) => s.fertile != null && s.fertile!.contains(d);
  IntimacyEntry? risky;
  for (final x in recent) {
    final unprotected = x.protection == 'unprotected' || x.protection == 'unsure';
    if (unprotected && s.mode != LifeMode.ttc && (missedPill || inFertile(x.day))) {
      risky = x;
      break;
    }
  }
  if (risky != null) {
    final hours = (today - risky.day) * 24.0;
    out.add(Flag(
      id: 'ec',
      level: FlagLevel.info,
      title: 'If you want to avoid pregnancy, there is still time to act',
      body: 'Sex on ${fmtDay(risky.day)} may carry a chance of pregnancy'
          '${missedPill ? ' because a pill was missed' : ' because it fell in your likely fertile days'}. '
          'Emergency contraception works best the sooner it is used, within 3 to 5 days depending on the method. '
          'Dedicated emergency contraceptive pills are not registered in the Philippines, so please talk to a doctor, midwife or family planning clinic today about your options. '
          'A pregnancy test is most accurate from the day your period is due, or 3 weeks after sex.',
      hoursLeft: math.max(0, 120 - hours),
    ));
  }

  final pained = s.intimacy.where((x) => (x.pain || x.bleeding) && _within(x.day, today, 90)).length;
  if (pained >= 2) {
    out.add(const Flag(
      id: 'dyspareunia',
      level: FlagLevel.doctor,
      report: true,
      title: 'Pain or bleeding after sex has come up more than once',
      body:
          'This is common and often treatable. It is a good thing to mention to an OB-GYN. You can add it to your doctor report with one tap.',
    ));
  }

  if ((s.prediction?.n ?? 0) >= 3) {
    final teen = s.mode == LifeMode.teen;
    final outOf = s.cycleLengths.where((l) => teen ? (l < 21 || l > 45) : (l < 24 || l > 38)).length;
    if (outOf >= 2) {
      out.add(Flag(
        id: 'range',
        level: FlagLevel.doctor,
        report: true,
        title: 'Some cycles were outside the usual range',
        body: teen
            ? 'Teen cycles usually fall between 21 and 45 days. Several of yours did not. A doctor can check that everything is fine.'
            : 'Adult cycles usually fall between 24 and 38 days. Several of yours did not. This can have many causes, and a doctor can help.',
      ));
    }
  }

  // Crisis help is always first, whatever order the rules ran in (stable for the rest).
  return [...out.where((f) => f.isCrisis), ...out.where((f) => !f.isCrisis)];
}

// ---------------------------------------------------------------------------
// PMDD mood diary and the doctor report
// ---------------------------------------------------------------------------

class PmddSummary {
  const PmddSummary({this.pre, this.fol, required this.cycles});
  final double? pre;
  final double? fol;
  final int cycles;

  /// At least 2 cycles of daily ratings.
  bool get ready => cycles >= 2;

  /// Premenstrual mean − follicular mean ≥ 1.0 across ≥ 2 cycles.
  bool get notable => ready && pre != null && fol != null && pre! - fol! >= 1.0;
}

PmddSummary pmddSummary(List<DayLog> logs, List<int> starts, int typical) {
  final pre = <int>[], fol = <int>[];
  final cycles = <int>{};
  for (final l in logs) {
    final w = l.moodWeight;
    if (w == null) continue;
    cycles.add(starts.where((s) => s <= l.day).length);
    final ph = phaseOf(l.day, starts, typical);
    if (ph == 'premenstrual') pre.add(w);
    if (ph == 'follicular') fol.add(w);
  }
  double? mean(List<int> a) => a.isEmpty ? null : a.reduce((x, y) => x + y) / a.length;
  return PmddSummary(pre: mean(pre), fol: mean(fol), cycles: cycles.length);
}

/// The doctor report's "Things to ask about": every report-worthy flag, plus the PMDD bullet
/// whenever Insights says the mood pattern is in the report. Never empty while that pattern is notable.
List<String> reportAsks(List<Flag> flags, PmddSummary pmdd) {
  final asks = flags.where((f) => f.report).map((f) => f.title).toList();
  if (pmdd.notable) {
    asks.add('My mood feels noticeably heavier before my period '
        '(mood diary over ${pmdd.cycles} cycles: ${pmdd.pre!.toStringAsFixed(1)} vs ${pmdd.fol!.toStringAsFixed(1)} on a 0–4 scale)');
  }
  return asks;
}

/// The 0–4 mood-weight labels. Values are unchanged from the prototype.
const List<String> moodWeightLabels = ['None', 'Mild', 'Moderate', 'Heavy', 'Very heavy'];

/// Items counted in the logger's "N selected" and the "N logged today" card.
/// v2.4 fix: a mood weight of 0 (None) is not a logged item.
int loggedItemsCount(DayLog log) {
  var n = log.symptoms.length;
  if (log.flow != FlowLevel.none) n++;
  if (log.flooding) n++;
  if (log.selfHarm) n++;
  if (log.moodWeight != null && log.moodWeight! >= 1) n++;
  if (log.pain > 0) n++;
  if (log.bbt != null) n++;
  if (log.lh != null) n++;
  if (log.mucus != null) n++;
  if (log.pill != null) n++;
  return n;
}

// ---------------------------------------------------------------------------
// Pregnancy gating
// ---------------------------------------------------------------------------

int pregnancyWeek(int lmpDay, int today) => (today - lmpDay) ~/ 7;

/// The active kick counter appears from week 24; before that a locked preview is shown.
bool kickCounterUnlocked(int week) => week >= 24;

const List<String> _pregWarnings = [
  'Vaginal bleeding',
  'Severe headache or blurred vision',
  'Sudden swelling of face or hands',
  'Fever',
  'Fluid leaking from the vagina',
  'Fewer baby movements than usual',
  'Severe belly pain',
];

/// "Get care quickly" list. The reduced-movement bullet is gated to week 24+,
/// so it never contradicts the locked kick-counter card.
List<String> pregnancyWarnings(int week) =>
    _pregWarnings.where((w) => kickCounterUnlocked(week) || w != 'Fewer baby movements than usual').toList();

class PregnancyStage {
  const PregnancyStage(this.upTo, this.title, this.notes);
  final int upTo;
  final String title;
  final List<String> notes;
}

const List<PregnancyStage> pregnancyStages = [
  PregnancyStage(13, 'First trimester',
      ['Book your first prenatal visit', 'Take folic acid daily as your doctor advises', 'Nausea and tiredness are common']),
  PregnancyStage(27, 'Second trimester',
      ['You may start to feel movement between weeks 16 and 25', 'Ask about your anomaly scan', 'Keep up prenatal visits']),
  PregnancyStage(42, 'Third trimester', [
    'From about week 28, notice your baby\u2019s usual pattern of movement',
    'Pack a hospital bag',
    'Learn the signs of labor',
  ]),
];

PregnancyStage pregnancyStageFor(int week) =>
    pregnancyStages.firstWhere((s) => week <= s.upTo, orElse: () => pregnancyStages.last);

const List<String> postpartumWarnings = [
  'Soaking a pad in an hour or less',
  'Large clots',
  'Fever or chills',
  'Foul-smelling discharge',
  'Chest pain or trouble breathing',
  'Low mood that lasts more than 2 weeks, or thoughts of harming yourself or your baby',
];

// ---------------------------------------------------------------------------
// Pattern finder
// ---------------------------------------------------------------------------

class SymptomPattern {
  const SymptomPattern(this.symptom, this.phase, this.lift, this.count);
  final String symptom;
  final String phase;
  final double lift;
  final int count;
}

/// Rate of each symptom per engine phase versus its overall rate. A pattern needs a lift of
/// at least 2× and at least 3 occurrences in that phase. Top 4, strongest first.
List<SymptomPattern> patterns(List<DayLog> logs, List<int> starts, int typical) {
  const phases = ['period', 'follicular', 'ovulation', 'premenstrual'];
  final phaseDays = {for (final ph in phases) ph: 0};
  final hits = <String, Map<String, int>>{};
  for (final l in logs) {
    final ph = phaseOf(l.day, starts, typical);
    if (ph == null) continue;
    phaseDays[ph] = phaseDays[ph]! + 1;
    for (final sym in l.symptoms) {
      final h = hits.putIfAbsent(sym, () => {for (final x in phases) x: 0, 'total': 0});
      h[ph] = h[ph]! + 1;
      h['total'] = h['total']! + 1;
    }
  }
  final totalDays = phaseDays.values.fold<int>(0, (a, b) => a + b);
  final total = totalDays == 0 ? 1 : totalDays;
  final found = <SymptomPattern>[];
  hits.forEach((sym, h) {
    if (h['total']! < 3) return;
    for (final ph in phases) {
      if (phaseDays[ph] == 0) continue;
      final lift = h[ph]! / phaseDays[ph]! / (h['total']! / total);
      if (lift >= 2 && h[ph]! >= 3) found.add(SymptomPattern(sym, ph, lift, h[ph]!));
    }
  });
  found.sort((a, b) => b.lift.compareTo(a.lift));
  return found.take(4).toList();
}

// ---------------------------------------------------------------------------
// Cycle starts from logged bleeding (ported from the prototype's fixStarts)
// ---------------------------------------------------------------------------

/// Recomputes period starts after a day's bleeding changes.
List<int> fixStarts(List<int> starts, bool Function(int day) isBleeding, int d, bool bleeding) {
  final set = starts.toSet();
  if (bleeding) {
    final recent = set.any((x) => x < d && d - x <= 7);
    if (!isBleeding(d - 1) && !recent) set.add(d);
    if (set.contains(d + 1) && (isBleeding(d - 1) || set.contains(d) || recent)) set.remove(d + 1);
  } else if (set.contains(d)) {
    set.remove(d);
    if (isBleeding(d + 1)) set.add(d + 1);
  }
  return set.toList()..sort();
}

// ---------------------------------------------------------------------------
// Offline assistant: keyword retrieval over a bundled library. Crisis terms win first.
// ---------------------------------------------------------------------------

class LibraryArticle {
  const LibraryArticle(this.id, this.title, this.tags, this.body);
  final String id;
  final String title;
  final String tags;
  final String body;
}

const String libraryReviewStatus = 'Draft · Pending OB-GYN review';

const List<String> _crisisTerms = [
  'kill myself', 'suicide', 'end my life', 'self harm', 'self-harm', 'hurt myself', 'want to die', //
  'magpakamatay', 'saktan ang sarili',
];

const List<LibraryArticle> healthLibrary = [
  LibraryArticle('cycle', 'What is a normal cycle?', 'cycle normal length regular irregular days 28',
      'Only a small share of cycles are exactly 28 days. For adults, anything from about 24 to 38 days is common, and it is normal for your cycle to change by a few days from month to month.'),
  LibraryArticle('late', 'My period is late. What now?', 'late missed period delay pregnant pregnancy test',
      'Stress, travel, illness, weight change and breastfeeding can all delay a period. If you have had unprotected sex, take a pregnancy test. If your period is more than a few weeks late, or you miss three in a row, see a doctor.'),
  LibraryArticle('heavy', 'How heavy is too heavy?', 'heavy flow bleeding clots soaking pad tampon anemia iron',
      'Soaking through a pad or tampon every 1 to 2 hours, passing clots bigger than a coin, or bleeding longer than 7 days is worth a doctor visit. Heavy periods can lower your iron and leave you tired.'),
  LibraryArticle('cramps', 'Easing period cramps', 'cramps pain dysmenorrhea relief heat painkiller',
      'A warm compress, gentle movement and rest can help. Many people use over-the-counter pain relievers, following the label. Pain that stops your daily life is worth checking with a doctor.'),
  LibraryArticle('pmdd', 'PMS or PMDD?', 'pms pmdd mood sad angry anxious before period depression',
      'PMS is common and mild. PMDD is a severe pattern of mood changes in the week or two before a period that eases once bleeding starts. Doctors often ask for a daily diary over two cycles, which you can keep here.'),
  LibraryArticle('ec', 'Emergency contraception in the Philippines',
      'emergency contraception morning after pill unprotected condom broke missed pill',
      'Emergency contraception works best the sooner it is used, within 3 to 5 days depending on the method. Dedicated emergency pills are not registered in the Philippines, so talk to a doctor or family planning clinic quickly about your options.'),
  LibraryArticle('pill', 'I missed a pill', 'missed pill forgot contraceptive birth control',
      'What to do depends on your pill type and how many you missed. Check your pack leaflet or ask a pharmacist. If you had unprotected sex in the past 5 days, ask about emergency contraception.'),
  LibraryArticle('dysp', 'Pain during sex', 'pain sex intercourse dyspareunia hurts bleeding after sex',
      'Pain or bleeding during or after sex is common and often treatable, from dryness to infections to conditions like endometriosis. It is worth mentioning to an OB-GYN, and you can add it to your doctor report.'),
  LibraryArticle('pcos', 'Signs worth asking about PCOS', 'pcos irregular acne hair weight polycystic',
      'Very irregular or missing periods, acne and extra hair growth together can be signs worth discussing with a doctor. Only a doctor can diagnose PCOS, using your history, an exam and sometimes tests.'),
  LibraryArticle('endo', 'Signs worth asking about endometriosis', 'endometriosis endo pain bowel sex severe cramps',
      'Severe period pain, pain during sex, or pain when using the toilet during your period can be signs worth discussing. Diagnosis often takes years, so bringing a symptom record helps.'),
  LibraryArticle('peri', 'Perimenopause basics', 'perimenopause menopause hot flashes night sweats 40s',
      'Perimenopause usually starts in your 40s and lasts a few years. Cycles change and symptoms like hot flashes and poor sleep are common. Treatments exist, so talk to a doctor if symptoms bother you.'),
  LibraryArticle('first', 'Your first period', 'first period teen puberty menarche pads',
      'First periods often start between ages 9 and 15. Early cycles are often irregular, and that is normal. If you have no period by 15, or bleeding is very heavy, talk to a trusted adult and a doctor.'),
];

const Set<String> _stop = {
  'period', 'periods', 'the', 'and', 'what', 'how', 'why', 'when', 'does', 'did', 'can', 'for', 'with', //
  'are', 'was', 'have', 'has', 'had', 'you', 'your', 'not', 'now', 'this', 'that', 'its', 'about', 'any',
  'get', 'got', 'should', 'there', 'from', 'like', 'feel', 'feeling', 'normal', 'help', 'just', 'too',
  'very', 'really',
};

class AskResult {
  const AskResult({this.crisis = false, this.results = const []});
  final bool crisis;
  final List<LibraryArticle> results;
}

final RegExp _nonWord = RegExp(r'[^a-z0-9]+');

/// Answers from the bundled library. Any crisis phrase returns crisis help instead of articles.
AskResult ask(String question) {
  final text = question.toLowerCase();
  if (_crisisTerms.any(text.contains)) return const AskResult(crisis: true);
  final words = text.split(_nonWord).where((w) => w.length > 2 && !_stop.contains(w)).toList();
  final scored = <(LibraryArticle, int)>[];
  for (final a in healthLibrary) {
    final title = a.title.toLowerCase().split(_nonWord).toSet();
    final tags = a.tags.toLowerCase().split(_nonWord).toSet();
    final score = words.fold<int>(0, (s, w) => s + (title.contains(w) ? 2 : 0) + (tags.contains(w) ? 1 : 0));
    if (score > 0) scored.add((a, score));
  }
  scored.sort((x, y) => y.$2.compareTo(x.$2));
  final top = scored.isEmpty ? 0 : scored.first.$2;
  final cut = top / 2 > 1 ? top / 2 : 1;
  return AskResult(results: scored.where((x) => x.$2 >= cut).take(2).map((x) => x.$1).toList());
}
