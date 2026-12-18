// Milestone 5 engine and data tests: long-gap copy, partner milestones, hormone curves, scrubber
// frames, stories, pattern checks, contractions, loss mode and custom tags.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/partner.dart';
import 'package:laine/engine/pattern_check.dart';
import 'package:laine/engine/pregnancy_tools.dart';
import 'package:laine/engine/reminders.dart';
import 'package:laine/engine/rules.dart';
import 'package:laine/engine/stories.dart';
import 'package:laine/engine/visuals.dart';
import 'package:laine/state/session.dart';

import 'support.dart';

void main() {
  group('Date sync and long gaps', () {
    test('A months-long gap reads as "Long cycle gap", never an old window as upcoming', () {
      final base = regularSnapshot(endOffset: 80);
      final m = TodayModel.from(base, today);
      final h = heroFor(mode: base.mode, p: m.prediction, day: today, starts: base.starts, isBleeding: base.isBleeding);
      expect(h.eyebrow, 'Long cycle gap · Day 81');
      expect(h.sub, 'Missed logging a period, or having a late cycle?');
      expect(h.head, isNot(contains('Window')));
      expect(h.sub, isNot(contains('Window was')));
      expect(isLongGap(81, 29), isTrue);
      expect(isLongGap(40, 29), isFalse);
      expect(isLongGap(49, 30), isTrue); // more than max(45, 48)
      expect(isLongGap(48, 30), isFalse);
      expect(isLongGap(46, 25), isTrue); // more than max(45, 40)
    });

    test('The non-bleeding hero wraps onto two centered lines', () {
      final s = regularSnapshot(endOffset: 12);
      final m = TodayModel.from(s, today);
      final h = heroFor(mode: s.mode, p: m.prediction, day: today, starts: s.starts, isBleeding: s.isBleeding);
      expect(h.head, startsWith('Next period\naround '));
    });
  });

  group('Partner "Coming up next"', () {
    test('Period day 1 and mid-cycle always list real milestones', () {
      for (final offset in [0, 13]) {
        final s = regularSnapshot(endOffset: offset);
        final m = TodayModel.from(s, today);
        final v = PartnerView.fromPayload(buildPartnerPayload(
          PartnerSource(mode: s.mode, today: today, prediction: m.prediction, starts: s.starts, isBleeding: s.isBleeding),
          const PartnerScopes(),
        ));
        final items = partnerComingUp(v, today);
        expect(items, isNotEmpty, reason: 'offset $offset');
        expect(items.join(' '), isNot(contains('Nothing new')));
      }
    });

    test('Loss recovery shares no phase or pregnancy details', () {
      final s = regularSnapshot(endOffset: 120);
      final m = TodayModel.from(s, today);
      final out = buildPartnerPayload(
        PartnerSource(mode: LifeMode.cycling, today: today, prediction: m.prediction, starts: s.starts, isBleeding: s.isBleeding, recovering: true),
        const PartnerScopes(),
      );
      expect(out.containsKey('phase'), isFalse);
      expect(out.containsKey('week'), isFalse);
    });
  });

  group('Hormone curves and scrubber frames', () {
    test('Estrogen has a dual peak and progesterone a single smooth bell', () {
      const len = 28;
      final e = [for (var d = 1; d <= len; d++) estrogenAt(d.toDouble(), len)];
      final p = [for (var d = 1; d <= len; d++) progesteroneAt(d.toDouble(), len)];
      bool peak(List<double> xs, int i) => xs[i] > xs[i - 1] && xs[i] >= xs[i + 1];
      final ePeaks = [for (var i = 1; i < len - 1; i++) if (peak(e, i)) i];
      final pPeaks = [for (var i = 1; i < len - 1; i++) if (peak(p, i)) i];
      expect(ePeaks.length, 2);
      expect(pPeaks.length, 1);
      expect(pPeaks.single, greaterThan(ePeaks.first));
    });

    test('Frame position follows the cycle and stays in range', () {
      expect(cycleFrameFor(1.0, 28), 0);
      expect(cycleFrameFor(14.0, 28), closeTo(3, 0.5));
      expect(cycleFrameFor(28.0, 28), closeTo(5, 0.01));
      for (var d = 1; d <= 40; d++) {
        final f = cycleFrameFor(d.toDouble(), 28);
        expect(f, inInclusiveRange(0, cycleFrameCount - 1));
      }
      expect(cycleCallouts, hasLength(cycleFrameCount));
    });

    test('All six WebP keyframes exist, are WebP and under 90 KB', () {
      for (final name in ['01_period', '02_early_follicular', '03_late_follicular', '04_ovulation', '05_early_luteal', '06_late_luteal']) {
        final f = File('assets/visuals/cycle/$name.webp');
        expect(f.existsSync(), isTrue, reason: name);
        final bytes = f.readAsBytesSync();
        expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WEBP', reason: name);
        expect(bytes.length, lessThan(90 * 1024), reason: name);
      }
    });
  });

  group('Daily Insight Stories', () {
    test('3–4 decks tailored to phase, symptoms and life stage, each with 3–4 slides', () {
      final period = storyDecksFor(mode: LifeMode.cycling, phase: UiPhase.period, recentSymptoms: const ['Cramps']);
      expect(period.length, inInclusiveRange(3, 4));
      expect(period.first.title, 'Your period');
      expect(period.map((d) => d.title), contains('Cramp relief'));
      final preg = storyDecksFor(mode: LifeMode.pregnant);
      expect(preg.first.title, 'This week');
      final loss = storyDecksFor(mode: LifeMode.cycling, lossSupport: true);
      expect(loss.first.title, 'Healing');
      expect(loss.map((d) => d.title), isNot(contains('This week')));
      for (final d in [...period, ...preg, ...loss]) {
        expect(d.slides.length, inInclusiveRange(3, 4), reason: d.title);
      }
    });
  });

  group('Guided Symptom Pattern Check', () {
    test('Pre-fills from logs and never diagnoses', () {
      final logs = [
        for (var d = 0; d < 6; d++) DayLog(day: 100 + d, flow: FlowLevel.heavy, flooding: d == 1, symptoms: const ['Clots', 'Fatigue']),
      ];
      final pre = prefillPatternCheck(
        PatternKind.heavy,
        PatternInputs(logs: logs, starts: const [100], cycleLengths: const [], pmdd: const PmddSummary(cycles: 0)),
      );
      expect(pre['flooding']?.$1, isTrue);
      expect(pre['clots']?.$1, isTrue);
      expect(pre['tired']?.$1, isTrue);
      final r = evaluatePatternCheck(PatternKind.heavy, {for (final k in pre.keys) k: true});
      expect(r.worthDiscussing, isTrue);
      expect(r.summary, startsWith('Patterns worth discussing with an OB-GYN'));
      expect(r.doctorQuestions, hasLength(3));
      for (final d in patternCheckDefs) {
        expect(d.questions.length, inInclusiveRange(5, 6));
        final all = evaluatePatternCheck(d.kind, {for (final q in d.questions) q.id: true});
        expect(all.summary.toLowerCase(), isNot(contains('you have')));
      }
      expect(evaluatePatternCheck(PatternKind.pcos, const {}).doctorQuestions, isEmpty);
    });

    test('PCOS pre-fill reads long and irregular cycles', () {
      final pre = prefillPatternCheck(
        PatternKind.pcos,
        const PatternInputs(logs: [], starts: [], cycleLengths: [28, 41, 39, 30], pmdd: PmddSummary(cycles: 0)),
      );
      expect(pre['longCycles']?.$1, isTrue);
      expect(pre['irregular']?.$1, isTrue);
    });
  });

  group('Contractions', () {
    test('Durations, start-to-start intervals and 5-1-1', () {
      final t0 = DateTime(2026, 12, 16, 10);
      final list = [
        for (var i = 0; i < 13; i++)
          Contraction(t0.add(Duration(minutes: 5 * i)), t0.add(Duration(minutes: 5 * i, seconds: 60))),
      ];
      final s = contractionStats(list);
      expect(s.count, 13);
      expect(s.avgDuration, const Duration(seconds: 60));
      expect(s.avgInterval, const Duration(minutes: 5));
      expect(s.meets511, isTrue);
      expect(s.guidance, contains('Call your hospital'));

      final early = contractionStats([
        for (var i = 0; i < 4; i++) Contraction(t0.add(Duration(minutes: 12 * i)), t0.add(Duration(minutes: 12 * i, seconds: 35))),
      ]);
      expect(early.meets511, isFalse);
      expect(early.avgInterval, const Duration(minutes: 12));
      expect(formatDuration(const Duration(seconds: 75)), '1m 15s');
      expect(contractionStats(const []).count, 0);
    });

    test('Loss mode suppresses period nudges', () {
      final settings = {for (final k in ReminderKind.values) k: ReminderSetting(k, enabled: true, minuteOfDay: 9 * 60)};
      const next = DayRange(30000, 30004);
      final normal = reminderPayload(settings: settings, neutral: true, nextPeriod: next, mode: LifeMode.cycling, now: DateTime(2026));
      final loss = reminderPayload(settings: settings, neutral: true, nextPeriod: next, mode: LifeMode.cycling, now: DateTime(2026), lossSupport: true);
      expect(normal.any((r) => r['kind'] == 'period'), isTrue);
      expect(loss.any((r) => r['kind'] == 'period'), isFalse);
    });
  });

  group('Custom tags', () {
    test('Tags show as their name and count in pattern lift', () {
      expect(symptomLabel('tag:Coffee'), 'Coffee');
      expect(symptomLabel('Cramps'), 'Cramps');
      expect(iconForSymptom('tag:Coffee'), 'tag');
      final base = regularSnapshot();
      final logs = <DayLog>[
        for (final s in base.starts.take(5))
          for (var i = 0; i < 2; i++) DayLog(day: s + i, flow: FlowLevel.medium, symptoms: const ['tag:Coffee']),
        for (var d = base.starts.first + 8; d < base.starts.last; d += 9) DayLog(day: d),
      ];
      final pats = patterns(logs, base.starts, 29);
      expect(pats.any((p) => p.symptom == 'tag:Coffee' && p.phase == 'period'), isTrue);
    });
  });

  group('Vault v4: tags, pattern checks, weights, contractions and loss', () {
    late Directory dir;
    late VaultService vault;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('laine_m5_test');
      vault = VaultService(keyStore: MemoryKeyStore(), directory: () async => dir, iterations: 1000);
    });

    tearDown(() async {
      await vault.lock();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('Everything persists, exports and imports', () async {
      final v = await vault.setUp(realPin: '2468', decoyPin: '0000');
      final r = LaineRepository(v.db);
      await r.addTag('Coffee', 20800);
      await r.addTag('Coffee', 20800); // duplicate ignored
      await r.saveDay(const DayEntry(DayLog(day: 20800, symptoms: ['tag:Coffee', 'Cramps']), null));
      await r.savePatternCheck(PatternKind.heavy, const {'flooding': true}, const ['Is my flow too heavy?'], 20800);
      await r.savePatternCheck(PatternKind.heavy, const {'flooding': true, 'clots': true}, const ['Q1', 'Q2'], 20801);
      await r.setLifeStage(LifeMode.pregnant, lmpDay: 20700);
      await r.logWeight(20800, 61.5);
      await r.logWeight(20800, 61.8);
      await r.logWeight(20810, 62.4);
      await r.addContraction(DateTime(2026, 12, 1, 10), DateTime(2026, 12, 1, 10, 1));

      var s = await r.load();
      expect(s.customTags, ['Coffee']);
      expect(s.logs[20800]!.symptoms, containsAll(['tag:Coffee', 'Cramps']));
      expect(s.patternChecks[PatternKind.heavy]!.questions, ['Q1', 'Q2']);
      expect(s.patternQuestions, ['Q1', 'Q2']);
      expect(s.weights, [(20800, 61.8), (20810, 62.4)]);
      expect(s.contractions, hasLength(1));
      expect(s.logs.containsKey(20810), isFalse, reason: 'a weight entry is not a day log');

      final dump = await r.exportVault();
      expect(dump['schema'], LaineRepository.snapshotSchema);

      await r.endPregnancy(loss: true, today: 20820);
      s = await r.load();
      expect(s.mode, LifeMode.cycling);
      expect(s.lmpDay, isNull);
      expect(s.lossDay, 20820);
      expect(s.contractions, isEmpty);
      expect(s.lossSupportOn(20830), isTrue);
      expect(s.lossSupportOn(20820 + 90), isFalse);

      await r.importVault(dump);
      s = await r.load();
      expect(s.customTags, ['Coffee']);
      expect(s.patternChecks[PatternKind.heavy]!.questions, ['Q1', 'Q2']);
      expect(s.contractions, hasLength(1));
      expect(s.mode, LifeMode.pregnant);

      await r.deleteTag('Coffee');
      s = await r.load();
      expect(s.customTags, isEmpty);
      expect(s.logs[20800]!.symptoms, ['Cramps']);

      await r.endPregnancy(loss: false, today: 20900);
      expect((await r.load()).mode, LifeMode.postpartum);
    });

    test('Pattern-check questions reach the OB-GYN report', () {
      final base = regularSnapshot();
      final s = VaultSnapshot(
        starts: base.starts,
        logs: base.logs,
        patternChecks: const {PatternKind.pmdd: SavedPatternCheck(PatternKind.pmdd, {'before': true}, ['Could we talk about PMDD?'], 1)},
      );
      final m = TodayModel.from(s, today);
      expect(m.report.asks, contains('Could we talk about PMDD?'));
      expect(m.doctorAsks, contains('Could we talk about PMDD?'));
    });

    test('Pregnancy weight appears in the report while pregnant', () {
      final base = regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 120);
      final s = VaultSnapshot(mode: LifeMode.pregnant, lmpDay: today - 120, starts: base.starts, logs: base.logs, weights: [(today - 30, 60.0), (today, 63.5)]);
      final rows = TodayModel.from(s, today).report.rows;
      final w = rows.firstWhere((r) => r.$1 == 'Pregnancy weight');
      expect(w.$2, contains('63.5 kg'));
      expect(w.$2, contains('+3.5 kg'));
    });
  });
}
