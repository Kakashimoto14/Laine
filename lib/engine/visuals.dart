/// Models behind the two interactive visualizers: "See your cycle" (lining, follicle and
/// hormone curves) and "How baby looks now" (weeks 4–40, with Philippine size comparisons).
/// Educational and simplified: curve shapes follow textbook patterns, not her lab values.
library;

import 'dart:math' as math;

double _bump(double x, double mu, double sigma) => math.exp(-math.pow(x - mu, 2) / (2 * sigma * sigma));

/// Ovulation day for a cycle of [length] days (about 14 days before the next period).
int ovulationDayFor(int length) => (length - 14).clamp(8, length - 8);

/// Relative estrogen (0–1) on cycle [day] (1-based) of a [length]-day cycle: a smooth
/// dual-peak curve (late-follicular peak, smaller mid-luteal rise), no kinks.
double estrogenAt(double day, int length) {
  final ov = ovulationDayFor(length).toDouble();
  final luteal = ov + (length - ov) * 0.5;
  final v = 0.1 + 0.88 * _bump(day, ov - 1, 2.6) + 0.36 * _bump(day, luteal, (length - ov) * 0.26);
  return v.clamp(0.0, 1.0);
}

/// Relative progesterone (0–1): low before ovulation, then one smooth luteal bell curve.
double progesteroneAt(double day, int length) {
  final ov = ovulationDayFor(length).toDouble();
  final mu = ov + (length - ov) * 0.5;
  // A wider rise than fall keeps the curve smooth through ovulation (no angular kink).
  final sigma = day < mu ? (length - ov) * 0.32 : (length - ov) * 0.28;
  return (0.06 + 0.94 * _bump(day, mu, sigma)).clamp(0.0, 1.0);
}

/// Uterine lining thickness (0–1): shed during bleeding, rebuilt by estrogen, held by progesterone.
double liningAt(double day, int length, {int periodLength = 5}) {
  if (day <= periodLength) return 1 - 0.75 * (day / periodLength);
  final ov = ovulationDayFor(length).toDouble();
  if (day <= ov) return 0.25 + 0.5 * ((day - periodLength) / (ov - periodLength));
  return math.min(1, 0.75 + 0.25 * ((day - ov) / (length - ov)));
}

/// Follicle growth (0–1) up to ovulation, then 0 (the egg is released).
double follicleAt(double day, int length) {
  final ov = ovulationDayFor(length).toDouble();
  if (day > ov + 0.6) return 0;
  return math.pow((day / ov).clamp(0.0, 1.0), 1.6).toDouble();
}

/// Whether the egg is shown traveling (the day of ovulation and the day after).
bool eggReleasedAt(double day, int length) {
  final ov = ovulationDayFor(length).toDouble();
  return day > ov - 0.4 && day < ov + 1.6;
}

enum CycleVisualMode { cycle, pill, teen }

/// The 6 anatomical keyframes: period, early follicular, late follicular, ovulation,
/// early luteal, late luteal.
const int cycleFrameCount = 6;

/// Continuous keyframe position (0–5) for cycle [day], so scrubbing cross-fades between the
/// two nearest renders. On the pill, only the period and resting-ovary frames are used.
double cycleFrameFor(double day, int length, {CycleVisualMode mode = CycleVisualMode.cycle}) {
  if (mode == CycleVisualMode.pill) return day <= 4 ? 0.0 : (day >= 6 ? 1.0 : (day - 4) / 2);
  final ov = ovulationDayFor(length).toDouble();
  final anchors = <double>[3, (6 + ov - 4) / 2, ov - 2, ov, ov + 4, length - 3.0];
  if (day <= anchors.first) return 0;
  for (var i = 0; i + 1 < anchors.length; i++) {
    final a = anchors[i], b = anchors[i + 1];
    if (day <= b) return i + ((day - a) / (b - a)).clamp(0.0, 1.0);
  }
  return cycleFrameCount - 1.0;
}

/// A tappable anatomical callout pin on one keyframe (positions are fractions of the image).
class VisualCallout {
  const VisualCallout(this.id, this.label, this.text, this.x, this.y);
  final String id;
  final String label;
  final String text;
  final double x;
  final double y;
}

const List<List<VisualCallout>> cycleCallouts = [
  [VisualCallout('shedding', 'Lining shedding', 'The uterus sheds last cycle’s lining, which is your period; prostaglandins make it squeeze, causing cramps.', 0.52, 0.5)],
  [VisualCallout('follicles', 'Early follicles', 'Several tiny follicles start growing in the ovary as estrogen begins to rise.', 0.83, 0.37)],
  [VisualCallout('dominant', 'Dominant follicle', 'One follicle takes the lead and grows large, holding the egg that will be released.', 0.86, 0.36)],
  [VisualCallout('release', 'Ovulation release', 'The mature follicle bursts and releases an egg toward the fallopian tube.', 0.83, 0.33)],
  [VisualCallout('corpus', 'Corpus luteum', 'The empty follicle turns into the corpus luteum, which makes progesterone to thicken the lining.', 0.85, 0.4)],
  [VisualCallout('shift', 'Pre-period shift', 'Without a pregnancy, the corpus luteum shrinks, hormones fall, and the lining gets ready to shed.', 0.55, 0.45)],
];


/// One-sentence live caption for the scrubber position.
String cycleCaption(int day, int length, {CycleVisualMode mode = CycleVisualMode.cycle}) {
  final ov = ovulationDayFor(length);
  if (mode == CycleVisualMode.pill) {
    return day <= 4
        ? 'Day $day · Break-week bleed: the lining sheds because pill hormones paused, not because of ovulation.'
        : 'Day $day · Pill hormones stay steady, so the follicle rests and no egg is released.';
  }
  if (day <= 5) return 'Day $day · Your period: the lining sheds while estrogen and progesterone are low.';
  if (day < ov - 1) return 'Day $day · Estrogen rises, the lining rebuilds and a follicle grows.';
  if (day <= ov + 1) {
    return mode == CycleVisualMode.teen
        ? 'Day $day · Mid-cycle: hormones peak as your body practices its rhythm.'
        : 'Day $day · Ovulation: estrogen peaks and the follicle releases an egg.';
  }
  if (day > length - 6) return 'Day $day · Before your period, both hormones fall, which can bring PMS.';
  return 'Day $day · Progesterone rises and holds the lining ready.';
}

/// One week of the pregnancy visualizer.
class FetalWeek {
  const FetalWeek(this.week, this.fruit, this.lengthCm, this.weightG, this.growing, this.feel, {this.article = 'a'});
  final int week;
  final String fruit;
  final double lengthCm;
  final double weightG;

  /// "Growing this week".
  final String growing;

  /// "What you might feel".
  final String feel;
  final String article;

  String get lengthLabel => lengthCm < 1 ? 'about ${(lengthCm * 10).round()} mm' : 'about ${lengthCm.toStringAsFixed(lengthCm < 10 ? 1 : 0)} cm';
  String get weightLabel => weightG < 1
      ? 'under 1 g'
      : weightG < 1000
          ? 'about ${weightG.round()} g'
          : 'about ${(weightG / 1000).toStringAsFixed(1)} kg';

  /// Silhouette progress 0 (week 4) to 1 (week 40).
  double get t => (week - 4) / 36;
}

// Sizes follow common fetal growth charts (crown–rump length to week 19, crown–heel after).
const List<(String, double, double, String)> _sizes = [
  ('poppy seed', 0.1, 0, 'a'), ('sesame seed', 0.2, 0, 'a'), ('monggo bean', 0.6, 0, 'a'), ('blueberry', 1.3, 0.5, 'a'), //
  ('peanut', 1.6, 1, 'a'), ('grape', 2.3, 2, 'a'), ('calamansi', 3.1, 4, 'a'), ('lanzones', 4.1, 7, 'a'),
  ('rambutan', 5.4, 14, 'a'), ('lemon', 7.4, 23, 'a'), ('dalandan', 8.7, 43, 'a'), ('chico', 10.1, 70, 'a'),
  ('avocado', 11.6, 100, 'an'), ('singkamas', 13, 140, 'a'), ('bell pepper', 14.2, 190, 'a'), ('mango', 15.3, 240, 'a'),
  ('saba banana', 25.6, 300, 'a'), ('carrot', 26.7, 360, 'a'), ('ampalaya', 27.8, 430, 'an'), ('talong', 28.9, 500, 'a'),
  ('corn cob', 30, 600, 'a'), ('cauliflower', 34.6, 660, 'a'), ('head of lettuce', 35.6, 760, 'a'), ('cabbage', 36.6, 875, 'a'),
  ('papaya', 37.6, 1000, 'a'), ('kalabasa', 38.6, 1150, 'a'), ('upo', 39.9, 1300, 'an'), ('coconut', 41.1, 1500, 'a'),
  ('big papaya', 42.4, 1700, 'a'), ('pineapple', 43.7, 1900, 'a'), ('melon', 45, 2100, 'a'), ('honeydew melon', 46.2, 2400, 'a'),
  ('large papaya', 47.4, 2600, 'a'), ('winter melon', 48.6, 2900, 'a'), ('big kalabasa', 49.8, 3100, 'a'),
  ('small watermelon', 50.7, 3300, 'a'), ('watermelon', 51.2, 3500, 'a'),
];

const List<(int, String, String)> _stages = [
  (7, 'The neural tube and a tiny heart are forming; the heart starts beating.', 'Tiredness, tender breasts or a missed period.'),
  (12, 'Arms, legs, fingers and toes take shape, and organs start working.', 'Nausea, tiredness and needing to pee more.'),
  (16, 'Baby can make faces and move, and bones are hardening.', 'More energy for many; nausea often eases.'),
  (20, 'Baby can hear sounds, and you may feel first flutters.', 'A growing bump, backache or round ligament twinges.'),
  (24, 'Lungs are developing and baby has regular sleep and wake times.', 'Movements get stronger; heartburn is common.'),
  (28, 'Eyes can open, and baby gains fat to stay warm.', 'Swollen feet, leg cramps or poorer sleep.'),
  (32, 'Baby practices breathing and gains weight fast.', 'Shortness of breath and practice contractions.'),
  (36, 'Most organs are ready; baby may settle head-down.', 'Pelvic pressure, tiredness and broken sleep.'),
  (40, 'Baby is ready to be born and keeps gaining weight.', 'Pressure, nesting energy and early labor signs.'),
];

FetalWeek fetalWeek(int week) {
  final w = week.clamp(4, 40);
  final (fruit, len, g, article) = _sizes[w - 4];
  final stage = _stages.firstWhere((s) => w <= s.$1);
  return FetalWeek(w, fruit, len, g, stage.$2, stage.$3, article: article);
}

/// Interpolated silhouette parameters for a continuous week value (4–40), for smooth morphing.
class FetalShape {
  const FetalShape({required this.size, required this.headRatio, required this.curl, required this.limbs});

  /// Overall drawn size relative to the womb (0.18–0.9).
  final double size;

  /// Head radius as a share of body length (large early, smaller later).
  final double headRatio;

  /// How tightly curled the body is (1 = tight C-shape).
  final double curl;

  /// Limb length (0 = buds not formed yet, 1 = fully formed).
  final double limbs;
}

FetalShape fetalShapeAt(double week) {
  final t = ((week - 4) / 36).clamp(0.0, 1.0);
  final grow = math.sqrt(t);
  return FetalShape(
    size: 0.18 + 0.72 * grow,
    headRatio: 0.52 - 0.2 * t,
    curl: 1 - 0.35 * t,
    limbs: ((week - 7) / 9).clamp(0.0, 1.0),
  );
}
