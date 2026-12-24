/// Plain data types shared by the engine, the rules and the data layer.
/// No Flutter imports: the engine runs and is tested as pure Dart.
library;

enum LifeMode { cycling, teen, pill, ttc, pregnant, postpartum, peri }

/// Hormonal birth control, as far as bleeding goes. A copper IUD has no hormones, so cycles go on
/// and it needs no entry here.
enum HormonalMethod {
  pill('Pill with a break', 'the pill', 'pill-free or placebo days', 'Pill pack'),
  patch('Patch', 'the patch', 'patch-free week', 'Patch cycle'),
  ring('Ring', 'the ring', 'ring-free week', 'Ring cycle'),
  nonStop('Pill, no break', 'pills without a break', null),
  miniPill('Mini-pill', 'the mini-pill', null),
  iud('Hormonal IUD', 'a hormonal IUD', null),
  implant('Implant', 'the implant', null),
  shot('Shot (every 3 months)', 'the shot', null);

  const HormonalMethod(this.label, this.phrase, this.breakName, [this.cycleName = '']);
  final String label;

  /// Fits "on …" and "with …".
  final String phrase;

  /// The hormone-free days that bring a withdrawal bleed, for 28-day methods.
  final String? breakName;

  /// What one 28-day round is called: "Pill pack".
  final String cycleName;

  bool get monthlyBleed => breakName != null;

}

HormonalMethod hormonalMethodFromName(String? name) =>
    HormonalMethod.values.firstWhere((m) => m.name == name, orElse: () => HormonalMethod.pill);

LifeMode lifeModeFromName(String? name) =>
    LifeMode.values.firstWhere((m) => m.name == name, orElse: () => LifeMode.cycling);

enum FlowLevel { none, spotting, light, medium, heavy }

FlowLevel flowFromName(String? name) =>
    FlowLevel.values.firstWhere((f) => f.name == name, orElse: () => FlowLevel.none);

enum Confidence { high, medium, low }

extension ConfidenceLabel on Confidence {
  String get label => switch (this) {
        Confidence.high => 'High',
        Confidence.medium => 'Medium',
        Confidence.low => 'Low',
      };
}

/// One logged day. `moodWeight` is the 0–4 PMDD diary scale
/// (0 None, 1 Mild, 2 Moderate, 3 Heavy, 4 Very heavy).
/// How a logged symptom felt that day. Every field is optional: one tap logs the symptom,
/// details can be added later.
class SymptomDetail {
  const SymptomDetail({this.severity, this.timeOfDay, this.note});

  /// 1 mild, 2 moderate, 3 severe.
  final int? severity;

  /// 'morning', 'afternoon', 'evening', 'night' or 'all day'.
  final String? timeOfDay;
  final String? note;

  bool get isEmpty => severity == null && timeOfDay == null && (note == null || note!.trim().isEmpty);

  @override
  bool operator ==(Object other) =>
      other is SymptomDetail && other.severity == severity && other.timeOfDay == timeOfDay && other.note == note;

  @override
  int get hashCode => Object.hash(severity, timeOfDay, note);
}

const List<String> severityLabels = ['Mild', 'Moderate', 'Severe'];
const List<String> timesOfDay = ['morning', 'afternoon', 'evening', 'night', 'all day'];

class DayLog {
  const DayLog({
    required this.day,
    this.flow = FlowLevel.none,
    this.flooding = false,
    this.pain = 0,
    this.missedActivity = false,
    this.moodWeight,
    this.selfHarm = false,
    this.symptoms = const [],
    this.bbt,
    this.lh,
    this.mucus,
    this.pill,
    this.discharge,
    this.sleep,
    this.note,
    this.details = const {},
  });

  final int day;

  /// Optional severity, time of day and note per logged symptom code.
  final Map<String, SymptomDetail> details;
  final FlowLevel flow;
  final bool flooding;
  final int pain;
  final bool missedActivity;
  final int? moodWeight;
  final bool selfHarm;
  final List<String> symptoms;
  final double? bbt;

  /// 'positive' or 'negative'.
  final String? lh;

  /// 'dry', 'sticky', 'creamy', 'watery' or 'egg-white' (egg-white refines ovulation).
  final String? mucus;

  /// 'taken' or 'missed'.
  final String? pill;

  /// Discharge as the user picked it, e.g. "Egg-white" or "Unusual or itchy".
  final String? discharge;

  /// "Under 6 h", "6 to 8 h" or "Over 8 h".
  final String? sleep;
  final String? note;

  /// True when nothing at all is recorded for the day.
  bool get isEmpty =>
      flow == FlowLevel.none &&
      !flooding &&
      pain == 0 &&
      !missedActivity &&
      moodWeight == null &&
      !selfHarm &&
      symptoms.isEmpty &&
      bbt == null &&
      lh == null &&
      mucus == null &&
      pill == null &&
      discharge == null &&
      sleep == null &&
      (note == null || note!.trim().isEmpty);

  /// Light, medium or heavy flow counts as a period day; spotting does not.
  bool get bleeding => flow == FlowLevel.light || flow == FlowLevel.medium || flow == FlowLevel.heavy;

  DayLog copyWith({FlowLevel? flow, bool? flooding}) => DayLog(
        day: day,
        flow: flow ?? this.flow,
        flooding: flooding ?? this.flooding,
        pain: pain,
        missedActivity: missedActivity,
        moodWeight: moodWeight,
        selfHarm: selfHarm,
        symptoms: symptoms,
        bbt: bbt,
        lh: lh,
        mucus: mucus,
        pill: pill,
        discharge: discharge,
        sleep: sleep,
        note: note,
        details: details,
      );
}

class IntimacyEntry {
  const IntimacyEntry({
    required this.day,
    this.protection,
    this.pain = false,
    this.bleeding = false,
    this.libido,
    this.comfort = const [],
    this.methods = const [],
    this.satisfaction,
  });

  final int day;

  /// 'protected', 'unprotected' or 'unsure'.
  final String? protection;
  final bool pain;
  final bool bleeding;

  /// 'High' or 'Low'.
  final String? libido;

  /// Feelings, e.g. Connected, Relaxed, Tender, Anxious.
  final List<String> comfort;

  /// Contraception used, e.g. Condom, Pill.
  final List<String> methods;
  final String? satisfaction;
}

class PillDay {
  const PillDay({required this.day, required this.missed});
  final int day;
  final bool missed;
}

class BbtReading {
  const BbtReading(this.day, this.temp);
  final int day;
  final double temp;
}

/// An inclusive span of engine days.
class DayRange {
  const DayRange(this.lo, this.hi);
  final int lo;
  final int hi;
  int get width => hi - lo;
  bool contains(int day) => day >= lo && day <= hi;
}

/// A predicted window with its most likely day.
class PredictedWindow extends DayRange {
  const PredictedWindow(super.lo, super.hi, this.mid);
  final int mid;
}

/// The interval between two logged period starts.
class Gap {
  const Gap(this.from, this.to);
  final int from;
  final int to;
  int get len => to - from;
  String get key => '$from-$to';
}

/// A gap excluded from the fit as a probable missed log.
class SkippedGap extends Gap {
  const SkippedGap(super.from, super.to, this.base);

  /// The median (or prior mean) the gap was compared against.
  final double base;
}
