/// Today-screen copy: the hero (phase eyebrow, headline, countdown, CTA) and "Your body today".
/// US/Philippine English. Draft wording pending OB-GYN review; it never diagnoses.
library;

import 'dart:math' as math;

import 'dates.dart';
import 'models.dart';
import 'predictor.dart';
import 'rules.dart';

enum Tone { rose, sage, peach, mauve }

enum HeroCta { logPeriod, logBleed, editPeriod, logSymptoms }

enum UiPhase { period, follicular, fertile, luteal, premenstrual }

class PhaseInfo {
  const PhaseInfo(this.phase, this.cycleDay, {this.bleedDay, this.longGap = false});
  final UiPhase phase;
  final int? cycleDay;
  final int? bleedDay;

  /// Days since the last logged period are far past any normal cycle ([isLongGap]): the
  /// phase is unknown, so screens say "Long cycle gap" instead of naming a phase.
  final bool longGap;
}

/// True when [cycleDay] is beyond max(45, 1.6 × typical): a missed log or a late cycle, never
/// a believable luteal day.
bool isLongGap(int? cycleDay, int typical) => cycleDay != null && cycleDay > math.max(45, (1.6 * typical).round());

/// Display phase for a day (UI only; the engine's statistics use [phaseOf]).
/// True on days 2–5 of a cycle when only the first day of the period was logged: she is
/// probably still bleeding but has not logged it. Once she has logged two or more days and
/// stopped, the period has ended and this is false.
bool periodLikelyUnlogged(int day, List<int> starts, bool Function(int day) isBleeding) {
  if (isBleeding(day)) return false;
  final before = starts.where((x) => x <= day).toList()..sort();
  if (before.isEmpty) return false;
  final s = before.last;
  final cd = day - s + 1;
  if (cd < 2 || cd > 5) return false;
  var run = 0;
  for (var x = s; x < day && isBleeding(x); x++) {
    run++;
  }
  return run <= 1;
}

PhaseInfo uiPhase({
  required int day,
  required List<int> starts,
  required bool Function(int day) isBleeding,
  required Prediction p,
}) {
  final before = starts.where((x) => x <= day).toList()..sort();
  final s = before.isEmpty ? null : before.last;
  final cd = s == null ? null : day - s + 1;
  if (isBleeding(day)) {
    var n = 0;
    for (var x = day; isBleeding(x); x--) {
      n++;
    }
    return PhaseInfo(UiPhase.period, cd, bleedDay: n);
  }
  final typ = p.typical;
  if (isLongGap(cd, typ)) return PhaseInfo(UiPhase.premenstrual, cd, longGap: true);
  if (p.fertile != null && p.fertile!.contains(day)) return PhaseInfo(UiPhase.fertile, cd);
  switch (cd == null ? null : latePhase(cd, typ)) {
    case 'premenstrual':
      return PhaseInfo(UiPhase.premenstrual, cd);
    case 'luteal':
      return PhaseInfo(UiPhase.luteal, cd);
  }
  if (cd != null && periodLikelyUnlogged(day, starts, isBleeding)) return PhaseInfo(UiPhase.period, cd, bleedDay: cd);
  return PhaseInfo(UiPhase.follicular, cd);
}

const Map<UiPhase, String> _phaseName = {
  UiPhase.period: 'Period',
  UiPhase.follicular: 'Follicular phase',
  UiPhase.fertile: 'Fertile window',
  UiPhase.luteal: 'Luteal phase',
  UiPhase.premenstrual: 'Luteal phase',
};

const Map<UiPhase, Tone> phaseTone = {
  UiPhase.period: Tone.rose,
  UiPhase.follicular: Tone.rose,
  UiPhase.fertile: Tone.sage,
  UiPhase.luteal: Tone.peach,
  UiPhase.premenstrual: Tone.peach,
};

class HeroCopy {
  const HeroCopy({
    required this.tone,
    required this.eyebrow,
    required this.head,
    this.headSuffix,
    required this.sub,
    required this.cta,
    this.pregnancyWeek,
    this.phase,
  });

  final Tone tone;
  final String eyebrow;
  final String head;
  final String? headSuffix;
  final String sub;
  final HeroCta cta;
  final int? pregnancyWeek;
  final PhaseInfo? phase;

  String get ctaLabel => switch (cta) {
        HeroCta.logPeriod => 'Log period',
        HeroCta.logBleed => 'Log bleed',
        HeroCta.editPeriod => 'Edit period',
        HeroCta.logSymptoms => 'Log symptoms',
      };
}

/// Bleeding past this many days in a row is "prolonged": Today and the check-in switch from
/// normal tapering copy to calm check-in guidance.
const int prolongedBleedDays = 7;

/// Trust-pill label under the hero (the pill adds "See how").
String trustLabel(Prediction p, int cyclesUsed) {
  if (p.pill) return '${p.method.cycleName} schedule';
  if (cyclesUsed < 2 || p.confidence == Confidence.low) return 'Learning your rhythm';
  return 'Based on $cyclesUsed cycles';
}

HeroCopy heroFor({
  required LifeMode mode,
  required Prediction p,
  required int day,
  required List<int> starts,
  required bool Function(int day) isBleeding,
  int? lmpDay,
  int? lossDay,
}) {
  // Recovering after a pregnancy loss, before her first period: gentle copy, no "late" talk.
  if (lossDay != null && day >= lossDay && !isBleeding(day) && starts.every((s) => s <= lossDay)) {
    final w = (day - lossDay) ~/ 7 + 1;
    return HeroCopy(
      tone: Tone.mauve,
      eyebrow: 'Recovery · Week $w',
      head: 'Go gently',
      sub: 'Your period usually returns in 4 to 8 weeks. Log it when it comes.',
      cta: HeroCta.logPeriod,
    );
  }
  if (p.needsData) {
    return const HeroCopy(
      tone: Tone.rose,
      eyebrow: 'Welcome to Laine',
      head: 'Log your last period',
      sub: 'Predictions start learning from day one.',
      cta: HeroCta.logPeriod,
    );
  }
  if (p.steady) return _steadyHero(p, day);
  if (p.paused) {
    if (mode == LifeMode.pregnant && lmpDay != null) {
      final w = pregnancyWeek(lmpDay, day);
      final tri = w <= 13
          ? 'First trimester'
          : w <= 27
              ? 'Second trimester'
              : 'Third trimester';
      return HeroCopy(
        tone: Tone.mauve,
        eyebrow: 'Pregnancy · $tri',
        head: 'Week $w',
        headSuffix: ' of 40',
        sub: 'Due around ${fmtDay(lmpDay + 280)} · Cycle predictions paused',
        cta: HeroCta.logSymptoms,
        pregnancyWeek: w,
      );
    }
    return const HeroCopy(
      tone: Tone.rose,
      eyebrow: 'After birth',
      head: 'Recovering gently',
      sub: 'Predictions resume when your period returns',
      cta: HeroCta.logSymptoms,
    );
  }
  final next = p.next!;
  if (p.pill) {
    final cd = day - p.anchor! + 1;
    return HeroCopy(
      tone: Tone.rose,
      eyebrow: '${p.method.cycleName} · Day ${cd > 0 ? cd : '–'}',
      head: 'Bleed around ${fmtDay(next.mid)}',
      sub: day < next.lo
          ? 'in ${next.lo - day}–${next.hi - day} days · Window ${fmtRange(next.lo, next.hi)}'
          : 'Window ${fmtRange(next.lo, next.hi)}',
      cta: HeroCta.logBleed,
    );
  }
  final u = uiPhase(day: day, starts: starts, isBleeding: isBleeding, p: p);
  if (u.longGap && !isBleeding(day)) {
    // Never "Luteal phase · Day 130" and never a months-old window shown as upcoming.
    return HeroCopy(
      tone: Tone.peach,
      eyebrow: 'Long cycle gap · Day ${u.cycleDay}',
      head: mode == LifeMode.peri ? 'A longer gap' : 'Late, or a missed log?',
      // Longer gaps are expected in perimenopause, so no "late" framing there.
      sub: mode == LifeMode.peri
          ? 'Longer gaps are common in perimenopause. Log your period when it comes.'
          : 'Missed logging a period, or having a late cycle?',
      cta: HeroCta.logPeriod,
      phase: u,
    );
  }
  final teenMid = mode == LifeMode.teen && u.phase == UiPhase.fertile;
  final eyebrow = teenMid
      ? 'Mid-cycle · Body adjusting${u.cycleDay != null ? ' · Day ${u.cycleDay}' : ''}'
      : '${_phaseName[u.phase]}${u.cycleDay != null ? ' · Day ${u.cycleDay}' : ''}';
  if (isBleeding(day)) {
    // Say the day once: in the eyebrow ("Day 3 of bleeding"), never again in the headline.
    final long = (u.bleedDay ?? 0) > prolongedBleedDays;
    return HeroCopy(
      tone: Tone.rose,
      eyebrow: 'Day ${u.bleedDay} of bleeding',
      head: long ? 'A longer period' : 'On your period',
      sub: long ? 'Worth a check-in · See below' : 'Log how you feel for sharper dates',
      cta: HeroCta.editPeriod,
      phase: u,
    );
  }
  final sub = day < next.lo
      ? 'Could start in ${next.lo - day}–${next.hi - day} days'
      : day <= next.hi
          ? 'Could start any day · Window ${fmtRange(next.lo, next.hi)}'
          : 'Window was ${fmtRange(next.lo, next.hi)}';
  // Expected period days that are not logged yet: the dates here are an estimate, and the
  // headline is about the NEXT period, so say both plainly (device feedback, v0.7.1).
  final unloggedPeriod = u.phase == UiPhase.period;
  return HeroCopy(
    tone: teenMid ? Tone.sage : phaseTone[u.phase]!,
    eyebrow: unloggedPeriod && u.cycleDay != null ? 'Period · Day ${u.cycleDay} (estimated)' : eyebrow,
    // Two centered lines inside the arc ("Next period\naround Jan 15").
    head: 'Next period\naround ${fmtDay(next.mid)}',
    sub: unloggedPeriod ? "Still bleeding? Log today's flow" : sub,
    cta: HeroCta.logPeriod,
    phase: u,
  );
}

/// Days from one shot to the next, and how late it can be before cover runs out
/// (CDC U.S. Selected Practice Recommendations, 2024).
const int shotEvery = 13 * 7, shotGrace = 14;

/// Methods with no monthly bleed to forecast. Never an invented date: only the next shot, which
/// is counted from the one she entered.
HeroCopy _steadyHero(Prediction p, int day) {
  final m = p.method;
  final last = p.anchor;
  if (m == HormonalMethod.shot && last != null && day >= last) {
    final due = last + shotEvery;
    final left = due - day;
    return HeroCopy(
      tone: Tone.mauve,
      eyebrow: 'On the shot · Week ${(day - last) ~/ 7 + 1}',
      head: left >= 0 ? 'Next shot around ${fmtDay(due)}' : 'Your shot is due',
      sub: left > 0
          ? 'In ${_days(left)}. Shots are 13 weeks apart.'
          : -left <= shotGrace
              ? 'It was due ${fmtDay(due)}. Get it by ${fmtDay(due + shotGrace)} to stay protected.'
              : 'It was due ${fmtDay(due)}. Use condoms, and ask your clinic about the next step.',
      cta: HeroCta.logSymptoms,
    );
  }
  return HeroCopy(
    tone: Tone.mauve,
    eyebrow: 'On ${m.phrase}',
    head: 'Bleeding may not be monthly',
    sub: m == HormonalMethod.shot
        ? 'Add the date of your last shot under You to see when the next one is due.'
        : 'So Laine does not guess a date. Log any bleeding and it keeps count for your doctor.',
    cta: HeroCta.logSymptoms,
  );
}

/// What bleeding tends to do on each method, and when to ask about it.
String methodBleeding(HormonalMethod m) => switch (m) {
      HormonalMethod.iud =>
        'Spotting or irregular bleeding is common for the first 3 to 6 months. After that, periods often get lighter or stop. See a doctor if irregular or heavy bleeding lasts longer than 6 months, or if you cannot feel the threads.',
      HormonalMethod.implant =>
        'Bleeding can be lighter, heavier, longer, irregular or stop altogether, and it can change over time. That is usually not a concern. Ask your clinic if it bothers you.',
      HormonalMethod.shot =>
        'Spotting or light bleeding is common at first, and after a year of shots many people have no periods. Both are usually harmless. Tell your clinic if bleeding is heavy or goes on for long.',
      HormonalMethod.miniPill =>
        'Bleeding on the mini-pill can be irregular, light or stop altogether. Take it at the same time each day, because it leaves less room for a late pill. Tell your clinic if bleeding is heavy or goes on for long.',
      _ =>
        'With no break between packs there is usually no monthly bleed. Spotting is common in the first months and tends to ease. Tell your clinic if bleeding is heavy or goes on for long.',
    };

String methodNote(HormonalMethod m) => m.monthlyBleed
    ? 'Expect a withdrawal bleed in your ${m.breakName}. Fertile days are not shown, because ${m.phrase} stops ovulation.'
    : methodBleeding(m);

/// The three short lines in the middle of the Today dial, for the day she is looking at.
class DialWords {
  const DialWords(this.top, this.big, this.sub);
  final String top, big, sub;
  String get spoken => '$top $big. $sub.';
}

String _days(int n) => n == 1 ? '1 day' : '$n days';

DialWords dialWords({required HeroCopy h, required Prediction p, required int day, required bool bleeding}) {
  final next = p.next!;
  final what = p.pill ? 'bleed' : 'period';
  final u = h.phase;
  if (bleeding && u?.bleedDay != null) {
    return DialWords('Period', 'Day ${u!.bleedDay}', u.bleedDay! > prolongedBleedDays ? 'A longer period' : 'Next one around ${fmtDay(next.mid)}');
  }
  // An earlier cycle: say where the day sits, never count down to a period that has passed.
  if (p.anchor != null && day < p.anchor!) {
    return u?.cycleDay == null
        ? DialWords('Looking back at', fmtDay(day), p.pill ? 'Before this ${p.method.cycleName.toLowerCase()}' : 'Before your first logged period')
        : DialWords('Cycle day', '${u!.cycleDay}', fmtDay(day));
  }
  if (u?.phase == UiPhase.period) return DialWords('Period, estimated', 'Day ${u!.cycleDay}', "Still bleeding? Log today's flow");
  if (day < next.lo) return DialWords(p.pill ? 'Bleed in' : 'Period in', _days(next.mid - day), 'Around ${fmtDay(next.mid)}');
  if (day <= next.hi) return DialWords('Your $what could start', 'Any day', day <= next.mid ? 'Most likely ${fmtDay(next.mid)}' : 'Expected by ${fmtDay(next.hi)}');
  return DialWords('Later than expected', _days(day - next.hi), 'Expected by ${fmtDay(next.hi)}');
}

/// Shown when the gap since the last logged period is far past a normal cycle.
/// Plain reasons a prediction changes, for the "How Laine calculated this" sheet.
List<String> whyEstimateMoves(LifeMode mode, {required int cycles}) => [
      cycles < 3
          ? 'With $cycles logged ${cycles == 1 ? 'cycle' : 'cycles'}, Laine leans on population averages. Each new period teaches it your rhythm.'
          : 'Each new period updates your average and your range.',
      'An unusually short or long cycle widens the window for a while.',
      'Logging an ovulation sign (temperature, LH test or egg-white discharge) can narrow it.',
      if (mode == LifeMode.teen) 'In the first years after a first period, 21 to 45 days is common, so the range stays wide.',
      if (mode == LifeMode.peri) 'In perimenopause cycles often vary more, so the range stays wide.',
    ];

const String longGapCopy =
    'It has been a long time since your last logged period. You may have missed logging one, or your cycle may be late. If you had a period, add it on the Calendar. If not, a pregnancy test (if possible) and a doctor visit after 3 missed months are good next steps.';

/// Shown instead of tapering copy once bleeding runs past [prolongedBleedDays] days.
const String prolongedBleedCopy =
    'Bleeding for more than 7 days is longer than usual, and it is worth a check-in. Rest, drink plenty of water, and note how often your pads or tampons fill up. Share your doctor report with an OB-GYN. Get care today if you soak a pad every hour or feel dizzy.';

/// "Your body today" (teen mode: "Your body is learning").
String bodyCardTitle(LifeMode mode) => mode == LifeMode.teen ? 'Your body is learning' : 'What to expect today';

String bodyToday({required LifeMode mode, required bool needsData, UiPhase? phase, int? bleedDay, int? week, bool longGap = false, HormonalMethod method = HormonalMethod.pill}) {
  if (longGap && mode != LifeMode.pregnant && mode != LifeMode.postpartum && mode != LifeMode.pill) {
    return longGapCopy;
  }
  if (mode == LifeMode.pill && !method.monthlyBleed) return methodBleeding(method);
  if (needsData) {
    return 'Laine learns your rhythm from what you log. Start with the first day of your last period, and predictions begin from there, all on this phone.';
  }
  if (mode == LifeMode.pill) {
    return 'On ${method.phrase}, your hormone levels stay steady and ovulation is usually paused. The bleed in your break week is a withdrawal bleed, not a true period. ${method == HormonalMethod.pill ? 'Taking pills around the same time each day keeps protection steady.' : 'Changing it on time keeps protection steady.'}';
  }
  if (mode == LifeMode.pregnant) {
    final w = week ?? 0;
    if (w < 14) {
      return 'Your body is building the placenta and increasing blood volume. Tiredness, nausea and tender breasts are common early on. Rest whenever you can and keep up with prenatal visits.';
    }
    if (w < 28) {
      return 'Many people feel more energy in this middle stretch. Your baby is growing fast, and you may start to feel small movements. Gentle activity and good sleep help.';
    }
    return 'Your body is preparing for birth. Back aches, swelling and broken sleep are common now. Notice your baby’s usual movement pattern and call your care team if it changes.';
  }
  if (mode == LifeMode.postpartum) {
    return 'Your body is healing after birth. Bleeding (lochia) usually lightens over a few weeks. Rest, fluids and support matter most right now, and low moods deserve care too.';
  }
  if (mode == LifeMode.teen) {
    return switch (phase) {
      UiPhase.period when (bleedDay ?? 1) > prolongedBleedDays =>
        'A period that lasts more than 7 days is longer than usual. Rest, drink water, and keep track of how often you change pads. Tell a trusted adult and see a doctor, today if you soak a pad every hour or feel dizzy.',
      UiPhase.period =>
        'Your period is your body’s monthly reset. Cramps and tiredness are common, and warmth, water and rest can help. If pain stops you doing everyday things, tell a trusted adult.',
      UiPhase.fertile =>
        'Around the middle of your cycle, your hormones rise and fall as your body practices its new rhythm. In the first few years after a first period, cycles often change length, and that is completely normal.',
      UiPhase.luteal =>
        'In the second half of your cycle, some people feel more tired or a little emotional. That is normal, and logging it helps you spot your own pattern.',
      UiPhase.premenstrual =>
        'In the days before a period, mood changes, pimples or a sore tummy are common. Be kind to yourself, and talk to someone you trust if anything worries you.',
      _ =>
        'After your period, many people feel a bit more energy. Your body is still learning its rhythm, so cycles can be shorter or longer for a while, and that is okay.',
    };
  }
  final peri = mode == LifeMode.peri
      ? ' In perimenopause, hormone levels can rise and fall unpredictably, so this can vary more than it used to.'
      : '';
  final text = switch (phase) {
    UiPhase.period => (bleedDay ?? 1) > prolongedBleedDays
        ? prolongedBleedCopy
        : (bleedDay ?? 1) <= 2
            ? 'Your uterus is shedding its lining, helped by prostaglandins, which is what causes cramps. Warmth, rest and gentle movement can help. Low energy today is completely okay.'
            : 'Bleeding usually eases over the next few days as estrogen starts to rise again. Many people notice their energy slowly coming back.',
    UiPhase.follicular =>
      'Estrogen is gently rising as your body prepares for ovulation. Many people feel clearer energy and lighter moods right now.',
    UiPhase.fertile =>
      'Estrogen peaks and an LH surge triggers ovulation around this time. You may notice clear, stretchy discharge or a brief twinge on one side. This is a higher-chance time for pregnancy.',
    UiPhase.luteal =>
      'After ovulation, progesterone rises and your resting temperature goes up slightly. Some people feel calmer and steadier, others a little more tired.',
    UiPhase.premenstrual =>
      'Estrogen and progesterone fall in the days before your period. Bloating, tender breasts or a shorter fuse are common, and they are real, not imagined. Be gentle with yourself.',
    null => 'Your body follows its own rhythm. Logging how you feel helps Laine reflect it back to you.',
  };
  return text + peri;
}

/// The engine's calendar-estimate reason, reworded for the "How Laine calculated this" sheet
/// so it does not repeat the sage callout's nudge (v2.4).
String calcReason(String r) => r.startsWith('Your fertile window is a calendar estimate')
    ? 'Your fertile window is a calendar estimate, so it is wide on purpose: ovulation can shift by several days from one cycle to the next, even when periods are regular.'
    : r;

const String noSignalCallout =
    'No waking temperature or LH tests logged yet — add either under Body & Meds to narrow your fertile window.';

String disclaimer(LifeMode mode) => mode == LifeMode.pregnant
    ? "Educational tracking only. Always follow your OB-GYN or midwife's guidance."
    : 'Laine is not a method of birth control and does not diagnose.';

// ---------------------------------------------------------------------------
// Life stages
// ---------------------------------------------------------------------------

class LifeStageInfo {
  const LifeStageInfo(this.mode, this.name, this.note);
  final LifeMode mode;
  final String name;
  final String note;
}

const List<LifeStageInfo> lifeStages = [
  LifeStageInfo(LifeMode.cycling, 'Cycle tracking', 'Periods, symptoms and patterns'),
  LifeStageInfo(LifeMode.teen, 'First periods', 'Gentler ranges, simpler words, intimacy hidden'),
  LifeStageInfo(LifeMode.pill, 'On hormonal birth control', 'Pill, patch, ring, IUD, implant or shot'),
  LifeStageInfo(LifeMode.ttc, 'Trying to conceive', 'Temperature, LH tests and mucus'),
  LifeStageInfo(LifeMode.pregnant, 'Pregnancy', 'Week by week, kick counter, warning signs'),
  LifeStageInfo(LifeMode.postpartum, 'After birth', 'Bleeding, mood and recovery'),
  LifeStageInfo(LifeMode.peri, 'Perimenopause', 'Symptom score, no late alerts'),
];

String lifeStageName(LifeMode m) => lifeStages.firstWhere((s) => s.mode == m).name;

/// Centered tag shown above page content for non-default life stages.
const Map<LifeMode, String> modeTag = {
  LifeMode.pill: 'Birth control',
  LifeMode.pregnant: 'Pregnancy',
  LifeMode.teen: 'First periods',
  LifeMode.postpartum: 'After birth',
  LifeMode.peri: 'Perimenopause',
  LifeMode.ttc: 'Trying to conceive',
};

// ---------------------------------------------------------------------------
// Pattern explanations ("Cramps tend to show up during your period")
// ---------------------------------------------------------------------------

const Map<String, String> _why = {
  'Headache': 'Falling estrogen before a period is one of the most common headache triggers.',
  'Migraine': 'Many migraines are linked to the drop in estrogen just before bleeding starts.',
  'Bloating': 'Progesterone slows digestion and shifts fluid balance, so bloating often appears before a period.',
  'Cramps': 'Prostaglandins help the uterus shed its lining, and they cause cramps, mostly in the first 1 to 2 days.',
  'Back pain': 'The same prostaglandins behind cramps can send aching into the lower back.',
  'Breast tenderness': 'Progesterone in the second half of the cycle can make breast tissue feel full and tender.',
  'Acne': 'Late in the cycle, androgens are relatively stronger than estrogen, which can trigger breakouts.',
  'Irritable': 'Hormone shifts before a period can affect serotonin, which may make moods feel sharper.',
  'Anxious': 'Falling hormones before a period can make worries feel louder for a few days.',
  'Sensitive': 'Many people feel more emotionally tender as hormones dip before bleeding.',
  'Low mood':
      'A dip in estrogen and serotonin can pull mood down before a period. If it feels heavy, it is worth tracking for your doctor.',
  'Fatigue': 'Progesterone has a gently sedating effect, and blood loss can lower energy too.',
  'Energetic': 'Rising estrogen after your period often brings more energy and motivation.',
  'Happy': 'Estrogen supports feel-good brain chemicals, so many people feel brighter mid-cycle.',
  'Calm': 'Steadier hormones in this phase often bring a calmer baseline.',
  'Cravings': 'Changing hormones and a slightly higher energy need can drive cravings before a period.',
  'Nausea': 'Prostaglandins can affect the gut as well as the uterus, especially early in a period.',
  'Hot flashes': 'Shifting estrogen affects the brain’s temperature control, which can cause hot flashes.',
  'Trouble sleeping': 'Higher body temperature and falling progesterone can make sleep lighter before a period.',
};

const Map<String, String> _phaseWhy = {
  'period': 'Hormones are at their lowest during your period, which can bring this on.',
  'follicular': 'This tends to show up as estrogen rises in the week after your period.',
  'ovulation': 'This often appears around the hormone peak near ovulation.',
  'luteal': 'Progesterone rises after ovulation, which can bring this on.',
  'premenstrual': 'Hormone levels shift in the days before a period, which commonly brings this on.',
};

const Map<String, List<String>> _phaseLead = {
  'period': ['{show} up most during your period', '{tend} to show up during your period'],
  'follicular': ['{show} up most in the week after your period', '{tend} to appear as your period ends'],
  'ovulation': ['{show} up most around ovulation', '{tend} to appear mid-cycle'],
  'luteal': ['{show} up most in the week after ovulation', '{tend} to appear in the second half of your cycle'],
  'premenstrual': ['{show} up most in the days before your period', '{tend} to arrive just before your period'],
};

bool _isPlural(String s) =>
    RegExp(r's$', caseSensitive: false).hasMatch(s) && !RegExp(r'(ness|ous|sis)$', caseSensitive: false).hasMatch(s);

/// Natural phrasing for a pattern card: `lead` follows the symptom name ("Cramps tend to show up
/// during your period"); `why` is a plain-English physiological explanation.
({String lead, String why}) explainPattern(String symptom, String phase, int index) {
  final pl = !symptom.startsWith('tag:') && _isPlural(symptom);
  final lead = _phaseLead[phase]![index % 2]
      .replaceAll('{show}', pl ? 'show' : 'shows')
      .replaceAll('{tend}', pl ? 'tend' : 'tends');
  return (lead: lead, why: _why[symptom] ?? _phaseWhy[phase]!);
}

// ---------------------------------------------------------------------------
// Perimenopause score
// ---------------------------------------------------------------------------

const List<String> periItems = [
  'Hot flashes', 'Night sweats', 'Sleep trouble', 'Low mood', 'Irritability', 'Joint aches', 'Vaginal dryness', //
  'Brain fog', 'Heart racing', 'Bladder changes',
];

/// 0–40: ten items rated 0 (none) to 4 (severe) over the last 30 days. A tracking score, not a diagnosis.
int periScore(Map<String, int> ratings) => periItems.fold<int>(0, (s, k) => s + (ratings[k] ?? 0));
