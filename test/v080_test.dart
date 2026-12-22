// v0.8.0 reliability: writes run in order and survive an immediate lock, five years of data
// stay fast, and the v7 indexes exist on new and upgraded vaults.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/database.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/predictor.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/partner.dart';
import 'package:laine/report/pdf_report.dart';
import 'package:laine/state/session.dart';

import 'support.dart';

/// About five years of realistic logs: 64 cycles of 26 to 33 days, five bleeding days each,
/// symptoms on most days around a period, and a few measurements.
Future<int> seedFiveYears(LaineRepository repo, int lastDay) async {
  final lengths = [28, 30, 27, 31, 29, 26, 33, 28];
  var start = lastDay - 5 * 365;
  var cycles = 0;
  while (start + 26 <= lastDay) {
    for (var d = 0; d < 5; d++) {
      final flow = d == 1 ? FlowLevel.heavy : (d >= 3 ? FlowLevel.light : FlowLevel.medium);
      await repo.saveDay(DayEntry(
          DayLog(
            day: start + d,
            flow: flow,
            pain: d < 2 ? 5 : 2,
            symptoms: d < 3 ? const ['Cramps', 'Bloating', 'Fatigue'] : const ['Backache'],
            details: d == 0 ? const {'Cramps': SymptomDetail(severity: 2, timeOfDay: 'morning')} : const {},
            bbt: 36.4,
          ),
          null));
    }
    for (final d in [12, 13, 14, 22, 24, 25]) {
      await repo.saveDay(DayEntry(
          DayLog(day: start + d, symptoms: const ['Acne', 'Tender breasts'], mucus: d < 20 ? 'egg white' : null, moodWeight: 1),
          null));
    }
    start += lengths[cycles % lengths.length];
    cycles++;
  }
  return cycles;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('One phase rule', () {
    test('statistics now have a luteal phase between ovulation and the premenstrual days', () {
      const start = 20000;
      String? at(int cd) => phaseOf(start + cd - 1, const [start], 28);
      expect([for (var cd = 1; cd <= 28; cd++) at(cd)], [
        ...List.filled(5, 'period'), // 1–5
        ...List.filled(6, 'follicular'), // 6–11
        ...List.filled(5, 'ovulation'), // 12–16
        ...List.filled(5, 'luteal'), // 17–21
        ...List.filled(7, 'premenstrual'), // 22–28
      ]);
    });

    test('Today, Partner Mode and statistics name the same late-cycle phase on every day', () {
      for (final typical in [21, 26, 28, 32, 35]) {
        const start = 20000;
        for (var cd = 6; cd <= typical; cd++) {
          final day = start + cd - 1;
          final stats = phaseOf(day, const [start], typical);
          final today = uiPhase(day: day, starts: const [start], isBleeding: (_) => false, p: Prediction(typical: typical));
          final late = latePhase(cd, typical);
          if (late != null) {
            expect(stats, late, reason: 'stats, T=$typical day $cd');
            expect(today.phase.name, late, reason: 'Today, T=$typical day $cd');
            final shared = PartnerView(day: start, at: DateTime(2026), mode: 'cycle', phase: 'period', cycleDay: 1, typical: typical);
            expect(partnerPhase(shared, day)?.name, late, reason: 'Partner, T=$typical day $cd');
          } else {
            expect(today.phase, UiPhase.follicular, reason: 'no fertile window given, T=$typical day $cd');
          }
        }
      }
    });

    test('the PDF prints the peso sign and arrows instead of "?"', () {
      expect(pdfSafe('Clots bigger than a ₱5 coin → see a doctor › Report'), 'Clots bigger than a PHP 5 coin -> see a doctor > Report');
    });

    test('every phase a pattern can report has wording', () {
      for (final ph in ['period', 'follicular', 'ovulation', 'luteal', 'premenstrual']) {
        final e = explainPattern('Cramps', ph, 0);
        expect(e.lead, isNotEmpty);
        expect(e.why, isNotEmpty);
      }
    });
  });

  test('five years of data load and predict quickly, and saves stay quick', () async {
    final db = LaineDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = LaineRepository(db);
    final cycles = await seedFiveYears(repo, today);
    expect(cycles, greaterThan(60));

    final sw = Stopwatch()..start();
    final snap = await repo.load();
    final loadMs = sw.elapsedMilliseconds;
    expect(snap.starts.length, cycles, reason: 'every cycle start was recorded once');
    expect(snap.logs.length, cycles * 11);

    sw.reset();
    TodayModel.from(snap, today);
    final modelMs = sw.elapsedMilliseconds;

    sw.reset();
    await repo.setFlow(today, FlowLevel.medium);
    final saveMs = sw.elapsedMilliseconds;

    // A desktop CI runner is several times faster than a mid-range phone, so these limits are
    // loose: they catch an accidental O(n²) or a missing index, not small regressions.
    // ignore: avoid_print
    print('5-year vault: load ${loadMs}ms, model ${modelMs}ms, save ${saveMs}ms');
    expect(loadMs, lessThan(1500));
    expect(modelMs, lessThan(500));
    expect(saveMs, lessThan(500));
  });

  test('v7 indexes exist on a new vault', () async {
    final db = LaineDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await LaineRepository(db).load();
    final rows = await db.customSelect("SELECT name FROM sqlite_master WHERE type = 'index' AND name LIKE 'idx_%'").get();
    expect(rows.map((r) => r.read<String>('name')).toSet(), {
      'idx_symptom_entries_day',
      'idx_symptom_entries_code',
      'idx_sex_entries_day',
      'idx_measurements_day_type',
      'idx_measurements_type',
      'idx_day_logs_flow',
    });
  });

  group('Write queue (real encrypted vault)', () {
    late Directory dir;
    late ProviderContainer container;
    late VaultService vault;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('laine_v080');
      vault = VaultService(keyStore: MemoryKeyStore(), directory: () async => dir, iterations: 1000);
      container = ProviderContainer(overrides: [
        vaultServiceProvider.overrideWithValue(vault),
        todayProvider.overrideWithValue(today),
      ]);
      container.read(sessionProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await container.read(sessionProvider.notifier).setUp('2468', null);
    });

    tearDown(() async {
      await container.read(sessionProvider.notifier).lock();
      container.dispose();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    SessionNotifier n() => container.read(sessionProvider.notifier);

    test('rapid writes land in order and the screen shows the last one', () async {
      final writes = <Future<void>>[];
      for (var i = 0; i < 12; i++) {
        writes.add(n().setFlow(today - 3, i.isEven ? FlowLevel.heavy : FlowLevel.light));
        writes.add(n().togglePeriodDay(today - 10));
      }
      await Future.wait(writes);
      final shown = container.read(sessionProvider).snapshot!;
      final saved = await n().realRepository!.load();
      expect(shown.logs[today - 3]!.flow, FlowLevel.light, reason: 'the last write wins on screen');
      expect(saved.logs[today - 3]!.flow, FlowLevel.light);
      expect(shown.isBleeding(today - 10), isFalse, reason: 'toggled an even number of times');
      expect(shown.starts, saved.starts);
    });

    test('a write asked for just before locking is still saved', () async {
      final write = n().setFlow(today - 1, FlowLevel.heavy);
      await n().lock(); // lock waits for the queued write before closing the database
      await write;
      expect(container.read(sessionProvider).phase, SessionPhase.locked);
      expect(await n().unlock('2468'), isTrue);
      expect(container.read(sessionProvider).snapshot!.logs[today - 1]!.flow, FlowLevel.heavy);
    });
  });
}
