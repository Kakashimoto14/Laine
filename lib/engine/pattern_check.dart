/// Guided Symptom Pattern Check: short, structured question sets for patterns worth raising
/// with an OB-GYN (PCOS-type cycles, endometriosis-type pain, PMDD-type mood, heavy bleeding
/// and low iron). Pre-filled from her own logs, pure Dart and strictly non-diagnostic: it
/// never says "you have X"; it produces questions for her doctor.
library;

import 'models.dart';
import 'rules.dart';

enum PatternKind { pcos, endo, pmdd, heavy }

class PatternQuestion {
  const PatternQuestion(this.id, this.text, this.doctorQuestion);
  final String id;
  final String text;

  /// Added to the report when she answers yes.
  final String doctorQuestion;
}

class PatternCheckDef {
  const PatternCheckDef(this.kind, this.title, this.intro, this.threshold, this.questions);
  final PatternKind kind;
  final String title;
  final String intro;

  /// Yes answers needed before the result says "worth discussing".
  final int threshold;
  final List<PatternQuestion> questions;
}

const String patternDisclaimer = 'Patterns worth discussing with an OB-GYN · Laine never diagnoses';

const List<PatternCheckDef> patternCheckDefs = [
  PatternCheckDef(PatternKind.pcos, 'Cycle & hormone patterns (PCOS-type)', 'Six quick questions about cycle length, skin and hair.', 2, [
    PatternQuestion('longCycles', 'Are your cycles often longer than 35 days, or do you skip periods?',
        'My cycles are often longer than 35 days or I skip periods. What could be causing this?'),
    PatternQuestion('irregular', 'Do your cycle lengths change by more than a week from month to month?',
        'My cycle length varies a lot. Should we check hormones or thyroid?'),
    PatternQuestion('acne', 'Do you have acne that is hard to clear, especially along your jaw?',
        'I have acne that is hard to clear. Could it be hormone-related?'),
    PatternQuestion('hair', 'Have you noticed extra hair growth on your face, chest or belly?',
        'I have noticed extra hair growth. Could we check androgen levels?'),
    PatternQuestion('hairLoss', 'Is the hair on your scalp thinning?', 'My scalp hair is thinning. What could cause this?'),
    PatternQuestion('weight', 'Have you had weight changes that are hard to explain?',
        'I have had weight changes I cannot explain. Is it worth checking blood sugar or hormones?'),
  ]),
  PatternCheckDef(PatternKind.endo, 'Period pain patterns (endometriosis-type)', 'Six quick questions about pain.', 2, [
    PatternQuestion('severe', 'Is your period pain often 7 out of 10 or worse?', 'My period pain is often 7/10 or worse. What can we do about it?'),
    PatternQuestion('missed', 'Does period pain make you miss school, work or plans?',
        'Period pain makes me miss school or work. Could we look for a cause?'),
    PatternQuestion('sexPain', 'Do you have deep pain during or after sex?', 'I have deep pain during or after sex. Could we look into why?'),
    PatternQuestion('bowel', 'Do you have pain with bowel movements or peeing during your period?',
        'I have pain with bowel movements or peeing during my period. Is that worth checking?'),
    PatternQuestion('between', 'Do you have pelvic pain between periods?', 'I have pelvic pain between periods. What could cause it?'),
    PatternQuestion('relief', 'Does pain relief often not help enough?', 'Usual pain relief does not help enough. What other options are there?'),
  ]),
  PatternCheckDef(PatternKind.pmdd, 'Mood before your period (PMDD-type)', 'Five quick questions about mood timing.', 3, [
    PatternQuestion('before', 'Do mood symptoms start in the 1 to 2 weeks before your period?',
        'My mood drops in the 1 to 2 weeks before my period. Could we talk about PMDD?'),
    PatternQuestion('lift', 'Do they ease within a few days after your period starts?',
        'My mood lifts soon after my period starts. Is this pattern worth treating?'),
    PatternQuestion('severe', 'Are they strong enough to affect work, school or relationships?',
        'My premenstrual mood affects work, school or relationships. What support is available?'),
    PatternQuestion('feelings', 'Do you feel hopeless, very anxious, irritable or out of control then?',
        'Before my period I feel hopeless, very anxious or out of control. What can help?'),
    PatternQuestion('cycles', 'Has this happened in most cycles over the past year?',
        'This has happened in most cycles this year. Can we look at my mood diary together?'),
  ]),
  PatternCheckDef(PatternKind.heavy, 'Heavy bleeding & low iron', 'Six quick questions about flow and energy.', 2, [
    PatternQuestion('flooding', 'Do you soak a pad or tampon every 1 to 2 hours on heavy days?',
        'I soak a pad or tampon every 1 to 2 hours on heavy days. Is that too heavy?'),
    PatternQuestion('clots', 'Do you pass clots bigger than a ₱5 coin?', 'I pass clots bigger than a coin. Should we check for fibroids?'),
    PatternQuestion('long', 'Do your periods last more than 7 days?', 'My periods last more than 7 days. What could cause this?'),
    PatternQuestion('night', 'Do you need to change pads during the night?', 'I need to change pads at night. Is my flow heavier than usual?'),
    PatternQuestion('tired', 'Do you often feel tired, dizzy or short of breath?',
        'I often feel tired or dizzy. Could we check my iron (a blood count)?'),
    PatternQuestion('double', 'Do you need a pad and a tampon together?', 'I need double protection on heavy days. Is that a sign of heavy bleeding?'),
  ]),
];

PatternCheckDef patternCheckFor(PatternKind k) => patternCheckDefs.firstWhere((c) => c.kind == k);

/// What the pre-fill reads (all from this phone).
class PatternInputs {
  const PatternInputs({required this.logs, required this.starts, required this.cycleLengths, this.intimacy = const [], required this.pmdd});
  final List<DayLog> logs;
  final List<int> starts;
  final List<int> cycleLengths;
  final List<IntimacyEntry> intimacy;
  final PmddSummary pmdd;
}

/// Answers suggested from her logs, with a short reason she can see. Null means "she decides".
Map<String, (bool, String)> prefillPatternCheck(PatternKind k, PatternInputs i) {
  int days(bool Function(DayLog) f) => i.logs.where(f).length;
  int sym(String s) => days((l) => l.symptoms.contains(s));
  final out = <String, (bool, String)>{};
  void add(String id, bool yes, String why) {
    if (yes) out[id] = (true, why);
  }

  switch (k) {
    case PatternKind.pcos:
      final long = i.cycleLengths.where((l) => l > 35).length;
      add('longCycles', long >= 2, '$long logged cycles were longer than 35 days');
      if (i.cycleLengths.length >= 3) {
        final spread = i.cycleLengths.reduce((a, b) => a > b ? a : b) - i.cycleLengths.reduce((a, b) => a < b ? a : b);
        add('irregular', spread > 9, 'Your cycles varied by $spread days');
      }
      add('acne', sym('Acne') >= 5, 'Acne logged on ${sym('Acne')} days');
      add('hair', sym('Extra hair growth') >= 1, 'Extra hair growth logged');
      add('hairLoss', sym('Hair loss') >= 1, 'Hair loss logged');
      add('weight', sym('Weight change') >= 1, 'Weight change logged');
    case PatternKind.endo:
      final severe = days((l) => l.pain >= 7);
      add('severe', severe >= 2, 'Pain of 7/10 or more logged on $severe days');
      add('missed', days((l) => l.missedActivity) + sym('Missed school or work') >= 1, 'Missed school or work logged');
      add('sexPain', i.intimacy.any((x) => x.pain), 'Pain during sex logged');
      add('bowel', sym('Pain with bowel movements') + sym('Pain when peeing') >= 1, 'Bowel or bladder pain logged');
      final between = days((l) => !l.bleeding && l.symptoms.contains('Pelvic pain'));
      add('between', between >= 2, 'Pelvic pain between periods on $between days');
    case PatternKind.pmdd:
      add('before', i.pmdd.notable, 'Your mood diary is heavier before your period');
      add('lift', i.pmdd.ready && i.pmdd.notable, 'Your mood diary lifts after your period starts');
      add('cycles', i.pmdd.ready && i.pmdd.notable && i.pmdd.cycles >= 2, 'Seen across ${i.pmdd.cycles} cycles');
      const heavy = {'Hopeless', 'Anxious', 'Irritable', 'Angry', 'Overwhelmed'};
      final n = days((l) => l.symptoms.any(heavy.contains));
      add('feelings', n >= 3, 'Strong feelings logged on $n days');
    case PatternKind.heavy:
      add('flooding', days((l) => l.flooding) >= 1, 'Flooding logged');
      add('clots', sym('Clots') >= 1, 'Clots logged on ${sym('Clots')} days');
      add('long', longestBleed(i.logs) > 7, 'Your longest bleed was ${longestBleed(i.logs)} days');
      add('night', sym('Heavy flow at night') >= 1, 'Heavy flow at night logged');
      final tired = sym('Fatigue') + sym('Dizziness');
      add('tired', tired >= 3, 'Tiredness or dizziness logged on $tired days');
  }
  return out;
}

class PatternResult {
  const PatternResult({required this.kind, required this.worthDiscussing, required this.summary, required this.doctorQuestions});
  final PatternKind kind;
  final bool worthDiscussing;
  final String summary;

  /// Added to the 1-page OB-GYN report.
  final List<String> doctorQuestions;
}

PatternResult evaluatePatternCheck(PatternKind k, Map<String, bool> answers) {
  final def = patternCheckFor(k);
  final yes = [for (final q in def.questions) if (answers[q.id] == true) q];
  final worth = yes.length >= def.threshold;
  return PatternResult(
    kind: k,
    worthDiscussing: worth,
    summary: worth
        ? 'Patterns worth discussing with an OB-GYN. You answered yes to ${yes.length} of ${def.questions.length}. Your questions are added to your doctor report.'
        : yes.isEmpty
            ? 'Nothing here stands out right now. Keep logging, and check again any time.'
            : 'A few things to keep an eye on. Keep logging, and mention them at your next check-up.',
    doctorQuestions: worth ? [for (final q in yes) q.doctorQuestion] : const [],
  );
}
