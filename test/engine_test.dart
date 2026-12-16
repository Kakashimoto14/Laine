// Engine and clinical-rule checks. The first 16 mirror the verified v2.4 prototype suite;
// the rest cover the Milestone 1 rules (pill schedule, teen copy, pregnancy gating, PMDD
// report sync, mood-weight counting, crisis copy and spelling).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/dates.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/predictor.dart';
import 'package:laine/engine/rules.dart';
import 'package:laine/engine/stats.dart';

final int t = dayOf(DateTime.utc(2026, 12, 16));

/// Period starts whose last start is [endOffset] days before today, with the given gaps.
List<int> startsFrom(List<int> lens, [int endOffset = 5]) {
  var d = t - endOffset;
  final out = [d];
  for (final l in lens.reversed) {
    d -= l;
    out.insert(0, d);
  }
  return out;
}

Prediction run(List<int> starts, {LifeMode mode = LifeMode.cycling, Set<String> confirmed = const {}, int? packStart,
        List<BbtReading> bbt = const [], List<int> lh = const []}) =>
    predict(PredictInput(
      today: t,
      starts: starts,
      mode: mode,
      confirmedGaps: confirmed,
      packStart: packStart,
      bbt: bbt,
      lhPositiveDays: lh,
    ));

int width(DayRange r) => r.hi - r.lo;

final List<LibraryArticle> askArticles = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync()).articles;

void main() {
  final reg = run(startsFrom([28, 29, 27, 30, 28, 29]));
  final irr = run(startsFrom([24, 38, 29, 45, 26, 33]));

  group('Prediction engine (prototype parity)', () {
    test('1. Regular history gives High or Medium confidence', () {
      expect([Confidence.high, Confidence.medium], contains(reg.confidence));
    });

    test('1b. Regular history matches the JS engine exactly', () {
      expect([reg.next!.lo - t, reg.next!.hi - t, reg.next!.mid - t], [21, 26, 24]);
      expect([reg.fertile!.lo - t, reg.fertile!.hi - t], [2, 14]);
      expect(reg.confidence, Confidence.high);
      expect(reg.typical, 29);
      expect(reg.n, 6);
    });

    test('2. Irregular history widens the interval', () {
      expect(width(irr.next!), greaterThan(width(reg.next!)));
      expect([irr.next!.lo - t, irr.next!.hi - t, irr.next!.mid - t], [20, 35, 26]);
      expect(irr.confidence, Confidence.low);
    });

    final gap = run(startsFrom([28, 29, 27, 65, 28]));
    final noGap = run(startsFrom([28, 29, 27, 28]));

    test('3. 65-day gap is flagged as a probable missed log', () {
      expect(gap.skipped, hasLength(1));
      expect(gap.skipped.first.len, 65);
    });

    test('4. 65-day gap does not corrupt the average', () {
      expect((gap.typical - noGap.typical).abs(), lessThanOrEqualTo(1));
      expect([gap.next!.lo - t, gap.next!.hi - t, gap.next!.mid - t], [21, 26, 23]);
    });

    test('5. Confirmed long gap is then counted', () {
      final conf = run(startsFrom([28, 29, 27, 65, 28]), confirmed: {gap.skipped.first.key});
      expect(conf.skipped, isEmpty);
      expect(conf.typical, greaterThan(gap.typical));
    });

    test('6. Pill mode disables the fertile window', () {
      final pill = run(startsFrom([28, 28]), mode: LifeMode.pill, packStart: t - 10);
      expect(pill.fertile, isNull);
      expect(pill.label, 'Withdrawal bleed');
    });

    test('7. Teen mode widens the range vs adult', () {
      final teen = run(startsFrom([28, 29, 27, 30, 28, 29]), mode: LifeMode.teen);
      expect(width(teen.next!), greaterThan(width(reg.next!)));
      expect([teen.next!.lo - t, teen.next!.hi - t], [20, 28]);
    });

    test('8. Teen mode shows no late alert', () {
      final lateTeen = run(startsFrom([28, 29, 30], 60), mode: LifeMode.teen);
      expect(lateTeen.beyondText, isNull);
    });

    test('9. Pregnancy pauses forecasting', () {
      final preg = run(startsFrom([28]), mode: LifeMode.pregnant);
      expect(preg.paused, isTrue);
      expect(preg.next, isNull);
      expect(preg.fertile, isNull);
    });

    final cyc = startsFrom([28, 29, 27, 30, 28, 29], 16);
    final bbt = [
      for (var i = 0; i < 16; i++) BbtReading(t - 15 + i, i < 12 ? 36.4 + (i % 2) * 0.05 : 36.75),
    ];
    final withBbt = run(cyc, bbt: bbt);
    final noBbt = run(cyc);

    test('10. BBT thermal shift is detected (3 over 6)', () {
      expect(thermalShift(bbt), t - 3);
      expect(withBbt.signal, 'bbt');
    });

    test('11. BBT tightens the next-period range', () {
      expect(width(withBbt.next!), lessThan(width(noBbt.next!)));
    });

    test('12. LH surge narrows the fertile window', () {
      final withLh = run(cyc, lh: [t - 4]);
      expect(withLh.signal, 'lh');
      expect(width(withLh.fertile!), lessThan(width(noBbt.fertile!)));
    });
  });

  group('Clinical rules', () {
    test('13. Self-harm check-in surfaces crisis help first', () {
      final flags = redFlags(RulesInput(
        today: t,
        mode: LifeMode.cycling,
        logs: [
          DayLog(day: t - 1, flow: FlowLevel.heavy, flooding: true),
          DayLog(day: t, selfHarm: true),
        ],
      ));
      expect(flags.first.isCrisis, isTrue);
      expect(flags.first.title, Crisis.title);
      expect(flags.map((f) => f.id), contains('flooding'));
    });

    test('14. Assistant routes crisis words to help', () {
      expect(ask('I want to end my life', askArticles).crisis, isTrue);
      expect(ask('gusto kong magpakamatay', askArticles).crisis, isTrue);
      expect(ask('How heavy is too heavy?', askArticles).results.first.id, 'heavy');
    });

    test('15. Missed pill + unprotected sex gives calm, Philippines-specific EC guidance', () {
      final flags = redFlags(RulesInput(
        today: t,
        mode: LifeMode.pill,
        pills: [PillDay(day: t - 1, missed: true)],
        intimacy: [IntimacyEntry(day: t - 1, protection: 'unprotected')],
      ));
      final ec = flags.firstWhere((f) => f.id == 'ec');
      expect(ec.body, contains('not registered in the Philippines'));
      expect(ec.body, isNot(matches(RegExp(r'\d+\s*(mg|mcg|µg)', caseSensitive: false))));
      expect(ec.hoursLeft, 96);
    });

    test('16. Recurring pain or bleeding after sex suggests an OB-GYN', () {
      final flags = redFlags(RulesInput(
        today: t,
        mode: LifeMode.cycling,
        intimacy: [IntimacyEntry(day: t - 3, pain: true), IntimacyEntry(day: t - 30, bleeding: true)],
      ));
      expect(flags.map((f) => f.id), contains('dyspareunia'));
    });

    test('17. Trying to conceive never shows emergency contraception', () {
      final starts = startsFrom([28, 29, 27, 30, 28, 29], 12);
      final p = run(starts, mode: LifeMode.ttc);
      final flags = redFlags(RulesInput(
        today: t,
        mode: LifeMode.ttc,
        fertile: p.fertile,
        intimacy: [IntimacyEntry(day: t - 1, protection: 'unprotected')],
      ));
      expect(flags.map((f) => f.id), isNot(contains('ec')));
    });

    test('18. Crisis card lists NCMH and 911, with no developer notes', () {
      final numbers = Crisis.lines.expand((l) => l.numbers).toList();
      expect(numbers, containsAll(['1553', '0919 057 1553', '0917 899 8727', '911']));
      final shown = [Crisis.title, Crisis.body, ...Crisis.lines.map((l) => l.name), ...numbers].join(' ');
      expect(shown.toLowerCase(), isNot(anyOf(contains('verify'), contains('internal'), contains('todo'))));
    });
  });

  group('Life-stage modes', () {
    test('19. Pill mode: withdrawal-bleed schedule from the pack and a "Log bleed" CTA', () {
      final packStart = t - 10;
      final p = run(startsFrom([28, 28]), mode: LifeMode.pill, packStart: packStart);
      expect([p.next!.lo, p.next!.hi, p.next!.mid], [packStart + 21, packStart + 27, packStart + 23]);
      expect(p.cycleDay, 11);
      final h = heroFor(mode: LifeMode.pill, p: p, day: t, starts: const [], isBleeding: (_) => false);
      expect(h.ctaLabel, 'Log bleed');
      expect(h.eyebrow, 'Pill pack · Day 11');
      expect(trustLabel(p, 2), 'Pill pack schedule · Active');
    });

    test('20. Teen mode: "Mid-cycle · Body adjusting", never fertile or pregnancy hero copy', () {
      final starts = startsFrom([28, 29, 27, 30, 28, 29], 12);
      final p = run(starts, mode: LifeMode.teen);
      expect(p.fertile!.contains(t), isTrue, reason: 'today should sit in the calendar fertile range');
      final h = heroFor(mode: LifeMode.teen, p: p, day: t, starts: starts, isBleeding: (_) => false);
      expect(h.eyebrow, startsWith('Mid-cycle · Body adjusting'));
      final copy = '${h.eyebrow} ${h.head} ${h.sub} '
          '${bodyToday(mode: LifeMode.teen, needsData: false, phase: UiPhase.fertile)}';
      expect(copy.toLowerCase(), isNot(anyOf(contains('fertile'), contains('pregnan'), contains('ovulat'))));
      expect(bodyCardTitle(LifeMode.teen), 'Your body is learning');
    });

    test('21. Teen mode hides intimacy by default', () {
      expect(const VaultSnapshot(mode: LifeMode.teen).showIntimacy, isFalse);
      expect(const VaultSnapshot(mode: LifeMode.teen, teenIntimacy: true).showIntimacy, isTrue);
      expect(const VaultSnapshot(mode: LifeMode.cycling).showIntimacy, isTrue);
    });

    test('22. Pregnancy: Week 10 locks the kick counter and its warning; Week 24+ unlocks both', () {
      expect(kickCounterUnlocked(10), isFalse);
      expect(pregnancyWarnings(10), isNot(contains('Fewer baby movements than usual')));
      expect(kickCounterUnlocked(24), isTrue);
      expect(pregnancyWarnings(24), contains('Fewer baby movements than usual'));
      expect(pregnancyWarnings(30), contains('Fewer baby movements than usual'));

      final lmp = t - 70;
      final p = run(const [], mode: LifeMode.pregnant);
      final h = heroFor(mode: LifeMode.pregnant, p: p, day: t, starts: const [], isBleeding: (_) => false, lmpDay: lmp);
      expect(pregnancyWeek(lmp, t), 10);
      expect('${h.head}${h.headSuffix}', 'Week 10 of 40');
      expect(h.pregnancyWeek, 10);
    });
  });

  group('Mood diary and doctor report', () {
    // Two cycles: heavy mood weight in the premenstrual days, light after the period.
    final starts = startsFrom([28, 28], 2);
    List<DayLog> diary(int cycles) => [
          for (var c = 0; c < cycles; c++) ...[
            for (var d = 6; d <= 10; d++) DayLog(day: starts[c] + d - 1, moodWeight: 0),
            for (var d = 23; d <= 28; d++) DayLog(day: starts[c] + d - 1, moodWeight: 3),
          ],
        ];

    test('23. PMDD threshold (pre − fol ≥ 1.0 over ≥ 2 cycles) syncs into "Things to ask about"', () {
      final pm = pmddSummary(diary(2), starts, 28);
      expect(pm.cycles, 2);
      expect(pm.notable, isTrue);
      final asks = reportAsks(const [], pm);
      expect(asks, hasLength(1));
      expect(asks.first, contains('mood'));

      final one = pmddSummary(diary(1), starts, 28);
      expect(one.notable, isFalse, reason: 'one cycle is not enough');
      expect(reportAsks(const [], one), isEmpty);
    });

    test('24. Mood weight 0 (None) is not counted as a logged item', () {
      expect(loggedItemsCount(DayLog(day: t, moodWeight: 0)), 0);
      expect(loggedItemsCount(DayLog(day: t, moodWeight: 1)), 1);
      expect(loggedItemsCount(DayLog(day: t, flow: FlowLevel.medium, moodWeight: 0, symptoms: const ['Cramps'])), 2);
    });
  });

  group('Copy and helpers', () {
    test('25. US/Philippine English spelling in user-facing copy', () {
      final all = [
        for (final m in LifeMode.values)
          for (final ph in [...UiPhase.values, null]) bodyToday(mode: m, needsData: false, phase: ph, week: 20),
        noSignalCallout,
        ...askArticles.map((a) => a.body),
      ].join(' ').toLowerCase();
      for (final uk in ['practise', 'colour', 'personalis', 'behaviour', 'favourite', 'programme', 'centre']) {
        expect(all, isNot(contains(uk)), reason: uk);
      }
    });

    test('26. Statistics helpers match their references', () {
      expect(zq(0.975), closeTo(1.959964, 1e-5));
      expect(tq(0.9, 10), closeTo(1.372, 0.01));
      expect(jsRound(2.5), 3);
      expect(jsRound(-2.5), -2);
      expect(median([3, 1, 2]), 2);
    });

    test('27. Starts follow logged bleeding (first bleeding day starts a cycle)', () {
      final bleeding = <int>{};
      var starts = <int>[];
      for (final d in [t - 2, t - 1, t]) {
        bleeding.add(d);
        starts = fixStarts(starts, bleeding.contains, d, true);
      }
      expect(starts, [t - 2]);
      bleeding.remove(t - 2);
      starts = fixStarts(starts, bleeding.contains, t - 2, false);
      expect(starts, [t - 1]);
    });
  });
}
