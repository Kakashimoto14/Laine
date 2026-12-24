// v0.14.0: hormonal methods with and without a monthly bleed, "How close Laine was", saved kick
// counts and the new library articles. The prediction engine itself is measured in accuracy_test.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/database.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/dates.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/personal.dart';
import 'package:laine/engine/predictor.dart';
import 'package:laine/ui/insights_tab.dart';
import 'package:laine/ui/you_tab.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

Prediction onMethod(HormonalMethod m, {int? since, List<int> starts = const []}) =>
    predict(PredictInput(today: today, starts: starts, mode: LifeMode.pill, method: m, packStart: since));

HeroCopy hero(Prediction p, {int? day}) =>
    heroFor(mode: LifeMode.pill, p: p, day: day ?? today, starts: const [], isBleeding: (_) => false);

VaultSnapshot methodSnapshot(HormonalMethod m, {int? since}) {
  final s = regularSnapshot();
  return VaultSnapshot(mode: LifeMode.pill, method: m, packStart: since, starts: s.starts, logs: s.logs);
}

void main() {
  group('Birth control methods', () {
    test('no bleed is ever forecast where there is no monthly bleed', () {
      for (final m in HormonalMethod.values) {
        final p = onMethod(m, since: today - 5, starts: [today - 33, today - 5]);
        expect(p.next == null, !m.monthlyBleed, reason: m.name);
        expect(p.fertile, isNull, reason: m.name);
        if (!m.monthlyBleed) {
          expect(p.beyondText, isNull);
          expect(p.steady, isTrue);
        }
      }
    });

    test('works from the first day, with no period logged', () {
      final p = onMethod(HormonalMethod.implant);
      expect(p.needsData, isFalse);
      expect(hero(p).eyebrow, 'On the implant');
      expect(hero(p).cta, HeroCta.logSymptoms);
    });

    test('the next shot is counted from the last one, and the words change once it is late', () {
      final due = today + 1;
      final p = onMethod(HormonalMethod.shot, since: due - 91);
      expect(hero(p).head, 'Next shot around ${fmtDay(due)}');
      expect(hero(p).sub, startsWith('In 1 day.'));
      expect(hero(p, day: due + 14).sub, contains('Get it by ${fmtDay(due + 14)}'));
      expect(hero(p, day: due + 15).sub, contains('Use condoms'));
      expect(hero(onMethod(HormonalMethod.shot)).sub, contains('Add the date of your last shot'));
    });

    test('patch and ring keep the 28-day schedule but are never called a pill', () {
      for (final m in [HormonalMethod.patch, HormonalMethod.ring]) {
        final p = onMethod(m, since: today - 2, starts: [today - 2]);
        final said = [
          hero(p).eyebrow, trustLabel(p, 0), ...p.reasons, methodNote(m), //
          bodyToday(mode: LifeMode.pill, needsData: false, method: m),
        ].join(' ').toLowerCase();
        expect(said, isNot(contains('pill')), reason: m.name);
        expect(p.cycleDay, 3);
      }
    });

    test('Ask Laine explains why there is no date', () {
      final a = personalAnswer(
          'When is my next period?',
          'when is my next period',
          MyData(
              today: today,
              mode: LifeMode.pill,
              prediction: onMethod(HormonalMethod.iud),
              starts: const [],
              logs: const {},
              cycleLengths: const []));
      expect(a!.text, contains('a hormonal IUD'));
      expect(a.articles, ['iud']);
    });

    test('method, date and kick counts are saved, and switching never keeps a wrong date', () async {
      final db = openSampleDatabase();
      addTearDown(db.close);
      final r = LaineRepository(db);
      await r.setLifeStage(LifeMode.pill, packStart: today - 10);
      var s = await r.load();
      expect((s.method, s.packStart), (HormonalMethod.pill, today - 10));
      await r.setHormonalMethod(HormonalMethod.shot, null);
      s = await r.load();
      expect((s.method, s.packStart), (HormonalMethod.shot, null));

      await r.setKicks(today, 3);
      await r.setKicks(today, 4);
      await r.setKicks(today - 1, 9);
      s = await r.load();
      expect(s.kicks, {today: 4, today - 1: 9});
      expect(s.logs, isEmpty, reason: 'a kick count is not a logged symptom day');
      await r.setKicks(today, 0);
      expect((await r.load()).kicks, {today - 1: 9});
    });

    testWidgets('Today shows the shot date and no dial', (tester) async {
      await pumpShell(tester, methodSnapshot(HormonalMethod.shot, since: today - 30), size: const Size(390, 2400));
      expect(find.text('Next shot around ${fmtDay(today + 61)}', findRichText: true), findsOneWidget);
      expect(find.byKey(const ValueKey('yarn-dial')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('How close Laine was', () {
    for (final scale in [1.0, 2.0]) {
      testWidgets('shows on Insights and is read out, text at ${(scale * 100).round()}%', (tester) async {
        final semantics = tester.ensureSemantics();
        await pumpShell(tester, regularSnapshot(), size: Size(390, 5200 * scale), textScale: scale);
        await tester.tap(find.byKey(const ValueKey('nav-insights')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('track-record')), findsOneWidget);
        expect(find.textContaining('of 5', findRichText: true), findsWidgets);
        expect(find.bySemanticsLabel(RegExp(r'^Dec 4: .*Predicted ')), findsOneWidget);
        expect(tester.takeException(), isNull);
        semantics.dispose();
      });
    }

    test('plain words for how a period landed', () {
      expect([landedWords(0), landedWords(-1), landedWords(3)], ['on the day', '1 day early', '3 days late']);
    });
  });

  test('new articles are found by the words people use, in English and Taglish', () {
    final lib = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync()).articles;
    for (final (q, id) in [
      ('bleeding with my iud', 'iud'),
      ('my implant makes me bleed', 'implant'),
      ('late for my depo shot', 'shot'),
      ('no period for 4 months', 'noperiod'),
      ('fishy smell', 'bv'),
      ('hpv vaccine', 'hpv'),
      ('pap smear', 'hpv'),
      ('lump in my breast', 'breast'),
      ('may bukol sa suso ko', 'breast'),
      ('hot flashes at night', 'hotflash'),
      // The nearest older articles must still win their own questions.
      ('my period is late', 'late'),
      ('spotting between periods', 'spotting'),
      ('itching and white discharge', 'yeast'),
    ]) {
      expect(searchLibrary(q, lib).first.id, id, reason: q);
    }
  });

  testWidgets('Kick counter saves each tap and shows the last days', (tester) async {
    final s = regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 210);
    final fake = await pumpShell(tester, VaultSnapshot(mode: s.mode, lmpDay: s.lmpDay, kicks: {today: 2, today - 1: 11}),
        size: const Size(390, 3400));
    expect(find.textContaining('movements today', findRichText: true), findsOneWidget);
    expect(find.text('${fmtDay(today - 1)}: 11'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kick-add')));
    await tester.tap(find.byKey(const ValueKey('kick-undo')));
    expect(fake.kicks, [(today, 3), (today, 1)]);
  });

  testWidgets('Method picker: choosing a method and its date', (tester) async {
    final fake = await pumpShell(tester, methodSnapshot(HormonalMethod.shot), size: const Size(390, 1800));
    openYouSection(tester.element(find.byType(Scaffold).first), YouSection.health);
    await tester.pumpAndSettle();
    expect(find.text('When was your last shot?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('method-implant')));
    expect(fake.methods, [HormonalMethod.implant]);
    await tester.tap(find.byKey(const ValueKey('method-day')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1').first);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(fake.methodDays, [dayOf(DateTime.utc(2026, 12, 1))]);
    expect(tester.takeException(), isNull);
  });
}
