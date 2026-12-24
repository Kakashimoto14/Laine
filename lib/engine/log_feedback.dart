/// The "Laine Check-In" shown right after a log is saved: why she might feel this way today,
/// her own pattern (from this phone's history), two helpful tips, and anything worth checking
/// with a doctor. Deterministic and pure Dart. It never diagnoses or names a condition as hers.
library;

import 'copy.dart';
import 'models.dart';
import 'rules.dart';

const String checkInFooter = 'Based on your logs & cycle science · Not a medical diagnosis';

/// One "Worth checking with a doctor" item.
class CheckInAlert {
  const CheckInAlert({required this.id, required this.title, required this.body, this.crisis = false, this.inReport = false});
  final String id;
  final String title;
  final String body;

  /// Crisis help (shown first, always).
  final bool crisis;

  /// Also added to the OB-GYN report.
  final bool inReport;
}

class CheckIn {
  const CheckIn({required this.why, this.pattern, this.tips = const [], this.alerts = const [], this.askQuery});

  /// "Why you might feel this way".
  final String why;

  /// "Your personal pattern" (only when there is enough history).
  final String? pattern;

  /// "Helpful right now" (at most 2).
  final List<String> tips;

  /// "Worth checking with a doctor" (crisis first).
  final List<CheckInAlert> alerts;

  /// Optional seed query passed when tapping "Ask Laine about this".
  final String? askQuery;

  bool get hasCrisis => alerts.any((a) => a.crisis);
}

/// Everything the check-in looks at. [phase] comes from [uiPhase] for the logged day.
class CheckInInput {
  const CheckInInput({
    required this.log,
    this.intimacy,
    required this.mode,
    this.phase,
    this.pregnancyWeek,
    this.history = const {},
    this.starts = const [],
    this.flags = const [],
    this.method = HormonalMethod.pill,
  });
  final DayLog log;
  final IntimacyEntry? intimacy;
  final LifeMode mode;

  /// Only used in [LifeMode.pill].
  final HormonalMethod method;
  final PhaseInfo? phase;
  final int? pregnancyWeek;

  /// All logs on this phone, by day (used for the personal pattern).
  final Map<int, DayLog> history;
  final List<int> starts;

  /// Active red flags for the logged day ([redFlags]).
  final List<Flag> flags;
}

/// Something worth a check-in only when at least one meaningful thing was logged.
bool isMeaningfulLog(DayLog log, IntimacyEntry? intimacy) => !log.isEmpty || intimacy != null;

const Set<String> _comfortSymptoms = {'Cramps', 'Back pain', 'Pelvic pain', 'Tender belly', 'Fatigue', 'Headache', 'Migraine'};
const Set<String> _pmsSymptoms = {
  'Irritable', 'Bloating', 'Headache', 'Migraine', 'Breast tenderness', 'Anxious', 'Low mood', 'Sad', 'Mood swings', //
  'Tearful', 'Acne', 'Cravings', 'Sensitive', 'Angry', 'Overwhelmed',
};
const Set<String> _lowMood = {'Low mood', 'Sad', 'Tearful', 'Hopeless', 'Lonely', 'Numb', 'Overwhelmed'};
const Set<String> _uplift = {'Energetic', 'Happy', 'Confident', 'Focused', 'Calm'};

CheckIn? buildCheckIn(CheckInInput i) {
  if (!isMeaningfulLog(i.log, i.intimacy)) return null;
  final l = i.log;
  final sym = l.symptoms.toSet();
  final bleedDay = i.phase?.bleedDay;
  final bleeding = l.bleeding || l.flow == FlowLevel.spotting;
  final prolonged = l.bleeding && (bleedDay ?? 0) > prolongedBleedDays;
  final teen = i.mode == LifeMode.teen;

  final alerts = _alerts(i, prolonged, teen);
  final String? askQuery = l.selfHarm
      ? null
      : (i.mode == LifeMode.pregnant && bleeding)
          ? 'pregnancy bleeding warning signs'
          : prolonged || l.flooding
              ? 'heavy bleeding'
              : l.pill == 'missed'
                  ? 'missed birth control pill'
                  : l.symptoms.isNotEmpty
                      ? l.symptoms.first
                      : (l.bleeding ? 'period flow' : null);

  return CheckIn(
    why: _why(i, sym, bleeding, prolonged, teen),
    pattern: _pattern(i, sym),
    tips: _tips(i, sym, bleeding, prolonged, teen),
    alerts: alerts,
    askQuery: askQuery,
  );
}

String _join(Iterable<String> xs) {
  final l = xs.map((x) => x.toLowerCase()).toList();
  if (l.isEmpty) return '';
  if (l.length == 1) return l.first;
  return '${l.sublist(0, l.length - 1).join(', ')} and ${l.last}';
}

String _why(CheckInInput i, Set<String> sym, bool bleeding, bool prolonged, bool teen) {
  final l = i.log;
  final phase = i.phase?.phase;
  if (l.selfHarm) {
    return 'What you are feeling matters, and you deserve support right now. Hormone shifts can make hard feelings heavier, but you never have to carry thoughts of harming yourself alone.';
  }
  if (prolonged) {
    return 'Bleeding for ${i.phase!.bleedDay} days in a row is longer than usual. Common causes, like hormone changes or fibroids, are treatable, and a doctor can help find out why.';
  }
  if (i.mode == LifeMode.pregnant) {
    if (bleeding) {
      return 'Any vaginal bleeding or spotting during pregnancy deserves prompt medical care. Contact your doctor or midwife today, and go to an emergency room right away if bleeding is heavy or you have strong belly or shoulder pain or feel faint.';
    }
    final w = i.pregnancyWeek ?? 0;
    final logged = sym.isEmpty ? 'how you feel' : _join(sym.take(3));
    return w < 14
        ? 'In early pregnancy, rising hCG and progesterone often bring tiredness, nausea and tender breasts. Logging $logged helps you and your care team see your pattern.'
        : w < 28
            ? 'In the middle stretch of pregnancy, your growing uterus and changing circulation can bring backaches, heartburn or headaches. Logging $logged helps you notice changes.'
            : 'Late in pregnancy, your body is preparing for birth, so back aches, swelling and broken sleep are common. Notice changes in how you feel and in your baby’s movements.';
  }
  if (i.mode == LifeMode.postpartum) {
    return 'Your body is healing after birth while hormones settle and sleep is short. Tiredness and big feelings are common, and both deserve care.';
  }
  if (i.mode == LifeMode.pill && !i.method.monthlyBleed) {
    return bleeding ? methodBleeding(i.method) : 'On ${i.method.phrase}, symptoms are less tied to cycle days. Logging helps you and your doctor see what changes and when.';
  }
  if (i.mode == LifeMode.pill) {
    return 'On ${i.method.phrase}, hormone levels stay steady, so symptoms are less tied to cycle days. ${l.pill == 'missed' ? 'A missed pill can bring spotting and lowers protection for a while.' : 'Logging helps you see whether anything follows your ${i.method.cycleName.toLowerCase()}.'}';
  }
  if (bleeding && (i.phase?.bleedDay ?? 1) <= 2 && (sym.intersection(_comfortSymptoms).isNotEmpty || l.pain > 0)) {
    return 'On the first days of your period, prostaglandins make your uterus squeeze to shed its lining. That is what causes ${_join(sym.intersection(_comfortSymptoms).take(2).isEmpty ? ['cramps'] : sym.intersection(_comfortSymptoms).take(2))}, and lower hormones can sap energy.';
  }
  if (bleeding) {
    return teen
        ? 'Your body is shedding the lining of your uterus. Cramps, tiredness and mood changes are common on period days, and they usually ease as bleeding lightens.'
        : 'Your uterus is shedding its lining while estrogen and progesterone are at their lowest. Energy and mood often lift as bleeding eases and estrogen rises again.';
  }
  if (l.mucus == 'egg-white' || l.lh == 'positive') {
    final sign = l.mucus == 'egg-white' ? 'Clear, stretchy discharge' : 'A positive LH test';
    return teen
        ? '$sign is a normal sign that your hormones are rising in the middle of your cycle.'
        : '$sign is a sign estrogen is peaking and ovulation is likely within a day or two. Your most fertile days are now.';
  }
  final pms = sym.intersection(_pmsSymptoms);
  if ((phase == UiPhase.premenstrual || phase == UiPhase.luteal) && pms.isNotEmpty) {
    return 'In the days before a period, estrogen and progesterone drop. That dip can bring ${_join(pms.take(3))}. It is a real body change, not something you are imagining.';
  }
  if (phase == UiPhase.luteal && (sym.contains('Fatigue') || sym.contains('Trouble sleeping'))) {
    return 'After ovulation, progesterone rises and your body temperature goes up slightly, which can make you sleepier or more tired than usual.';
  }
  if ((phase == UiPhase.follicular || phase == UiPhase.fertile) && sym.intersection(_uplift).isNotEmpty) {
    return 'Estrogen is rising in this part of your cycle, which often brings clearer energy and lighter moods. Feeling ${_join(sym.intersection(_uplift).take(2))} fits that.';
  }
  if (sym.intersection(_lowMood).isNotEmpty) {
    return 'Low moods can follow sleep, stress and hormone shifts. If they last most days for two weeks or more, whatever your cycle day, they deserve care.';
  }
  if (i.intimacy != null && (i.intimacy!.pain || i.intimacy!.bleeding)) {
    return 'Pain or bleeding with sex often comes from dryness, friction or tension. It is common and usually treatable.';
  }
  return 'Every log helps Laine learn when things tend to show up for you, so your predictions and patterns get sharper.';
}

/// Days within the "before your period" window (the 5 days before each start).
bool _isPre(int d, List<int> starts) => starts.any((s) => d >= s - 5 && d < s);
bool _isPeriodWindow(int d, List<int> starts) => starts.any((s) => d >= s && d < s + 5);

/// "Matches your rhythm — headaches show up 3.8x more often for you in the days before your period."
String? _pattern(CheckInInput i, Set<String> sym) {
  final starts = [...i.starts]..sort();
  if (starts.length < 3 || sym.isEmpty) return null;
  final first = starts.first, last = starts.last;
  String? best;
  var bestRatio = 0.0;
  for (final s in sym) {
    var pre = 0, per = 0, other = 0;
    for (final l in i.history.values) {
      if (l.day < first || l.day >= last || !l.symptoms.contains(s)) continue;
      if (_isPre(l.day, starts)) {
        pre++;
      } else if (_isPeriodWindow(l.day, starts)) {
        per++;
      } else {
        other++;
      }
    }
    final cycles = starts.length - 1;
    final preDays = cycles * 5, perDays = cycles * 5;
    final otherDays = (last - first) - preDays - perDays;
    if (otherDays <= 0) continue;
    double rate(int n, int days) => n / days;
    final otherRate = other == 0 ? 0.5 / otherDays : rate(other, otherDays);
    for (final (window, n, days) in [('in the days before your period', pre, preDays), ('during your period', per, perDays)]) {
      if (n < 3) continue;
      final ratio = rate(n, days) / otherRate;
      if (ratio >= 1.5 && ratio > bestRatio) {
        bestRatio = ratio;
        final name = s.toLowerCase();
        final plural = name.endsWith('s') ? name : '${name}s';
        final now = window.startsWith('in')
            ? _isPre(i.log.day, starts) || i.phase?.phase == UiPhase.premenstrual
            : i.log.bleeding || i.phase?.phase == UiPhase.period;
        final times = ratio >= 10 ? 'far' : '${ratio.toStringAsFixed(1)}x';
        final noun = _countable.contains(s) ? plural : name;
        best = now
            ? 'Matches your rhythm — $noun ${noun == plural ? 'show' : 'shows'} up $times more often for you $window.'
            : 'Your pattern: $noun ${noun == plural ? 'show' : 'shows'} up $times more often for you $window.';
      }
    }
  }
  return best;
}

const Set<String> _countable = {'Headache', 'Migraine', 'Cramps', 'Hot flashes', 'Night sweats', 'Chills', 'Cravings', 'Clots'};

const Map<String, String> _tipFor = {
  'Cramps': 'A warm compress on your lower belly for 15–20 minutes can ease cramps.',
  'Pelvic pain': 'A warm compress and resting on your side can ease pelvic aches.',
  'Back pain': 'Warmth on your lower back and gentle stretching can loosen tight muscles.',
  'Headache': 'Drink a glass of water and rest your eyes in a dim, quiet room for a while.',
  'Migraine': 'Rest in a dark, quiet room and drink water; note what helps for your doctor.',
  'Bloating': 'Go easy on salty food, sip water, and try a short walk to ease bloating.',
  'Fatigue': 'A 20-minute rest or an early night helps, and iron-rich food like malunggay or monggo supports energy.',
  'Breast tenderness': 'A soft, supportive bra and less caffeine can make tender breasts more comfortable.',
  'Nausea': 'Small, frequent meals and warm salabat (ginger tea) can settle nausea.',
  'Acne': 'Wash gently twice a day and try not to pick; flare-ups often calm after your period.',
  'Trouble sleeping': 'Keep the same bedtime and put your phone away 30 minutes before sleep.',
  'Irritable': 'Give yourself a short break: slow breaths, a walk, or a few quiet minutes help.',
  'Anxious': 'Try breathing in for 4 counts and out for 6, five times. It calms your body fast.',
  'Low mood': 'Reach out to someone you trust today, even with a short message.',
  'Sad': 'Be gentle with yourself today, and reach out to someone you trust.',
  'Mood swings': 'Regular meals and sleep help keep moods steadier before a period.',
  'Cravings': 'Pair a treat with protein, like nuts or an egg, to keep your energy steady.',
};

List<String> _tips(CheckInInput i, Set<String> sym, bool bleeding, bool prolonged, bool teen) {
  final l = i.log;
  final out = <String>[];
  void add(String t) {
    if (out.length < 2 && !out.contains(t)) out.add(t);
  }

  if (l.selfHarm) add('Stay close to someone you trust, and move away from anything you could use to hurt yourself.');
  if (i.mode == LifeMode.pregnant && bleeding) {
    add('Use a pad (not a tampon) so you can note the amount and color for your doctor or midwife.');
    add('Avoid taking over-the-counter painkillers without checking with your prenatal care team first.');
  }
  if (prolonged || l.flooding) {
    add('Change pads or tampons often and note how fast they fill; it helps your doctor.');
    add(i.mode == LifeMode.pregnant
        ? 'Drink plenty of water and eat pregnancy-safe iron-rich foods like malunggay, monggo, beans or lean meat (avoid liver in pregnancy).'
        : 'Drink plenty of water and eat iron-rich food like malunggay, monggo or liver.');
  }
  if (l.pill == 'missed') add('Take the missed pill as soon as you remember, and check your leaflet for your pill type.');
  if (l.mucus == 'egg-white' && !teen) {
    add(i.mode == LifeMode.ttc
        ? 'This is a good time for sex if you are trying to conceive.'
        : 'If you want to avoid pregnancy, use a condom or skip sex for the next few days.');
  }
  for (final s in l.symptoms) {
    final t = _tipFor[s];
    if (t != null) add(t);
  }
  if (l.pain >= 5 && i.mode != LifeMode.pregnant) {
    add('Pain relief works best taken early; ask a pharmacist which one suits you.');
  }
  if (i.intimacy != null && (i.intimacy!.pain || i.intimacy!.bleeding)) {
    add('A water-based lubricant and going slower can help, and it is always okay to stop.');
  }
  if (bleeding && i.mode != LifeMode.pregnant) add('Warmth, water and rest go a long way on period days.');
  add('Keep logging: a few more days make your patterns clearer.');
  add('A glass of water and a short walk outside can lift your energy.');
  return out;
}

List<CheckInAlert> _alerts(CheckInInput i, bool prolonged, bool teen) {
  final l = i.log;
  final out = <CheckInAlert>[];
  Flag? flag(String id) => i.flags.where((f) => f.id == id).firstOrNull;
  if (l.selfHarm) {
    out.add(const CheckInAlert(
      id: 'crisis',
      crisis: true,
      title: Crisis.title,
      body: Crisis.body,
    ));
  }
  if (i.mode == LifeMode.pregnant && l.flow != FlowLevel.none) {
    out.add(const CheckInAlert(
      id: 'preg_bleed',
      inReport: true,
      title: 'Bleeding during pregnancy needs prompt care',
      body: 'Any vaginal bleeding or spotting during pregnancy should be checked by a doctor or midwife right away. Go to an emergency room immediately if it is heavy, you have strong one-sided belly or shoulder pain, or you feel faint or dizzy.',
    ));
  }
  if (l.flooding) {
    out.add(CheckInAlert(
      id: 'flooding',
      inReport: true,
      title: 'Very heavy bleeding is worth checking',
      body: 'Soaking a pad or tampon every 1 to 2 hours can lower your iron. Please see a doctor soon, and go to an emergency room if you feel faint or dizzy.',
    ));
  }
  if (prolonged) {
    out.add(const CheckInAlert(
      id: 'long',
      inReport: true,
      title: 'Bleeding for more than 7 days',
      body: 'This is worth a check-in with an OB-GYN. Get care today if you soak a pad every hour or feel dizzy.',
    ));
  }
  if (l.pain >= 8 && l.missedActivity) {
    out.add(const CheckInAlert(
      id: 'pain',
      inReport: true,
      title: 'Pain that stops your day deserves care',
      body: 'Period pain that keeps you from school or work is common, but you do not have to live with it. A doctor can talk through options.',
    ));
  }
  final ec = flag('ec');
  if (ec != null && !teen) {
    out.add(CheckInAlert(id: 'ec', title: ec.title, body: ec.body));
  }
  final x = i.intimacy;
  if (x != null && (x.pain || x.bleeding) && flag('dyspareunia') != null) {
    out.add(const CheckInAlert(
      id: 'dyspareunia',
      inReport: true,
      title: 'Pain or bleeding with sex has come up more than once',
      body: 'This is common and often treatable, and worth mentioning to an OB-GYN.',
    ));
  }
  return out;
}
