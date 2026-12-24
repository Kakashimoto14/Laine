/// Offline cycle engine: a log-normal model with a conjugate Normal-Inverse-Gamma update on
/// log cycle length (a closed-form two-level hierarchical model), skipped-log detection,
/// multi-signal ovulation refinement and life-stage edge cases.
///
/// It began as a port of the v2.4 prototype (`docs/Laine_blueprint_v2.md`, Section 1). Since
/// v0.14.0 it weights recent cycles more, plays down one-off outliers, narrows as days pass
/// without a period, and learns her own luteal length. `test/accuracy_test.dart` measures it.
/// Pure Dart, no I/O, no network.
library;

import 'dart:math' as math;

import 'dates.dart';
import 'models.dart';
import 'stats.dart';

/// Population prior. Mean cycle 29.3 days follows Bull et al. 2019 (npj Digit Med).
/// The within-person spread priors are product tuning values, to be fitted on beta data.
class Prior {
  static const double mean = 29.3;
  static const double kappa = 1.5;
  static const double alpha = 3;

  /// Ovulation day to the next period. Bull et al. measured a 12.4-day luteal phase, which
  /// starts the day after ovulation.
  static const double ovulationToPeriod = 13;
}

/// Each cycle counts this much of the one after it, so the estimate follows a real change.
const double recencyWeight = 0.85;

/// Two starts closer than this are almost never two cycles (usually spotting or a slip).
const int shortestCycle = 15;

const Map<LifeMode, double> _sigmaByMode = {
  LifeMode.cycling: 0.1,
  LifeMode.ttc: 0.1,
  LifeMode.teen: 0.18,
  LifeMode.peri: 0.22,
  LifeMode.pill: 0.06,
};

/// A skipped-log gap is more than this multiple of the personal median.
const double skipMultiple = 1.6;

class PredictInput {
  const PredictInput({
    required this.today,
    required this.starts,
    this.mode = LifeMode.cycling,
    this.conditions = const {},
    this.confirmedGaps = const {},
    this.packStart,
    this.bbt = const [],
    this.lhPositiveDays = const [],
    this.eggWhiteDays = const [],
    this.method = HormonalMethod.pill,
  });

  final int today;

  /// First day of each logged period (any order, duplicates allowed).
  final List<int> starts;
  final LifeMode mode;

  /// e.g. {'pcos'}
  final Set<String> conditions;

  /// Gap keys the user confirmed as real long cycles.
  final Set<String> confirmedGaps;
  final int? packStart;
  final List<BbtReading> bbt;
  final List<int> lhPositiveDays;
  final List<int> eggWhiteDays;

  /// Only used in [LifeMode.pill].
  final HormonalMethod method;
}

class Fit {
  const Fit(this.mu, this.scale, this.df, this.n);
  final double mu;
  final double scale;
  final double df;
  final int n;
}

class Prediction {
  const Prediction({
    this.paused = false,
    this.needsData = false,
    this.pill = false,
    this.steady = false,
    this.method = HormonalMethod.pill,
    this.pausedReason,
    this.next,
    this.ovulation,
    this.fertile,
    this.confidence = Confidence.low,
    this.reasons = const [],
    this.skipped = const [],
    this.signal,
    this.beyondText,
    this.wide = false,
    this.cycleDay,
    this.typical = 29,
    this.spread = 0,
    this.n = 0,
    this.base = Prior.mean,
    this.anchor,
    this.label = 'Period',
  });

  final bool paused;
  final bool needsData;
  final bool pill;

  /// On a hormonal method with no monthly bleed to forecast (IUD, implant, shot, no-break pills).
  final bool steady;

  /// Which hormonal method, when [pill] or [steady] is true.
  final HormonalMethod method;
  final String? pausedReason;
  final PredictedWindow? next;
  final DayRange? ovulation;

  /// Null in pill mode: the pill stops ovulation, so no fertile window is forecast.
  final DayRange? fertile;
  final Confidence confidence;
  final List<String> reasons;
  final List<SkippedGap> skipped;

  /// 'bbt', 'lh', 'mucus' or null.
  final String? signal;

  /// Set when the period is past the window and a calm note is appropriate.
  final String? beyondText;
  final bool wide;
  final int? cycleDay;
  final int typical;
  final double spread;
  final int n;
  final double base;
  final int? anchor;
  final String label;

  bool get live => !paused && !needsData && next != null;
}

/// Unique sorted start days and the gaps between them.
({List<int> days, List<Gap> gaps}) gapsFrom(List<int> starts) {
  final days = starts.toSet().toList()..sort();
  final gaps = <Gap>[for (var i = 1; i < days.length; i++) Gap(days[i - 1], days[i])];
  return (days: days, gaps: gaps);
}

/// Splits gaps into usable ones and probable missed logs (> 1.6 × personal median,
/// or the population mean until 3 cycles exist). Confirmed gaps are always usable.
({List<Gap> usable, List<SkippedGap> skipped, double base}) splitSkips(
  List<Gap> gaps,
  Set<String> confirmed,
) {
  final base = gaps.length >= 3 ? median(gaps.map((g) => g.len)) : Prior.mean;
  final usable = <Gap>[];
  final skipped = <SkippedGap>[];
  for (final g in gaps) {
    if (g.len < shortestCycle && !confirmed.contains(g.key)) continue;
    if (g.len > skipMultiple * base && !confirmed.contains(g.key)) {
      skipped.add(SkippedGap(g.from, g.to, base));
    } else {
      usable.add(g);
    }
  }
  return (usable: usable, skipped: skipped, base: base);
}

/// How much each cycle counts, oldest first. `mean` favours newer cycles. Both play down a one-off
/// far from the rest (from 4 cycles, when there is a "rest" to compare with). How much someone
/// varies does not go out of date, so `spread` uses every cycle alike.
({List<double> mean, List<double> spread}) cycleWeights(List<int> lengths) {
  final n = lengths.length;
  var typical = List<double>.filled(n, 1);
  if (n >= 4) {
    final mid = math.log(median(lengths));
    final off = [for (final l in lengths) (math.log(l) - mid).abs()];
    final usual = math.max(0.04, 1.4826 * median(off));
    typical = [for (final o in off) math.min(1, 2.5 * usual / math.max(o, 1e-9))];
  }
  return (
    mean: [for (var i = 0; i < n; i++) typical[i] * math.pow(recencyWeight, n - 1 - i)],
    spread: typical,
  );
}

/// Conjugate Normal-Inverse-Gamma update on log cycle lengths, weighted by [cycleWeights].
Fit fit(List<int> lengths, double sigma0) {
  final mu0 = math.log(Prior.mean);
  const k0 = Prior.kappa;
  const a0 = Prior.alpha;
  final b0 = sigma0 * sigma0 * (a0 - 1); // prior mean of the variance = sigma0^2
  final w = cycleWeights(lengths);
  double sum(double Function(int i) f) => [for (var i = 0; i < lengths.length; i++) f(i)].fold(0, (s, v) => s + v);
  double x(int i) => math.log(lengths[i]);
  final n = sum((i) => w.mean[i]);
  final xbar = n > 0 ? sum((i) => w.mean[i] * x(i)) / n : mu0;
  final ss = sum((i) => w.spread[i] * (x(i) - xbar) * (x(i) - xbar));
  final kn = k0 + n;
  final an = a0 + sum((i) => w.spread[i]) / 2;
  final mun = (k0 * mu0 + n * xbar) / kn;
  final bn = b0 + 0.5 * ss + (k0 * n * (xbar - mu0) * (xbar - mu0)) / (2 * kn);
  final scale = math.sqrt((bn * (kn + 1)) / (an * kn));
  return Fit(mun, scale, 2 * an, lengths.length);
}

/// The expected window once [waited] days have passed since the last start with no new period:
/// the same model, with the lengths that did not happen ruled out.
PredictedWindow windowAfter(Fit f, int last, int waited) {
  double below(double length) => tCdf((math.log(length) - f.mu) / f.scale, f.df);
  final gone = math.min(0.999, below(waited - 0.5));
  int reach(double share) {
    var d = waited;
    while (d < waited + 45 && (below(d + 0.5) - gone) / (1 - gone) < share) {
      d++;
    }
    return last + d;
  }

  return PredictedWindow(reach(0.1), reach(0.9), reach(0.5));
}

/// Thermal shift: the first of 3 readings in a row at least 0.2 °C above the highest of the
/// previous 6 (the classic "3 over 6" fertility-awareness rule). One missed morning is fine;
/// readings scattered over weeks are not a shift, so the 6 must fit in 9 days and the 3 in 4.
int? thermalShift(List<BbtReading> readings) {
  final t = [...readings]..sort((a, b) => a.day.compareTo(b.day));
  for (var i = 6; i + 2 < t.length; i++) {
    if (t[i].day - t[i - 6].day > 9 || t[i + 2].day - t[i].day > 3) continue;
    final cover = t.sublist(i - 6, i).map((r) => r.temp).reduce(math.max);
    if ([0, 1, 2].every((k) => t[i + k].temp >= cover + 0.2 - 1e-9)) return t[i].day;
  }
  return null;
}

/// Her own days from ovulation to the next period, learned from finished cycles that had a
/// temperature shift or a positive LH test. Pulled toward the population value, as if that had
/// been seen in two cycles already, so one odd reading cannot move it far.
({double days, int cycles}) ovulationToPeriod(List<int> starts, List<BbtReading> bbt, List<int> lh) {
  var sum = 2 * Prior.ovulationToPeriod;
  var n = 0;
  for (final g in gapsFrom(starts).gaps) {
    final shift = thermalShift([for (final r in bbt) if (r.day >= g.from && r.day < g.to) r]);
    final tests = [for (final d in lh) if (d >= g.from && d < g.to) d];
    final ov = shift != null ? shift - 1 : (tests.isEmpty ? null : tests.reduce(math.min) + 1);
    if (ov == null) continue;
    final days = g.to - ov;
    if (days < 8 || days > 18) continue; // a misread signal, not a luteal phase
    sum += days;
    n++;
  }
  return (days: sum / (n + 2), cycles: n);
}

String _days(int n) => n == 1 ? '1 day' : '$n days';

Prediction predict(PredictInput s) {
  final today = s.today;
  final mode = s.mode;

  if (mode == LifeMode.pregnant || mode == LifeMode.postpartum) {
    return Prediction(
      paused: true,
      pausedReason: mode == LifeMode.pregnant
          ? 'Cycle predictions are paused during pregnancy.'
          : 'Predictions are paused until your period comes back. After birth, and while breastfeeding, this can take weeks to months.',
    );
  }

  if (mode == LifeMode.pill && !s.method.monthlyBleed) {
    return Prediction(
      paused: true,
      steady: true,
      method: s.method,
      anchor: s.method == HormonalMethod.shot ? s.packStart : null,
      pausedReason: 'Period predictions are off, because bleeding on ${s.method.phrase} does not follow a monthly cycle.',
    );
  }

  final g = gapsFrom(s.starts);
  if (g.days.isEmpty) return const Prediction(needsData: true);
  final last = g.days.last;

  if (mode == LifeMode.pill) {
    var start = s.packStart ?? last;
    while (start + 28 <= today) {
      start += 28;
    }
    return Prediction(
      pill: true,
      method: s.method,
      anchor: start,
      cycleDay: today - start + 1,
      next: PredictedWindow(start + 21, start + 27, start + 23),
      label: 'Withdrawal bleed',
      confidence: Confidence.high,
      fertile: null,
      reasons: [
        'You are on ${s.method.phrase}, so bleeding in your ${s.method.breakName} is a withdrawal bleed, not a period.',
        'Ovulation and fertile-window forecasts are turned off because ${s.method.phrase} works by stopping ovulation.',
      ],
    );
  }

  final split = splitSkips(g.gaps, s.confirmedGaps);
  final pcos = s.conditions.contains('pcos');
  final wide = mode == LifeMode.teen || mode == LifeMode.peri || pcos;
  final sigma0 = pcos ? 0.22 : (_sigmaByMode[mode] ?? 0.1);
  final lens = split.usable.map((x) => x.len).toList();
  final f = fit(lens, sigma0);
  final t = tq(0.9, f.df); // 80% predictive interval
  final lo = math.exp(f.mu - t * f.scale);
  final hi = math.exp(f.mu + t * f.scale);
  final mid = math.exp(f.mu);
  var next = PredictedWindow(last + jsRound(lo), last + jsRound(hi), last + jsRound(mid));
  final reasons = <String>[];

  if (lens.isEmpty) {
    reasons.add('With no full cycles logged yet, this range uses typical cycles. It narrows as you log.');
  } else {
    reasons.add(
        'Based on ${lens.length} logged ${lens.length == 1 ? 'cycle' : 'cycles'}, your typical cycle is about ${jsRound(mid)} days.');
  }
  if (lens.length >= 2) {
    final prev = fit(lens.sublist(0, lens.length - 1), sigma0);
    final shift = jsRound(math.exp(f.mu) - math.exp(prev.mu));
    final lastLen = lens.last;
    if (shift.abs() >= 1) {
      reasons.add(
          'Your last cycle was $lastLen days, so the range moved ${shift > 0 ? 'later' : 'earlier'} by about ${_days(shift.abs())}.');
    }
  }
  if (split.skipped.isNotEmpty) {
    reasons.add(
        'A ${split.skipped.first.len}-day gap looks like a missed log, so it is not counted in your average until you confirm it.');
  }
  if (wide) {
    reasons.add(mode == LifeMode.teen
        ? 'In the first few years after a first period, cycles often vary. That is normal, so the range is wider.'
        : mode == LifeMode.peri
            ? 'Cycles often change in perimenopause, so the range is wider and we will not send late reminders.'
            : 'Cycles can vary more with PCOS, so the range is wider on purpose.');
  }

  // Ovulation and fertile window from the calendar alone: 12 to 14 days before the period, moved
  // by her own luteal length once past temperature or LH logs have shown it.
  final curStart = last;
  final own = ovulationToPeriod(g.days, s.bbt, s.lhPositiveDays);
  final late = jsRound(own.days - Prior.ovulationToPeriod);
  if (own.cycles > 0 && mode != LifeMode.teen) {
    reasons.add(
        'In ${own.cycles} past ${own.cycles == 1 ? 'cycle' : 'cycles'} with temperature or LH logs, your period came about ${jsRound(own.days)} days after ovulation. Laine uses that.');
  }
  var ov = DayRange(next.lo - 14 - late, next.hi - 12 - late);
  var fertile = DayRange(ov.lo - 5, ov.hi);
  String? signal;
  final lh = s.lhPositiveDays.where((d) => d >= curStart).toList();
  final muc = s.eggWhiteDays.where((d) => d >= curStart).toList();
  final shiftDay = thermalShift(s.bbt.where((r) => r.day >= curStart).toList());

  if (shiftDay != null) {
    final o = shiftDay - 1;
    ov = DayRange(o - 1, o);
    fertile = DayRange(o - 5, shiftDay + 2);
    next = PredictedWindow(o + 11 + late, o + 15 + late, o + 13 + late);
    signal = 'bbt';
    reasons.add(
        'Your temperature rose on ${fmtDay(shiftDay)}, which suggests ovulation happened around ${fmtDay(o)}. Both ranges tightened.');
  } else if (lh.isNotEmpty) {
    final l = lh.reduce(math.min);
    ov = DayRange(l, l + 2);
    fertile = DayRange(l - 5, l + 2);
    next = PredictedWindow(math.max(next.lo, l + 11 + late), math.min(next.hi, l + 17 + late), l + 14 + late);
    if (next.lo > next.hi) next = PredictedWindow(l + 11 + late, l + 17 + late, l + 14 + late);
    signal = 'lh';
    reasons.add(
        'A positive LH test on ${fmtDay(l)} usually means ovulation within about 1 to 2 days. The fertile window narrowed.');
  } else if (muc.isNotEmpty) {
    final p = muc.reduce(math.max);
    ov = DayRange(p - 1, p + 1);
    fertile = DayRange(p - 5, p + 1);
    signal = 'mucus';
    reasons.add(
        'Clear, stretchy mucus on ${fmtDay(p)} is a sign that ovulation is close. The fertile window narrowed.');
  }

  if (signal == null && mode != LifeMode.teen) {
    reasons.add(
        'Your fertile window is a calendar estimate, so it is wide on purpose. Logging waking temperature or LH tests narrows it.');
  }
  final width = next.hi - next.lo;
  // High: a range of a week or less. Medium: up to ten days.
  var confidence = width <= 6
      ? Confidence.high
      : width <= 9
          ? Confidence.medium
          : Confidence.low;
  if (lens.length < 3 && signal == null) confidence = Confidence.low;

  // Each day without a period rules out the earlier dates, so the range moves with her.
  String? beyond;
  final overdue = today > next.hi;
  if (overdue) {
    final quiet = wide || f.scale > 0.15;
    beyond = quiet
        ? null
        : 'Your period has not started yet. Cycles shift for many reasons, like stress, travel or illness. If you have had unprotected sex, a pregnancy test can help. If it is more than a few weeks late, it is worth checking in with a doctor.';
    confidence = Confidence.low;
  }
  if (today >= next.lo && today > last) {
    if (overdue || signal == null || signal == 'mucus') {
      next = windowAfter(f, last, today - last);
    } else {
      next = PredictedWindow(today, next.hi, math.max(today, next.mid));
    }
    if (!overdue) reasons.add('No period logged yet, so the dates before today are ruled out.');
  }

  return Prediction(
    next: next,
    ovulation: ov,
    fertile: fertile,
    confidence: confidence,
    reasons: reasons,
    skipped: split.skipped,
    signal: signal,
    beyondText: beyond,
    wide: wide,
    cycleDay: today - last + 1,
    typical: jsRound(mid),
    spread: f.scale,
    n: lens.length,
    base: split.base,
    anchor: last,
  );
}

/// The one rule for the second half of a cycle, shared by Today, Partner Mode and the
/// statistics, so they never name different phases for the same day. With a typical cycle of
/// T days, counted from the period start as day 1:
/// - the last 6 days (day > T − 7) are 'premenstrual';
/// - the 5 days before those (T − 11 … T − 7) are 'luteal';
/// - anything earlier returns null (period, follicular or around ovulation; callers decide
///   those from logged bleeding, the predicted fertile window, or the estimate below).
String? latePhase(int cycleDay, int typical) {
  if (cycleDay > typical - 7) return 'premenstrual';
  if (cycleDay > typical - 12) return 'luteal';
  return null;
}

/// Engine phase for pattern statistics, from the cycle day alone (history has no stored
/// fertile windows). Returns 'period', 'follicular', 'ovulation', 'luteal', 'premenstrual'
/// or null. Ovulation is estimated as T − 16 … T − 12, which ends where [latePhase] begins.
String? phaseOf(int day, List<int> starts, int typical) {
  final days = starts.where((d) => d <= day).toList()..sort();
  if (days.isEmpty) return null;
  final cd = day - days.last + 1;
  if (cd <= 5) return 'period';
  final late = latePhase(cd, typical);
  if (late != null) return late;
  if ((cd - (typical - 14)).abs() <= 2) return 'ovulation';
  return 'follicular';
}
