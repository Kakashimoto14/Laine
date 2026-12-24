// v0.7.1: fixes for problems seen on a real Redmi Note 14 Pro 5G (HyperOS 3).
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/data/database.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/catalog.dart' show DayEntry;
import 'package:laine/engine/chat.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/state/session.dart';
import 'package:laine/ui/calendar_tab.dart';
import 'package:laine/ui/library_screen.dart';
import 'package:laine/ui/shell.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Period started yesterday and only that first day was logged (what the device showed).
VaultSnapshot oneDayLogged() {
  final s = regularSnapshot(endOffset: 1);
  return VaultSnapshot(mode: s.mode, starts: s.starts, logs: {for (final e in s.logs.entries) if (e.key < today) e.key: e.value});
}

Future<void> waitFor(WidgetTester tester, Finder f) async {
  for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  expect(f, findsWidgets);
}

void main() {
  setUp(rootBundle.clear);

  group('Ask Laine: small talk and vague questions (device: "hi" got "see a doctor")', () {
    const ctx = ChatContext(mode: LifeMode.cycling);

    test('Greetings, thanks, help and goodbyes get a social reply', () {
      expect(smallTalkOf('hi'), SmallTalk.greet);
      expect(smallTalkOf('Hello Laine!'), SmallTalk.greet);
      expect(smallTalkOf('kumusta po'), SmallTalk.greet);
      expect(smallTalkOf('salamat po'), SmallTalk.thanks);
      expect(smallTalkOf('what can you do?'), SmallTalk.help);
      expect(smallTalkOf('bye'), SmallTalk.bye);
      expect(smallTalkOf('hi my period is late'), isNull, reason: 'a real question is answered as one');
      final r = replyTo('hi', const [], ctx);
      expect(r.node.id, 'greet');
      expect(r.node.text, isNot(contains('doctor')));
      expect(r.node.options, isNotEmpty);
      expect(replyTo('kumusta', const [], ctx).node.text, contains('Ako si Laine'));
    });

    test('"Why is my period like that?" asks what changed instead of guessing', () {
      expect(isVaguePeriodQuestion('whys ganon ang regla ko?'), isTrue);
      expect(isVaguePeriodQuestion('is my period normal'), isTrue);
      expect(isVaguePeriodQuestion('my period is late'), isFalse);
      expect(isVaguePeriodQuestion('heavy period with clots'), isFalse);
      final r = replyTo('whys ganon ang regla ko?', const [], ctx);
      expect(r.node.id, 'clarify-period');
      expect(r.node.text, contains('regla'));
      expect([for (final o in r.node.options) o.article ?? o.next], containsAll(['late', 'heavy', 'cramps', 'color', 'irregular']));
    });

    test('Crisis help still comes before everything', () {
      expect(replyTo('hi i want to die', const [], ctx).node.crisis, isTrue);
    });

    test('A miss suggests other words before a professional', () {
      final r = replyTo('quantum physics', const [LibraryArticle('a', 'Cramps', 'cramps', 'x')], ctx);
      expect(r.node.id, 'none');
      expect(r.node.text, startsWith("I couldn't find that"));
    });
  });

  group('Today: a period day that is not logged yet (device: "Period · Day 2" + "Period around Jan 18")', () {
    test('Estimated period days say so, and the headline names the NEXT period', () {
      final s = oneDayLogged();
      final m = TodayModel.from(s, today);
      final h = heroFor(mode: s.mode, p: m.prediction, day: today, starts: s.starts, isBleeding: s.isBleeding);
      expect(h.eyebrow, 'Period · Day 2 (estimated)');
      expect(h.head, startsWith('Next period\naround '));
      expect(h.sub, "Still bleeding? Log today's flow");
    });

    test('Once two or more days are logged and then stop, the period has ended', () {
      bool b(int d) => d >= 100 && d <= 102;
      expect(periodLikelyUnlogged(104, [100], b), isFalse);
      expect(periodLikelyUnlogged(101, [100], (d) => d == 100), isTrue);
      expect(periodLikelyUnlogged(106, [100], (d) => d == 100), isFalse, reason: 'only days 2 to 5');
      expect(dayStatus(day: 101, today: 101, starts: [100], isBleeding: (d) => d == 100), 'Cycle day 2 · Period likely, not logged');
    });

    testWidgets('Today renders that state without overflow, in Dawn and Dusk', (tester) async {
      for (final dusk in [false, true]) {
        await pumpShell(tester, oneDayLogged(), size: const Size(393, 2200), dusk: dusk);
        expect(find.textContaining('(estimated)'), findsOneWidget);
        expect(find.byKey(const ValueKey('watch-cycle')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('Library: topic tiles in a row share one height (device: uneven tiles)', () {
    testWidgets('A two-line topic name does not leave its neighbour short', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(393, 2400));
      showLibrary(tester.element(find.byType(HomeShell)));
      await waitFor(tester, find.byKey(const ValueKey('library-featured')));
      final a = tester.getRect(find.byKey(const ValueKey('library-branch-Cycle basics')));
      final b = tester.getRect(find.byKey(const ValueKey('library-branch-Puberty and first periods')));
      expect(a.top, b.top);
      expect(a.height, b.height);
      expect(tester.takeException(), isNull);
    });
  });

  group('Security: wrong-PIN throttling (a 4-digit PIN has only 10,000 values)', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('laine_m71'));
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('Five wrong PINs lock for 30 s, the lock survives a restart, and the right PIN resets it', () async {
      var now = DateTime(2026, 12, 18, 12);
      final keys = MemoryKeyStore();
      VaultService make() => VaultService(keyStore: keys, directory: () async => dir, iterations: 1000, clock: () => now);
      var v = make();
      await v.setUp(realPin: '2468', decoyPin: '1357');
      await v.lock();
      for (var i = 0; i < 4; i++) {
        expect(await v.unlock('0000'), isNull);
      }
      expect(await v.lockoutRemaining(), Duration.zero, reason: 'no wait for the first 4 slips');
      expect(await v.unlock('0000'), isNull);
      expect(await v.lockoutRemaining(), const Duration(seconds: 30));
      await expectLater(v.unlock('2468'), throwsA(isA<PinLockedOut>()), reason: 'even the right PIN waits');
      v = make();
      expect(await v.lockoutRemaining(), const Duration(seconds: 30), reason: 'restarting the app does not reset it');
      now = now.add(const Duration(seconds: 31));
      expect((await v.unlock('1357'))!.kind, VaultKind.decoy, reason: 'the decoy counts the same way');
      expect(await v.lockoutRemaining(), Duration.zero);
      await v.lock();
      for (var i = 0; i < 12; i++) {
        final w = await v.lockoutRemaining();
        if (w > Duration.zero) now = now.add(w + const Duration(seconds: 1));
        expect(await v.unlock('9999'), isNull);
      }
      expect(await v.lockoutRemaining(), const Duration(minutes: 5), reason: 'waits grow after 10 misses');
      now = DateTime(2030);
      expect(await v.lockoutRemaining(), Duration.zero);
      now = DateTime(2020);
      expect(await v.lockoutRemaining(), lessThanOrEqualTo(const Duration(minutes: 15)), reason: 'a clock set back cannot lock her out longer than one step');
      await v.wipe();
    });

    test('Lockout steps', () {
      expect([for (final f in [1, 4, 5, 9, 10, 14, 15, 40]) pinLockoutFor(f).inSeconds], [0, 0, 30, 30, 300, 300, 900, 900]);
    });
  });

  group('Symptom database operations (real encrypted database)', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('laine_m71db'));
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('Editing one day replaces only that day; clearing a day removes its symptoms and details', () async {
      final db = openEncryptedDatabase(File('${dir.path}/s.db'), '7a' * 32);
      final repo = LaineRepository(db);
      await repo.saveDay(const DayEntry(DayLog(day: 500, symptoms: ['Cramps', 'Headache'], details: {'Cramps': SymptomDetail(severity: 3, note: 'bad')}), null));
      await repo.saveDay(const DayEntry(DayLog(day: 501, symptoms: ['Cramps'], details: {'Cramps': SymptomDetail(severity: 1)}), null));
      // Edit day 500: drop Headache, lower Cramps, add a time.
      await repo.saveDay(const DayEntry(DayLog(day: 500, symptoms: ['Cramps'], details: {'Cramps': SymptomDetail(severity: 2, timeOfDay: 'night')}), null));
      var snap = await repo.load();
      expect(snap.logs[500]!.symptoms, ['Cramps']);
      expect((snap.logs[500]!.details['Cramps']!.severity, snap.logs[500]!.details['Cramps']!.note), (2, null), reason: 'old note gone with the edit');
      expect(snap.logs[501]!.details['Cramps']!.severity, 1, reason: 'other days untouched');
      // Clear day 500 entirely.
      await repo.saveDay(const DayEntry(DayLog(day: 500), null));
      snap = await repo.load();
      expect(snap.logs[500]?.symptoms ?? const [], isEmpty);
      final rows = await db.customSelect('SELECT COUNT(*) AS n FROM symptom_entries WHERE day = 500').getSingle();
      expect(rows.read<int>('n'), 0, reason: 'no orphan rows');
      // Deleting a custom tag removes it from every day.
      await repo.saveDay(const DayEntry(DayLog(day: 502, symptoms: ['tag:Coffee'], details: {'tag:Coffee': SymptomDetail(severity: 1)}), null));
      await repo.deleteTag('Coffee');
      snap = await repo.load();
      expect(snap.logs[502]?.symptoms ?? const [], isNot(contains('tag:Coffee')));
      await db.close();
    });
  });

  group('Library content integrity (v0.7.1)', () {
    final lib = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync());
    test('Every article has sources, a check date and no claim of clinical review', () {
      expect(lib.articles, hasLength(57));
      for (final a in lib.articles) {
        expect(a.sources, isNotEmpty, reason: a.id);
        expect(a.checked, isNotNull, reason: a.id);
        expect(a.review, isNot(ReviewStatus.clinicallyReviewed), reason: 'no OB-GYN has reviewed ${a.id} yet');
      }
      expect(lib.status.toLowerCase(), contains('pending ob-gyn review'));
    });
    test('Every article has a Filipino draft that is labelled as a draft', () {
      for (final a in lib.articles) {
        final tl = a.filipino;
        expect(tl, isNotNull, reason: a.id);
        expect(tl!.reviewed, isFalse, reason: a.id);
        expect(tl.label, contains('draft'));
        expect(tl.title.trim(), isNotEmpty, reason: a.id);
        expect(tl.answer.trim(), isNotEmpty, reason: a.id);
        expect(tl.points.length, a.points.length, reason: '${a.id}: same number of points as English');
      }
    });
  });
}
