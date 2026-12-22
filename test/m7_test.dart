// v0.7.0: symptom details (schema v6 migration on the real encrypted database), symptom
// history, the companion's full state machine, and the refined Today and Library screens.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/database.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/chat.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/symptoms.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/calendar_tab.dart';
import 'package:laine/ui/logger_sheet.dart';
import 'package:laine/ui/shell.dart';
import 'package:laine/ui/symptom_history.dart';
import 'package:laine/ui/bot/laine_bot.dart';
import 'package:laine/ui/bot/speech.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  group('Schema v6 migration (real encrypted database)', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('laine_m7'));
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('A v5 vault upgrades without losing symptoms, and new details round-trip', () async {
      final file = File('${dir.path}/v.db');
      final key = 'cd' * 32;
      var db = openEncryptedDatabase(file, key);
      await LaineRepository(db).saveDay(const DayEntry(
          DayLog(day: 20800, flow: FlowLevel.medium, symptoms: ['Cramps', 'Bloating'], details: {'Cramps': SymptomDetail(severity: 2)}), null));
      // Turn it back into a v5 file: the v6 columns did not exist then.
      await db.customStatement('ALTER TABLE symptom_entries DROP COLUMN time_of_day');
      await db.customStatement('ALTER TABLE symptom_entries DROP COLUMN note');
      await db.customStatement('PRAGMA user_version = 5');
      await db.close();

      db = openEncryptedDatabase(file, key);
      final cols = await db.customSelect('PRAGMA table_info(symptom_entries)').get();
      expect(cols.map((r) => r.read<String>('name')), containsAll(['time_of_day', 'note', 'severity']));
      final repo = LaineRepository(db);
      var snap = await repo.load();
      expect(snap.logs[20800]!.symptoms.toSet(), {'Cramps', 'Bloating'}, reason: 'existing rows are kept');
      expect(snap.logs[20800]!.details['Cramps']!.severity, 2, reason: 'v5 severity survives');
      expect(snap.logs[20800]!.details['Cramps']!.timeOfDay, isNull);
      expect(snap.starts, [20800]);

      await repo.saveDay(const DayEntry(
          DayLog(day: 20800, flow: FlowLevel.medium, symptoms: ['Cramps', 'Bloating'], details: {'Cramps': SymptomDetail(severity: 3, timeOfDay: 'morning', note: '  woke me up  ')}),
          null));
      snap = await repo.load();
      final d = snap.logs[20800]!.details['Cramps']!;
      expect((d.severity, d.timeOfDay, d.note), (3, 'morning', 'woke me up'));
      expect(snap.logs[20800]!.details.containsKey('Bloating'), isFalse);
      final user = await db.customSelect('PRAGMA user_version').getSingle();
      expect(user.read<int>('user_version'), 7);
      await db.close();
    });
  });

  group('Ask Laine understands more', () {
    const lib = [
      LibraryArticle('cramps', 'Period cramps', 'cramps pain belly heat', 'x', branch: 'Pain'),
      LibraryArticle('ovulation', 'When do I ovulate?', 'ovulation egg fertile', 'x', branch: 'Cycle basics'),
      LibraryArticle('heavy', 'How heavy is too heavy?', 'heavy bleeding soaking', 'x', branch: 'Bleeding and flow'),
      LibraryArticle('school', 'Pain at school', 'pain school class', 'x', branch: 'Puberty'),
      LibraryArticle('pelvic', 'Pain between periods', 'pain pelvic side', 'x', branch: 'Pain2'),
    ];

    test('Misspellings are read as the nearest library word, and said out loud', () {
      final r = ask('cramsp relief', lib);
      expect(r.results.first.id, 'cramps');
      expect(r.corrected, {'cramsp': 'cramps'});
      expect(ask('ovualtion', lib).results.first.id, 'ovulation');
      expect(closestWord('banana', {'cramps', 'heavy'}), isNull, reason: 'no wild guesses');
      expect(closestWord('pain', {'rain'}), isNull, reason: 'short words are never "corrected"');
    });

    test('Filipino verb forms reach their root word', () {
      expect(normalizeTaglish('nagdudugo ako'), contains('bleeding'));
      expect(normalizeTaglish('sumakit ang tiyan'), contains('pain'));
      expect(normalizeTaglish('nahihilo ako'), contains('dizzy'));
      expect(normalizeTaglish('nagpapawis ako sa gabi'), contains('sweats'));
      expect(ask('nagdudugo ng malakas', lib).results.first.id, 'heavy');
    });

    test('A short question that fits two topics gets a "which one?" instead of a guess', () {
      final r = ask('pain', lib);
      expect(r.ambiguous, isTrue);
      final reply = replyTo('pain', lib, const ChatContext(mode: LifeMode.cycling));
      expect(reply.node.id, 'clarify');
      expect(reply.node.options.where((o) => o.article != null), hasLength(2));
      expect(ask('heavy bleeding soaking', lib).ambiguous, isFalse);
      // Crisis help is never replaced by a clarifying question.
      expect(replyTo('i want to die', lib, const ChatContext(mode: LifeMode.cycling)).node.crisis, isTrue);
    });
  });

  group('Backups carry symptom details', () {
    test('Export and import keep severity, time and note; old backups without them still import', () async {
      final dir = await Directory.systemTemp.createTemp('laine_m7b');
      addTearDown(() => dir.delete(recursive: true));
      final a = openEncryptedDatabase(File('${dir.path}/a.db'), 'ef' * 32);
      await LaineRepository(a).saveDay(const DayEntry(
          DayLog(day: 300, symptoms: ['Acne'], details: {'Acne': SymptomDetail(severity: 1, timeOfDay: 'all day', note: 'chin')}), null));
      final snap = await LaineRepository(a).exportVault();
      await a.close();
      final b = openEncryptedDatabase(File('${dir.path}/b.db'), '12' * 32);
      await LaineRepository(b).importVault(snap);
      final d = (await LaineRepository(b).load()).logs[300]!.details['Acne']!;
      expect((d.severity, d.timeOfDay, d.note), (1, 'all day', 'chin'));
      // A v0.6.0 backup has no time_of_day or note keys.
      final old = Map<String, Object?>.from(snap);
      final tables = Map<String, Object?>.from(old['tables']! as Map);
      tables['symptom_entries'] = [
        for (final r in tables['symptom_entries']! as List) Map<String, Object?>.from(r as Map)..remove('timeOfDay')..remove('note'),
      ];
      old['tables'] = tables;
      await LaineRepository(b).importVault(old);
      final o = (await LaineRepository(b).load()).logs[300]!;
      expect(o.symptoms, ['Acne']);
      expect(o.details['Acne']!.timeOfDay, isNull);
      await b.close();
    });
  });

  group('Symptom details in the logger draft', () {
    test('Unticking a symptom drops its details; details only exist for picked symptoms', () {
      const log = DayLog(day: 10, symptoms: ['Cramps'], details: {'Cramps': SymptomDetail(severity: 1, note: 'x')});
      final draft = draftFrom(log, null);
      expect(draft.extras.details['Cramps']!.severity, 1);
      final kept = entryFrom(draft, 10);
      expect(kept.log.details['Cramps']!.note, 'x');
      final dropped = entryFrom(LogDraft({...draft.picked}..remove('sym:Cramps'), draft.extras), 10);
      expect(dropped.log.details, isEmpty);
      expect(symptomDescriptions.length, greaterThan(40));
    });
  });

  group('Symptom history', () {
    test('Episodes, severity, usual time and cycle-to-cycle comparison', () {
      final logs = <int, DayLog>{
        for (final d in [100, 101, 102, 130, 131, 160])
          d: DayLog(day: d, symptoms: const ['Headache'], details: {'Headache': SymptomDetail(severity: d == 101 ? 3 : 1, timeOfDay: 'evening')}),
      };
      final eps = episodesOf('Headache', logs, today: 175);
      expect([for (final e in eps) (e.start, e.days, e.maxSeverity)], [(100, 3, 3), (130, 2, 1), (160, 1, 1)]);
      expect(eps.last.ongoing, isFalse);
      final s = summarizeSymptom('Headache', logs, [98, 128, 158], today: 175);
      expect(s.totalDays, 6);
      expect(s.severity, [5, 0, 1]);
      expect(s.commonTime, 'evening');
      expect(s.comparison(), contains('This cycle: 1 day · last cycle: 2 · your usual: 2.5'));
      final one = summarizeSymptom('Headache', logs, [158], today: 175);
      expect(one.comparison(), contains('after 2 full cycles'), reason: 'no comparison from too little data');
      expect(loggedSymptoms(logs, query: 'head').single, ('Headache', 6));
    });

    test('Condition diaries only appear for conditions she turned on', () {
      expect(diariesFor({}, LifeMode.cycling), isEmpty);
      expect(diariesFor({'endo'}, LifeMode.cycling).single.id, 'endo');
    });
  });

  group('Companion state machine', () {
    test('Every state has its own face; sleeping closes the eyes; caring is soft, concerned is sad', () {
      final poses = {for (final s in BotState.values) s: targetPose(s, t: 0, live: false).values};
      expect(BotState.values.length, 9);
      final distinct = {for (final p in poses.values) p.map((v) => v.toStringAsFixed(3)).join(',')};
      expect(distinct.length, BotState.values.length, reason: 'no two states look the same');
      final sleep = BotPose.from(poses[BotState.sleeping]!);
      expect((sleep.eyeOpen, sleep.sleep), (0.0, 1.0));
      expect(BotPose.from(poses[BotState.caring]!).soft, 1);
      expect(BotPose.from(poses[BotState.concerned]!).sad, 1);
      expect(BotPose.from(poses[BotState.curious]!).tilt, greaterThan(0.05));
      // Still poses are deterministic: nothing moves without a ticker.
      expect(targetPose(BotState.happy, t: 3, live: false).values, poses[BotState.happy]);
    });

    test('The mouth only moves for real text: speak() follows the speech track, other states close it', () {
      final c = BotController();
      final track = SpeechTrack.forReply('Hello, I hear you.');
      c.speak(track.openAt(0.1), round: track.roundnessAt(0.1), wide: track.widthAt(0.1));
      expect(c.state, BotState.speaking);
      c.state = BotState.caring;
      expect((c.mouth, c.round, c.wide), (0.0, 0.0, 0.0));
      final n = c.reactionCount;
      c.react(BotReaction.nod);
      expect((c.reactionCount, c.reaction), (n + 1, BotReaction.nod));
    });

    testWidgets('Interruptions are safe: rapid state changes settle and the ticker stops', (tester) async {
      final c = BotController();
      await tester.pumpWidget(MaterialApp(
          theme: LaineTheme.of(dusk: false), home: Scaffold(body: Center(child: LaineBot(controller: c, size: 96, greet: true)))));
      for (final s in [...BotState.values, ...BotState.values.reversed]) {
        c.state = s;
        await tester.pump(const Duration(milliseconds: 40));
      }
      c.react(BotReaction.cheer);
      c.state = BotState.idle;
      await tester.pumpAndSettle();
      final st = tester.state<LaineBotState>(find.byType(LaineBot));
      expect(st.animating, isFalse, reason: 'no continuous animation at rest');
      expect(st.pose, targetPose(BotState.idle, t: 0, live: false).values);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Sleeping never blinks or idles for long; tiny sizes still paint', (tester) async {
      await tester.pumpWidget(MaterialApp(
          theme: LaineTheme.of(dusk: true),
          home: const Scaffold(body: Row(children: [LaineBot(state: BotState.sleeping, size: 24), LaineBot(state: BotState.happy, size: 40)]))));
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      for (final st in tester.stateList<LaineBotState>(find.byType(LaineBot))) {
        expect(st.animating, isFalse);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('Calendar day panel', () {
    test('Facts and estimates are labelled apart; severity shows on symptom chips', () {
      bool bleed(int d) => d >= 100 && d <= 103;
      expect(dayStatus(day: 102, today: 110, starts: [100], isBleeding: bleed), 'Cycle day 3 · Period logged');
      expect(dayStatus(day: 112, today: 110, starts: [100], isBleeding: bleed, fertile: const DayRange(110, 115)), 'Likely fertile (estimate)');
      expect(dayStatus(day: 129, today: 110, starts: [100], isBleeding: bleed, predicted: const PredictedWindow(127, 131, 129)),
          'Period most likely (estimate)');
      expect(dayStatus(day: 50, today: 110, starts: [100], isBleeding: bleed), isNull);
      final chips = dayChips(const DayLog(day: 1, symptoms: ['Cramps'], details: {'Cramps': SymptomDetail(severity: 3, timeOfDay: 'night')}), const []);
      expect(chips.single.label, 'Cramps · Severe · night');
    });
  });

  group('Refined screens', () {
    testWidgets('Today shows the prediction range in words and a short body card', (tester) async {
      final sem = tester.ensureSemantics();
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2400));
      final range = find.byKey(const ValueKey('hero-range'));
      expect(range, findsOneWidget);
      expect(tester.getSemantics(range).label, allOf(contains('likely between'), contains('Most likely')));
      final more = find.byKey(const ValueKey('body-more'));
      if (more.evaluate().isNotEmpty) {
        await tester.tap(more);
        await tester.pumpAndSettle();
        expect(find.text('Less'), findsOneWidget);
      }
      // v0.10.0: one way to do each thing. The + button logs, the Laine card asks, Insights shows
      // regularity, and the most likely date is said once.
      for (final k in ['insight-log', 'insight-reg', 'insight-ask', 'insight-sex']) {
        expect(find.byKey(ValueKey(k)), findsNothing, reason: k);
      }
      expect(find.byKey(const ValueKey('today-companion')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-fab')), findsOneWidget);
      expect(find.textContaining('Most likely'), findsNothing, reason: 'the headline already names that day');
      expect(tester.takeException(), isNull);
      sem.dispose();
    });

    testWidgets('Long safety copy is never shortened', (tester) async {
      // Bleeding for 9 days triggers the prolonged-bleeding copy, which must show in full.
      final snap = regularSnapshot(endOffset: 8);
      final logs = {...snap.logs};
      for (var d = today - 8; d <= today; d++) {
        logs[d] = DayLog(day: d, flow: FlowLevel.medium);
      }
      await pumpShell(tester, VaultSnapshot(mode: snap.mode, starts: snap.starts, logs: logs), size: const Size(390, 2400));
      expect(find.byKey(const ValueKey('body-more')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('Symptom detail and history screens', () {
    testWidgets('Pick a symptom, add severity and a note, and it is saved with the log', (tester) async {
      final fake = await pumpShell(tester, regularSnapshot(), size: const Size(390, 1400));
      // Opened on Symptoms so the tile and its details chip are both on screen.
      showLogger(tester.element(find.byType(HomeShell)), day: today, focus: LogCategory.sym);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tile-sym:Headache')).first);
      await tester.pumpAndSettle();
      final chip = find.byKey(const ValueKey('logger-detail-Headache'));
      await tester.tap(chip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('detail-sev-2')));
      await tester.tap(find.byKey(const ValueKey('detail-time-evening')));
      await tester.enterText(find.byKey(const ValueKey('detail-note')), 'after screen time');
      await tester.tap(find.byKey(const ValueKey('detail-done')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Headache · Moderate', skipOffstage: false), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('logger-save')));
      await tester.pumpAndSettle();
      final d = fake.saved.last.log.details['Headache']!;
      expect((d.severity, d.timeOfDay, d.note), (2, 'evening', 'after screen time'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Symptom history lists logged symptoms and opens a comparison', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 1400));
      showSymptomHistory(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('history-item-Cramps')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('history-compare')), findsOneWidget);
      expect(find.textContaining('your usual'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('history-back')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('history-search')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('history-empty')), findsOneWidget);
    });
  });
}
