/// Partner Mode: what she chooses to share, and the warm, plain-language dashboard her partner
/// sees. Pure Dart. The payload is built from an allowlist, so private notes, intimacy entries,
/// self-harm logs, mood scores, discharge, tests, conditions and the decoy vault can never be
/// serialized, whatever the scopes say.
library;

import 'dart:math' as math;

import 'copy.dart';
import 'dates.dart';
import 'models.dart';
import 'predictor.dart';
import 'visuals.dart';

const int partnerPayloadVersion = 1;

/// What she shares. Each toggle re-encrypts and syncs immediately.
class PartnerScopes {
  const PartnerScopes({this.phase = true, this.mood = true, this.comfort = true, this.pregnancy = true, this.fertile = false});

  /// Current phase and period countdown (on by default).
  final bool phase;

  /// Daily mood and energy context (on by default).
  final bool mood;

  /// Physical comfort signals such as cramps, headache, fatigue (on by default).
  final bool comfort;

  /// Pregnancy week and baby size (shared automatically in Pregnancy mode).
  final bool pregnancy;

  /// Fertile window and ovulation (off by default; opt in when trying to conceive).
  final bool fertile;

  PartnerScopes copyWith({bool? phase, bool? mood, bool? comfort, bool? pregnancy, bool? fertile}) => PartnerScopes(
        phase: phase ?? this.phase,
        mood: mood ?? this.mood,
        comfort: comfort ?? this.comfort,
        pregnancy: pregnancy ?? this.pregnancy,
        fertile: fertile ?? this.fertile,
      );

  Map<String, Object?> toJson() => {'phase': phase, 'mood': mood, 'comfort': comfort, 'pregnancy': pregnancy, 'fertile': fertile};

  static PartnerScopes fromJson(Map<String, Object?>? j) => j == null
      ? const PartnerScopes()
      : PartnerScopes(
          phase: j['phase'] as bool? ?? true,
          mood: j['mood'] as bool? ?? true,
          comfort: j['comfort'] as bool? ?? true,
          pregnancy: j['pregnancy'] as bool? ?? true,
          fertile: j['fertile'] as bool? ?? false,
        );
}

/// 1-tap Care Signals she can send for today.
enum CareSignal { hugs, comfortFood, cramps, lowBattery, great }

extension CareSignalText on CareSignal {
  String get label => switch (this) {
        CareSignal.hugs => 'Extra hugs please',
        CareSignal.comfortFood => 'Craving comfort food',
        CareSignal.cramps => 'Cramps kicking in',
        CareSignal.lowBattery => 'Low battery — quiet time',
        CareSignal.great => 'Feeling great today',
      };
}

CareSignal? careSignalFromName(String? n) => CareSignal.values.where((c) => c.name == n).firstOrNull;

/// Moods and comfort signals that may be shared (exact names from the logger catalog).
const Set<String> shareableMoods = {
  'Calm', 'Happy', 'Energetic', 'Confident', 'Focused', 'Sensitive', 'Irritable', 'Anxious', 'Sad', 'Low mood', //
  'Mood swings', 'Angry', 'Overwhelmed', 'Tearful', 'Brain fog', 'Low motivation', 'Restless', 'Lonely',
};
const Set<String> shareableComfort = {
  'Cramps', 'Back pain', 'Headache', 'Migraine', 'Breast tenderness', 'Bloating', 'Nausea', 'Fatigue', 'Pelvic pain', //
  'Tender belly', 'Sore muscles', 'Joint pain', 'Leg pain', 'Hot flashes', 'Night sweats', 'Trouble sleeping', 'Cravings',
};

/// Everything the payload is built from. Only the real vault ever provides this.
class PartnerSource {
  const PartnerSource({
    required this.mode,
    required this.today,
    required this.prediction,
    required this.starts,
    required this.isBleeding,
    this.todayLog,
    this.lmpDay,
    this.careSignal,
    this.recovering = false,
  });

  /// Recovering after a pregnancy loss: share no pregnancy or phase details at all.
  final bool recovering;
  final LifeMode mode;
  final int today;
  final Prediction prediction;
  final List<int> starts;
  final bool Function(int day) isBleeding;
  final DayLog? todayLog;
  final int? lmpDay;
  final CareSignal? careSignal;
}

/// Builds the only thing that is ever encrypted for the partner. Allowlist only.
Map<String, Object?> buildPartnerPayload(PartnerSource s, PartnerScopes scopes, {DateTime? now}) {
  final p = s.prediction;
  final out = <String, Object?>{
    'v': partnerPayloadVersion,
    'day': s.today,
    'at': (now ?? DateTime.now()).millisecondsSinceEpoch,
    'mode': switch (s.mode) {
      LifeMode.pregnant => 'pregnant',
      LifeMode.postpartum => 'postpartum',
      LifeMode.pill => 'pill',
      LifeMode.peri => 'peri',
      LifeMode.ttc => 'ttc',
      _ => 'cycle',
    },
  };
  if (s.careSignal != null) out['care'] = s.careSignal!.name;
  if (s.recovering) return out;

  if (s.mode == LifeMode.pregnant) {
    if (scopes.pregnancy && s.lmpDay != null) out['week'] = (s.today - s.lmpDay!) ~/ 7;
    return out;
  }
  if (scopes.phase && p.live) {
    if (p.pill) {
      out['phase'] = 'pill';
    } else {
      final u = uiPhase(day: s.today, starts: s.starts, isBleeding: s.isBleeding, p: p);
      if (u.longGap) {
        // A months-long gap has no honest phase: share nothing phase-related.
        return out;
      }
      // Without the fertile scope, the fertile window reads as plain "mid-cycle".
      var phase = u.phase.name;
      if (u.phase == UiPhase.fertile && !scopes.fertile) phase = 'follicular';
      out['phase'] = phase;
      if (u.cycleDay != null) out['cycleDay'] = u.cycleDay;
      if (u.bleedDay != null && s.isBleeding(s.today)) out['bleedDay'] = u.bleedDay;
      out['typical'] = p.typical;
    }
    if (p.next != null) out['next'] = [p.next!.lo, p.next!.hi];
  }
  if (scopes.fertile && p.live && !p.pill && s.mode != LifeMode.teen) {
    if (p.fertile != null) out['fertile'] = [p.fertile!.lo, p.fertile!.hi];
    if (p.ovulation != null) out['ovulation'] = [p.ovulation!.lo, p.ovulation!.hi];
  }
  final l = s.todayLog;
  if (l != null && l.day == s.today) {
    if (scopes.mood) {
      final moods = [for (final x in l.symptoms) if (shareableMoods.contains(x)) x];
      if (moods.isNotEmpty) out['mood'] = moods;
      if (l.symptoms.contains('Energetic')) {
        out['energy'] = 'high';
      } else if (l.symptoms.contains('Fatigue') || l.symptoms.contains('Low motivation')) {
        out['energy'] = 'low';
      }
    }
    if (scopes.comfort) {
      final comfort = [for (final x in l.symptoms) if (shareableComfort.contains(x)) x];
      if (comfort.isNotEmpty) out['comfort'] = comfort;
    }
  }
  return out;
}

/// The partner's view of her day, decoded from a payload. Unknown or missing fields are fine.
class PartnerView {
  const PartnerView({
    required this.day,
    required this.at,
    required this.mode,
    this.phase,
    this.cycleDay,
    this.bleedDay,
    this.typical,
    this.next,
    this.fertile,
    this.week,
    this.mood = const [],
    this.energy,
    this.comfort = const [],
    this.care,
  });

  final int day;
  final DateTime at;
  final String mode;
  final String? phase;
  final int? cycleDay;
  final int? bleedDay;
  final int? typical;
  final DayRange? next;
  final DayRange? fertile;
  final int? week;
  final List<String> mood;
  final String? energy;
  final List<String> comfort;
  final CareSignal? care;

  static DayRange? _range(Object? x) {
    if (x is List && x.length == 2 && x[0] is int && x[1] is int) return DayRange(x[0] as int, x[1] as int);
    return null;
  }

  static List<String> _strings(Object? x) => x is List ? [for (final v in x) if (v is String) v] : const [];

  static PartnerView fromPayload(Map<String, Object?> j) {
    if (j['v'] is! int || (j['v'] as int) > partnerPayloadVersion || j['day'] is! int) {
      throw const FormatException('Unsupported partner update');
    }
    return PartnerView(
      day: j['day']! as int,
      at: DateTime.fromMillisecondsSinceEpoch(j['at'] as int? ?? 0),
      mode: j['mode'] as String? ?? 'cycle',
      phase: j['phase'] as String?,
      cycleDay: j['cycleDay'] as int?,
      bleedDay: j['bleedDay'] as int?,
      typical: j['typical'] as int?,
      next: _range(j['next']),
      fertile: _range(j['fertile']),
      week: j['week'] as int?,
      mood: _strings(j['mood']),
      energy: j['energy'] as String?,
      comfort: _strings(j['comfort']),
      care: careSignalFromName(j['care'] as String?),
    );
  }

  /// Phase as of [today] (the payload's phase moves forward by the days since it was made).
  bool get pregnant => mode == 'pregnant';
}

/// The Live Hero Stage text.
class PartnerHero {
  const PartnerHero(this.title, this.sub, this.tone);
  final String title;
  final String sub;
  final Tone tone;
}

String _days(int n) => n == 1 ? '1 day' : '$n days';

PartnerHero partnerHero(PartnerView v, int today) {
  if (v.pregnant) {
    if (v.week == null) return const PartnerHero('Pregnancy', 'She is sharing her pregnancy with you', Tone.mauve);
    final w = v.week! + (today - v.day) ~/ 7;
    final size = fetalWeek(w.clamp(4, 40));
    return PartnerHero('Week $w', 'Baby is about the size of ${size.article} ${size.fruit}', Tone.mauve);
  }
  if (v.mode == 'postpartum') return const PartnerHero('Recovering after birth', 'Rest, food and help at home matter most', Tone.mauve);
  final next = v.next;
  String countdown() {
    if (next == null) return 'Her next period window is not shared';
    if (today < next.lo) return 'Period likely in ${next.lo - today}–${_days(next.hi - today)}';
    if (today <= next.hi) return 'Period could start any day';
    return 'Her period window has passed';
  }

  if (v.phase == 'pill') return PartnerHero('On the pill', countdown().replaceFirst('Period', 'Break-week bleed'), Tone.rose);
  final phase = partnerPhase(v, today);
  return switch (phase) {
    UiPhase.period => PartnerHero(v.bleedDay != null ? 'Period · Day ${v.bleedDay! + today - v.day}' : 'On her period',
        'Comfort and patience help most today', Tone.rose),
    UiPhase.follicular => PartnerHero('Follicular phase', countdown(), Tone.rose),
    UiPhase.fertile => PartnerHero('Fertile window', countdown(), Tone.sage),
    UiPhase.luteal => PartnerHero('Luteal phase', countdown(), Tone.peach),
    UiPhase.premenstrual => PartnerHero('Late luteal', countdown(), Tone.peach),
    null => PartnerHero(v.next == null ? 'Partner view' : 'Her cycle', countdown(), Tone.rose),
  };
}

/// Her phase today, moved forward from the shared day when the update is a day or two old.
UiPhase? partnerPhase(PartnerView v, int today) {
  if (v.phase == null || v.phase == 'pill') return null;
  final shared = UiPhase.values.where((p) => p.name == v.phase).firstOrNull;
  if (today == v.day || v.cycleDay == null || v.typical == null) return shared;
  final cd = v.cycleDay! + (today - v.day);
  if (v.bleedDay != null && cd <= 5) return UiPhase.period;
  if (v.fertile != null && v.fertile!.contains(today)) return UiPhase.fertile;
  switch (latePhase(cd, v.typical!)) {
    case 'premenstrual':
      return UiPhase.premenstrual;
    case 'luteal':
      return UiPhase.luteal;
  }
  return cd <= 5 ? UiPhase.period : UiPhase.follicular;
}

/// "Why she might feel this way today": warm, zero-jargon biology.
String partnerWhy(PartnerView v, int today) {
  final c = v.comfort.map((x) => x.toLowerCase()).toList();
  final shared = c.isEmpty ? '' : ' She shared ${c.length == 1 ? c.first : '${c.sublist(0, c.length - 1).join(', ')} and ${c.last}'} today.';
  if (v.pregnant) {
    final w = (v.week ?? 0) + (today - v.day) ~/ 7;
    return (w < 14
            ? 'Early pregnancy hormones rise fast, which often brings deep tiredness, nausea and tender breasts. Her body is building a whole support system for the baby.'
            : w < 28
                ? 'In the middle months many people get some energy back, but a growing belly can bring backaches and heartburn. Feeling the baby move is new and big.'
                : 'Late in pregnancy, sleep is harder, the body is heavy and birth is close. Aches, swelling and nerves are all normal now.') +
        shared;
  }
  if (v.mode == 'postpartum') {
    return 'After birth, hormones drop sharply while her body heals and sleep is broken. Tears, worry and exhaustion are common, and they are not a sign she is doing anything wrong.$shared';
  }
  if (v.phase == 'pill') {
    return 'On the pill, hormone levels stay fairly steady, so moods follow sleep, stress and life more than cycle days.$shared';
  }
  return (switch (partnerPhase(v, today)) {
        UiPhase.period =>
          'During a period the uterus squeezes to shed its lining, which causes cramps, and hormones are at their lowest. Low energy and wanting comfort are normal.',
        UiPhase.follicular =>
          'After a period, estrogen rises again. Many people feel more energy, focus and lightness in this part of the cycle.',
        UiPhase.fertile =>
          'Estrogen peaks around ovulation. Many people feel more social and confident now, and some notice a brief one-sided twinge.',
        UiPhase.luteal =>
          'After ovulation, progesterone rises. Some people feel calmer, others sleepier or a little less patient.',
        UiPhase.premenstrual =>
          'Estrogen and progesterone dip before a period, which can lower energy, spark cramps or headaches, and make small stresses feel heavier. It is normal hormone shifts — not about you.',
        null => 'Hormones rise and fall through the month, and that can change energy, comfort and mood from day to day.',
      }) +
      shared;
}

/// "How to support her today": 3 concrete ideas tailored to the phase and Care Signal.
List<String> partnerSupportIdeas(PartnerView v, int today) {
  final out = <String>[];
  void add(String s) {
    if (out.length < 3 && !out.contains(s)) out.add(s);
  }

  switch (v.care) {
    case CareSignal.hugs:
      add('Give her a long hug, no fixing needed.');
    case CareSignal.comfortFood:
      add('Bring her favorite merienda or comfort food, without asking first.');
    case CareSignal.cramps:
      add('Warm up a hot compress or water bottle for her belly.');
    case CareSignal.lowBattery:
      add('Keep things quiet tonight and take one chore off her plate.');
    case CareSignal.great:
      add('Plan something fun together while her energy is up.');
    case null:
      break;
  }
  if (v.comfort.contains('Cramps') || v.comfort.contains('Pelvic pain')) add('Offer a warm compress and her usual pain relief with water.');
  if (v.comfort.contains('Headache') || v.comfort.contains('Migraine')) add('Dim the lights, keep things quiet and bring her water.');
  if (v.comfort.contains('Fatigue') || v.energy == 'low') add('Handle dinner or the dishes so she can rest early.');
  if (v.mood.any((m) => const {'Anxious', 'Overwhelmed', 'Irritable', 'Sad', 'Low mood', 'Tearful'}.contains(m))) {
    add('Ask "Do you want help or just someone to listen?" and go with her answer.');
  }
  if (v.pregnant) {
    add('Join her next prenatal visit, or offer to.');
    add('Keep healthy snacks and water within her reach.');
    add('Take over the heavy lifting and late-night chores.');
  }
  if (v.mode == 'postpartum') {
    add('Take a baby shift so she can sleep for a few hours.');
    add('Check in on her mood, and help her reach a doctor if low days pile up.');
  }
  switch (partnerPhase(v, today)) {
    case UiPhase.period:
      add('Keep pads, water and snacks stocked without being asked.');
      add('Suggest a slow night in: a movie, soup, and no big plans.');
    case UiPhase.premenstrual:
      add('Be extra patient: if things feel tense, it is not about you.');
      add('Have her comfort snacks ready and keep plans flexible.');
    case UiPhase.luteal:
      add('Make room for an early night or a quiet evening.');
    case UiPhase.follicular || UiPhase.fertile:
      add('Plan a walk, a date or something active together.');
    case null:
      break;
  }
  add('Send a kind message in the middle of her day.');
  add('Ask how her day really went, and listen.');
  return out;
}

/// "Coming up next": real milestones from her cycle projection (never an empty placeholder
/// while she is on her period or mid-cycle).
List<String> partnerComingUp(PartnerView v, int today) {
  if (v.pregnant) {
    final w = (v.week ?? 0) + (today - v.day) ~/ 7;
    if (v.week == null) return const [];
    return [
      'Week ${w + 1}: baby about the size of ${fetalWeek((w + 1).clamp(4, 40)).article} ${fetalWeek((w + 1).clamp(4, 40)).fruit}',
      if (w + 2 <= 40) 'Week ${w + 2}: ${fetalWeek(w + 2).growing}',
    ];
  }
  final out = <String>[];
  final phase = partnerPhase(v, today);
  final cd = v.cycleDay == null ? null : v.cycleDay! + (today - v.day);
  final bleed = v.bleedDay == null ? null : v.bleedDay! + (today - v.day);
  if (phase == UiPhase.period && bleed != null) {
    final lo = math.max(1, 4 - bleed), hi = math.max(2, 5 - bleed);
    out.add(bleed >= 5 ? 'Her period should ease any day now' : 'Period likely eases in $lo–$hi days');
  }
  if (cd != null && (phase == UiPhase.period || (phase == UiPhase.follicular && cd < 7))) {
    final days = math.max(1, 7 - cd);
    out.add(days <= 3 ? 'Higher-energy phase begins in a few days' : 'Higher-energy phase begins next week');
  }
  final f = v.fertile;
  if (f != null && f.hi >= today) out.add(f.lo <= today ? 'Fertile window open until ${fmtDay(f.hi)}' : 'Fertile window starts ${fmtDay(f.lo)}');
  final next = v.next;
  if (next != null && next.hi >= today) {
    final pmsLo = next.lo - 5;
    if (next.lo > today) {
      if (pmsLo > today) {
        out.add('PMS window likely starts around ${fmtDay(pmsLo)}');
      } else {
        out.add('PMS days likely now, until her period starts');
      }
      out.add('Next period window starts ${fmtDay(next.lo)}');
    } else {
      out.add('Period window open until ${fmtDay(next.hi)}');
    }
  }
  if (out.isEmpty) out.add(next == null ? 'She has not shared her cycle dates.' : 'Her period window has passed; she may log it soon.');
  return out;
}

/// A short partner guide card.
class PartnerGuide {
  const PartnerGuide(this.title, this.body);
  final String title;
  final String body;
}

/// "Understand her cycle": swipeable mini-guides, 100% offline.
const List<PartnerGuide> partnerGuides = [
  PartnerGuide('The 4 phases',
      'Period (days 1–5), follicular (energy rising), ovulation (mid-cycle) and luteal (the 2 weeks before her period). Each one feels different, and every body is a little different.'),
  PartnerGuide('Cramps & moods',
      'Cramps come from the uterus squeezing, and mood shifts come from hormone dips. Both are real. Heat, rest, food and patience help more than advice.'),
  PartnerGuide('Pregnancy support',
      'Go to check-ups when you can, learn the warning signs together, and take on more at home. Tiredness in early and late pregnancy is deep and real.'),
  PartnerGuide('What helps vs what doesn’t',
      'Helps: listening, warmth, snacks, doing chores unasked. Does not help: "Is it that time of the month?", fixing her feelings, or making plans without asking.'),
];

/// Lock-screen text for the partner's own reminder (always discreet).
const String partnerReminderTitle = 'Reminder';
const String partnerReminderBody = 'Check your notes';
