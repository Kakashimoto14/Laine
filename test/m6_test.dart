// v0.6.0: the robot companion (states, battery-aware ticker, speech-synced mouth), Taglish
// Ask, the library's sources and review status, bookmarks and progress, prediction
// transparency and insight evidence.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/state/session.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/ask_sheet.dart';
import 'package:laine/ui/bot/laine_bot.dart';
import 'package:laine/ui/bot/speech.dart';
import 'package:laine/ui/library_screen.dart';
import 'package:laine/ui/painters.dart';
import 'package:laine/ui/sheets.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

class M6Session extends FakeSession {
  M6Session(super.initial);
  final List<(String, bool)> bookmarks = [];
  final List<(String, int)> progress = [];

  @override
  Future<void> setBookmark(String id, bool on) async => bookmarks.add((id, on));

  @override
  Future<void> markArticle(String id, int p) async => progress.add((id, p));
}

List<LibraryArticle> _lib() => AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync()).articles;

Future<M6Session> pumpOpen(WidgetTester tester, void Function(BuildContext) open, {VaultSnapshot? snap, Size size = const Size(390, 844)}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = size * 3;
  addTearDown(tester.view.reset);
  final fake = M6Session(unlocked(snap ?? regularSnapshot()));
  await tester.pumpWidget(ProviderScope(
    overrides: [todayProvider.overrideWithValue(today), sessionProvider.overrideWith(() => fake)],
    child: MaterialApp(
      theme: LaineTheme.of(dusk: false),
      home: Scaffold(body: Builder(builder: (c) => Center(child: TextButton(onPressed: () => open(c), child: const Text('open'))))),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return fake;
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

  group('Speech-synced mouth', () {
    test('The mouth follows the actual letters of the reply', () {
      final open = SpeechTrack.forReply('aaaa');
      final closed = SpeechTrack.forReply('mmmm');
      expect(open.openAt(0.3), greaterThan(0.5));
      expect(closed.openAt(0.3), lessThan(0.05));
      final t = SpeechTrack.forReply('Hello there', ['Drink water.']);
      expect(t.words, ['Hello', 'there', 'Drink', 'water.']);
      expect(t.openAt(0), 0);
      expect(t.openAt(1), 0, reason: 'closes when the reveal ends');
      expect(t.charAt(0.01), 'H');
      final samples = [for (var i = 1; i < 100; i++) t.openAt(i / 100)];
      expect(samples.toSet().length, greaterThan(10), reason: 'not a fixed loop');
      expect(samples.any((v) => v == 0), isTrue, reason: 'rests between words');
      expect(SpeechTrack.forReply('oooo').roundOpenAt(0.4), isTrue);
    });
  });

  group('Ask Laine: Filipino and Taglish', () {
    test('Phrases map to the right topics', () {
      final lib = _lib();
      expect(normalizeTaglish('masakit ang puson ko'), contains('cramps'));
      expect(ask('masakit ang puson ko', lib).results.map((a) => a.id), contains('cramps'));
      expect(ask('may lumalabas na puti at makati', lib).results.map((a) => a.id), anyOf(contains('discharge'), contains('yeast')));
      expect(ask('malakas ang regla ko', lib).results.map((a) => a.id), contains('heavy'));
      expect(ask('nahihilo at pagod lagi', lib).results.map((a) => a.id), contains('anemia'));
      expect(looksFilipino('bakit masakit ang puson ko'), isTrue);
      expect(looksFilipino('why do I get cramps'), isFalse);
      expect(ask('gusto kong magpakamatay', lib).crisis, isTrue, reason: 'crisis routing is unchanged');
    });
  });

  group('Library quality', () {
    test('Every article shows sources and an honest review state', () {
      final lib = _lib();
      expect(lib, hasLength(49));
      expect({for (final a in lib) a.branch}, hasLength(13));
      final raw = jsonDecode(File(libraryAssetPath).readAsStringSync()) as Map<String, dynamic>;
      expect(raw['status'], contains('Pending OB-GYN review'));
      for (final a in lib) {
        expect(a.review, isNot(ReviewStatus.clinicallyReviewed), reason: '${a.id}: no clinical review has happened yet');
        if (a.review == ReviewStatus.clinicallyReviewed) expect(a.reviewer, isNotNull);
        expect(a.reviewLine, contains('Not yet reviewed by an OB-GYN'), reason: a.id);
        for (final s in a.sources) {
          expect(s.org.trim(), isNotEmpty, reason: a.id);
          expect(s.title.trim(), isNotEmpty, reason: a.id);
          if (s.url != null) expect(s.url, startsWith('https://'), reason: a.id);
        }
        expect(a.sources.isEmpty, a.review == ReviewStatus.needsSources, reason: a.id);
      }
      expect(lib.where((a) => a.sources.isNotEmpty).length, greaterThanOrEqualTo(49));
      final pcos = lib.firstWhere((a) => a.id == 'pcos');
      expect(pcos.body, contains('PMOS'), reason: 'PCOS was renamed PMOS in 2026');
      expect(monthLabel('2026-12'), 'Dec 2026');
    });

    test('Related articles and library search', () {
      final lib = _lib();
      final cramps = lib.firstWhere((a) => a.id == 'cramps');
      final rel = relatedArticles(cramps, lib);
      expect(rel, isNotEmpty);
      expect(rel.first.branch, cramps.branch);
      expect(rel.map((a) => a.id), isNot(contains('cramps')));
      expect(searchLibrary('regla', lib), isNotEmpty);
      expect(searchLibrary('', lib), hasLength(49));
      expect(searchLibrary('endometriosis', lib).first.id, 'endo');
    });

    test('Bookmarks and reading progress persist, only move forward, and back up', () async {
      final dir = await Directory.systemTemp.createTemp('laine_m6');
      final vault = VaultService(keyStore: MemoryKeyStore(), directory: () async => dir, iterations: 1000);
      addTearDown(() async {
        await vault.lock();
        await dir.delete(recursive: true);
      });
      final v = await vault.setUp(realPin: '2468', decoyPin: '0000');
      final r = LaineRepository(v.db);
      await r.setArticleState('cramps', progress: 2, day: 20800);
      await r.setArticleState('cramps', progress: 1, day: 20801);
      await r.setArticleState('cramps', bookmarked: true, day: 20801);
      await r.setArticleState('pcos', progress: 1, day: 20801);
      var s = await r.load();
      expect(s.articles['cramps'], (true, 2));
      expect(s.articles['pcos'], (false, 1));
      final dump = await r.exportVault();
      expect(dump['schema'], LaineRepository.snapshotSchema);
      await r.setArticleState('cramps', bookmarked: false, day: 20802);
      await r.importVault(dump);
      s = await r.load();
      expect(s.articles['cramps'], (true, 2));
    });
  });

  group('Transparency', () {
    test('Why the estimate moves, by life stage; gentler long gaps in perimenopause', () {
      expect(whyEstimateMoves(LifeMode.cycling, cycles: 1).first, contains('population averages'));
      expect(whyEstimateMoves(LifeMode.teen, cycles: 5).join(' '), contains('21 to 45 days'));
      expect(whyEstimateMoves(LifeMode.peri, cycles: 5).join(' '), contains('perimenopause'));
      final base = regularSnapshot(endOffset: 80);
      final m = TodayModel.from(base, today);
      final peri = heroFor(mode: LifeMode.peri, p: m.prediction, day: today, starts: base.starts, isBleeding: base.isBleeding);
      expect(peri.sub, contains('common in perimenopause'));
      expect(peri.head, isNot(contains('Late')));
    });
  });

  group('Companion', () {
    testWidgets('Idles briefly, then rests: no frames while still', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: LaineTheme.of(dusk: false), home: const Scaffold(body: Center(child: LaineBot(size: 120)))));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'breathing and blinking at first');
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'comes to rest; no infinite idle loop');
      await tester.tap(find.byType(LaineBot));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'a tap wakes it');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('Reduced motion shows a still pose; every state paints in Dawn and Dusk', (tester) async {
      for (final dusk in [false, true]) {
        await tester.pumpWidget(MaterialApp(
          theme: LaineTheme.of(dusk: dusk),
          builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
          home: Scaffold(body: Wrap(children: [for (final s in BotState.values) LaineBot(key: ValueKey('$dusk-$s'), state: s, size: 72)])),
        ));
        // Settles at once: under reduced motion the robot never starts its ticker.
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(find.byType(LaineBot), findsNWidgets(BotState.values.length));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('Ask Laine: listens, thinks, speaks with a moving mouth, then settles', (tester) async {
      await pumpOpen(tester, (c) => showAskSheet(c));
      await waitFor(tester, find.byKey(const ValueKey('chat-ready')));
      await tester.enterText(find.byKey(const ValueKey('chat-input')), 'cramps relief');
      await tester.pump();
      final bot = tester.widget<LaineBot>(find.byType(LaineBot).first);
      final c = bot.controller!;
      expect(c.state, BotState.listening);
      await tester.tap(find.byKey(const ValueKey('chat-send')));
      await tester.pump();
      expect(c.state, BotState.thinking);
      await tester.pump(const Duration(milliseconds: 340));
      expect(c.state, BotState.speaking);
      final mouths = <double>[];
      for (var i = 0; i < 40 && c.state == BotState.speaking; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        mouths.add(c.mouth);
      }
      expect(mouths.any((m) => m > 0.3), isTrue, reason: 'the mouth opens on vowels');
      expect(mouths.any((m) => m < 0.1), isTrue, reason: 'and closes between words');
      await tester.pumpAndSettle();
      expect(c.state, BotState.idle);
      expect(c.mouth, 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('The new mark paints at small sizes', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Row(children: [for (final s in [16.0, 28.0, 96.0]) LaineMark(color: const Color(0xFFB9475F), size: s)])));
      expect(find.byType(LaineMark), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });
  });

  group('Library and transparency screens', () {
    testWidgets('Search, open an article with sources and review line, save it', (tester) async {
      final fake = await pumpOpen(tester, showLibrary);
      // Browse first: a featured article and topic tiles; search switches to a list.
      await waitFor(tester, find.byKey(const ValueKey('library-featured')));
      expect(find.textContaining('49 articles'), findsOneWidget);
      expect(find.byKey(const ValueKey('library-branch-Pain')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('library-search')), 'puson');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('library-item-cramps')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('library-item-cramps')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('article-sources')), findsOneWidget);
      expect(find.textContaining('AAFP'), findsWidgets);
      expect(find.textContaining('Not yet reviewed by an OB-GYN'), findsOneWidget);
      expect(fake.progress, contains(('cramps', 1)));
      await tester.tap(find.byKey(const ValueKey('article-save')));
      await tester.pump();
      expect(fake.bookmarks, [('cramps', true)]);
      await tester.drag(find.byKey(const ValueKey('article-cramps')), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(fake.progress, contains(('cramps', 2)), reason: 'read to the end');
      expect(find.textContaining('Related'), findsOneWidget);
    });

    testWidgets('How Laine calculated this: why it moves, and not birth control', (tester) async {
      await pumpOpen(tester, showWhySheet, size: const Size(390, 2400));
      expect(find.byKey(const ValueKey('why-changes'), skipOffstage: false), findsOneWidget);
      expect(find.byKey(const ValueKey('why-not-contraception'), skipOffstage: false), findsOneWidget);
    });

    testWidgets('Today shows the companion card; Insights compares cycles with evidence', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2600));
      expect(find.byKey(const ValueKey('today-companion'), skipOffstage: false), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav-insights')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cycle-compare'), skipOffstage: false), findsOneWidget);
      expect(find.byKey(const ValueKey('patterns-evidence'), skipOffstage: false), findsOneWidget);
      expect(find.textContaining('not what causes it', skipOffstage: false), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cal-not-contraception'), skipOffstage: false), findsOneWidget);
    });
  });
}
