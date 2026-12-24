// How accurate Laine is, measured on 1,500 simulated people and checked on every build. The cycles
// follow Bull et al. 2019 (npj Digit Med, 612,613 cycles): lengths average about 29 days, the
// follicular phase carries most of the variation, and a person's own cycles vary by about 2 to 3
// days. Some people drift, a few cycles run long and some periods are never logged.
//
// Simulated cycles show whether the ranges are honest and catch regressions. They are not proof of
// accuracy for real people, and the numbers must not be used as a claim about them.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/predictor.dart';
import 'package:laine/engine/stats.dart';
import 'package:laine/engine/track_record.dart';

class _Sim {
  _Sim(int seed) : _r = math.Random(seed);
  final math.Random _r;

  double _normal() => math.sqrt(-2 * math.log(1 - _r.nextDouble())) * math.cos(2 * math.pi * _r.nextDouble());

  /// Cycle lengths with the day of ovulation in each, counted from its start.
  List<({int len, int ov})> person(int n) {
    var follicular = 16.6 + _normal() * 3;
    final luteal = 12.4 + _normal() * 1.5;
    final spread = math.min(9.0, 1.9 * math.exp(_normal() * 0.75));
    final drift = _r.nextDouble() < 0.35 ? (_r.nextBool() ? 1 : -1) * (0.2 + _r.nextDouble() * 0.5) : 0.0;
    return [
      for (var i = 0; i < n; i++)
        () {
          follicular += drift;
          final long = _r.nextDouble() < 0.04 ? 6 + _r.nextDouble() * 14 : 0;
          final ov = math.max(8, follicular + _normal() * spread + long).round();
          return (len: ov + math.max(7, luteal + _normal() * 1.2).round(), ov: ov);
        }(),
    ];
  }

  bool chance(double p) => _r.nextDouble() < p;
}

List<int> _starts(Iterable<int> lens) {
  var d = 0;
  return [0, for (final l in lens) d += l];
}

void main() {
  const people = 1500;

  test('the 80% range holds the real date about 80% of the time, from the first cycles on', () {
    for (final known in [1, 3, 6, 12]) {
      final sim = _Sim(known);
      var hit = 0, off = 0, width = 0;
      for (var i = 0; i < people; i++) {
        final p = sim.person(known + 1);
        final s = _starts(p.take(known).map((c) => c.len));
        final next = predict(PredictInput(today: s.last, starts: s)).next!;
        final real = s.last + p.last.len;
        if (real >= next.lo && real <= next.hi) hit++;
        off += (real - next.mid).abs();
        width += next.hi - next.lo + 1;
      }
      // ignore: avoid_print
      print('$known cycles known: in range ${(100 * hit / people).toStringAsFixed(1)}%, '
          'off by ${(off / people).toStringAsFixed(2)} days, range ${(width / people).toStringAsFixed(1)} days');
      expect(hit / people, inInclusiveRange(0.75, 0.88), reason: 'after $known cycles');
      expect(off / people, lessThan(3.6), reason: 'after $known cycles');
    }
  });

  test('when a period is late, the range moves with the days instead of standing still', () {
    final sim = _Sim(77);
    var hit = 0, off = 0, n = 0;
    for (var i = 0; i < people * 3; i++) {
      final p = sim.person(7);
      final s = _starts(p.take(6).map((c) => c.len));
      final usual = predict(PredictInput(today: s.last, starts: s)).next!.mid - s.last;
      final waited = usual + 4;
      if (p.last.len < waited) continue;
      n++;
      final next = predict(PredictInput(today: s.last + waited, starts: s)).next!;
      expect(next.lo, greaterThanOrEqualTo(s.last + waited));
      final real = s.last + p.last.len;
      if (real <= next.hi) hit++;
      off += (real - next.mid).abs();
    }
    // The v0.13.0 engine was right 52% of the time here, and off by 7.2 days.
    // ignore: avoid_print
    print('4 days late: in range ${(100 * hit / n).toStringAsFixed(1)}%, off by ${(off / n).toStringAsFixed(2)} days ($n people)');
    expect(hit / n, greaterThan(0.70));
    expect(off / n, lessThan(4.2));
  });

  test('after cycles change length for good, the estimate follows within a few cycles', () {
    final sim = _Sim(5);
    var off = 0, even = 0;
    for (var i = 0; i < people; i++) {
      final shift = sim.chance(0.5) ? 5 : -4;
      final lens = [for (final (k, c) in sim.person(10).indexed) k < 6 ? c.len : c.len + shift];
      final known = lens.take(9).toList();
      off += (lens.last - (predict(PredictInput(today: _starts(known).last, starts: _starts(known))).next!.mid - _starts(known).last)).abs();
      even += (lens.last - (known.reduce((a, b) => a + b) / known.length).round()).abs();
    }
    expect(off, lessThan(even), reason: 'recent cycles must beat a plain average');
  });

  test('periods that were never logged barely move the estimate', () {
    final sim = _Sim(9);
    var clean = 0, missing = 0;
    for (var i = 0; i < people; i++) {
      final p = sim.person(9);
      final s = _starts(p.take(8).map((c) => c.len));
      final gone = 2 + i % 5;
      final some = [for (final (k, d) in s.indexed) if (k != gone) d];
      final real = s.last + p.last.len;
      clean += (real - predict(PredictInput(today: s.last, starts: s)).next!.mid).abs();
      missing += (real - predict(PredictInput(today: s.last, starts: some)).next!.mid).abs();
    }
    expect((missing - clean) / people, lessThan(0.5));
  });

  test('the fertile window holds at least 9 in 10 of the days that count', () {
    final sim = _Sim(21);
    var hit = 0;
    for (var i = 0; i < people; i++) {
      final p = sim.person(7);
      final s = _starts(p.take(6).map((c) => c.len));
      final f = predict(PredictInput(today: s.last, starts: s)).fertile!;
      final ov = s.last + p.last.ov;
      for (var d = ov - 5; d <= ov; d++) {
        if (f.contains(d)) hit++;
      }
    }
    expect(hit / (people * 6), greaterThan(0.90));
  });

  test('Student-t probabilities match published table values', () {
    expect(tCdf(0, 5), closeTo(0.5, 1e-6));
    expect(tCdf(2.015, 5), closeTo(0.95, 1e-4));
    expect(tCdf(-1.372, 10), closeTo(0.10, 1e-4));
    expect(tCdf(1.638, 3), closeTo(0.90, 1e-4));
  });

  group('How close Laine was', () {
    test('each past cycle is predicted only from what came before it', () {
      final s = _starts([28, 28, 28, 28, 40, 28]);
      final r = trackRecord(starts: s);
      expect(r.rows, hasLength(5));
      final long = r.rows.firstWhere((x) => x.actual - x.from == 40);
      expect(long.off, greaterThanOrEqualTo(11), reason: 'the long cycle must not leak into its own prediction');
      expect(long.inRange, isFalse);
    });

    test('missed logs and slips are left out, and there is nothing to show too early', () {
      expect(trackRecord(starts: _starts([28, 29, 28, 57, 28])).rows, hasLength(3));
      expect(trackRecord(starts: _starts([28, 29])).ready, isFalse);
      expect(trackRecord(starts: _starts([28, 29, 28]), mode: LifeMode.pill).rows, isEmpty);
    });
  });

  group('Signals', () {
    test('three warm readings weeks apart are not a temperature shift', () {
      final scattered = [
        for (var i = 0; i < 6; i++) BbtReading(i * 4, 36.4),
        for (var i = 0; i < 3; i++) BbtReading(30 + i * 5, 36.8),
      ];
      expect(thermalShift(scattered), isNull);
      final oneMissed = [
        for (final d in [0, 1, 2, 4, 5, 6]) BbtReading(d, 36.4),
        for (final d in [7, 8, 10]) BbtReading(d, 36.7),
      ];
      expect(thermalShift(oneMissed), 7);
    });

    test('her own luteal length moves the window once past LH tests show it', () {
      final s = _starts([28, 28, 28, 28]);
      final short = [for (final d in s.take(4)) d + 17]; // period 10 days after ovulation
      final own = ovulationToPeriod(s, const [], short);
      expect(own.cycles, 4);
      expect(own.days, closeTo(11, 0.01));
      final plain = predict(PredictInput(today: s.last, starts: s));
      final learned = predict(PredictInput(today: s.last, starts: s, lhPositiveDays: short));
      expect(learned.fertile!.lo - plain.fertile!.lo, 2);
      expect(learned.next!.mid, plain.next!.mid);
    });

    test('two starts a few days apart are not counted as a cycle', () {
      final s = [..._starts([28, 29, 28]), 28 + 29 + 28 + 6];
      expect(predict(PredictInput(today: s.last, starts: s)).typical, inInclusiveRange(28, 29));
    });
  });
}
