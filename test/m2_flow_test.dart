// Milestone 2 end-to-end flows against the real encrypted vault, plus Ask, report and PDF checks.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/rules.dart';
import 'package:laine/report/pdf_report.dart';
import 'package:laine/state/session.dart';
import 'package:laine/ui/calendar_tab.dart' show dayChips;

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Encrypted vault flows', () {
    late Directory dir;
    late ProviderContainer container;
    late VaultService vault;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('laine_m2');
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

    test('Logger save persists to Drift and updates Today and Calendar at once', () async {
      var draft = const LogDraft({}, LogExtras());
      draft = draft.toggle(tileById['flow:medium']!).toggle(tileById['sym:Cramps']!);
      draft = draft.withExtras(draft.extras.copyWith(moodWeight: 0, pain: 6, missedActivity: true));
      expect(draft.count, 3, reason: 'flow + cramps + pain; mood weight 0 is not counted');
      await n().saveDay(entryFrom(draft, today));

      final m = container.read(todayModelProvider)!;
      final log = m.snapshot.logs[today]!;
      expect(log.flow, FlowLevel.medium);
      expect(log.symptoms, ['Cramps']);
      expect(log.moodWeight, 0);
      expect(m.snapshot.starts, [today], reason: 'first bleeding day starts a cycle');
      expect(m.prediction.live, isTrue);
      expect(loggedItemsCount(log), 3);
      final chips = dayChips(log, const []).map((c) => c.label).toList();
      expect(chips, containsAll(['Medium flow', 'Cramps', 'Pain 6/10']));
      expect(chips.any((c) => c.startsWith('Mood')), isFalse, reason: 'never "Mood: None"');

      // Survives locking: the data really is in the encrypted file.
      await n().lock();
      expect(await n().unlock('2468'), isTrue);
      final again = container.read(todayModelProvider)!;
      expect(again.snapshot.logs[today]!.symptoms, ['Cramps']);
      expect(again.snapshot.logs[today]!.pain, 6);
      expect(again.snapshot.logs[today]!.missedActivity, isTrue);
    });

    test('Intimacy, discharge and body measurements round-trip; egg-white refines ovulation', () async {
      var d = const LogDraft({}, LogExtras());
      for (final id in ['prot:unprotected', 'lib:High', 'com:Connected', 'dis:Egg-white', 'lh:positive', 'pill:missed']) {
        d = d.toggle(tileById[id]!);
      }
      d = d.withExtras(d.extras.copyWith(methods: ['Condom'], feelings: ['Playful'], satisfaction: 'Good', bbt: 36.55, sleep: '6 to 8 h', note: 'ok'));
      await n().saveDay(entryFrom(d, today - 1));
      final s = container.read(todayModelProvider)!.snapshot;
      final x = s.intimacyOn(today - 1).single;
      expect([x.protection, x.libido, x.satisfaction], ['unprotected', 'High', 'Good']);
      expect(x.comfort, containsAll(['Connected', 'Playful']));
      expect(x.methods, ['Condom']);
      final l = s.logs[today - 1]!;
      expect([l.discharge, l.mucus, l.lh, l.pill, l.sleep, l.note], ['Egg-white', 'egg-white', 'positive', 'missed', '6 to 8 h', 'ok']);
      expect(l.bbt, closeTo(36.55, 1e-9));
      expect(s.eggWhite, [today - 1]);
      expect(s.lhPositive, [today - 1]);
      final back = draftFrom(l, x);
      expect(back.picked, containsAll(['prot:unprotected', 'lib:High', 'com:Connected', 'dis:Egg-white', 'lh:positive', 'pill:missed']));
      expect(back.extras.feelings, ['Playful']);
    });

    test('Calendar "Edit period dates" marks and unmarks days and recomputes cycle starts live', () async {
      await n().togglePeriodDay(today - 3);
      expect(container.read(todayModelProvider)!.snapshot.starts, [today - 3]);
      await n().togglePeriodDay(today - 2);
      expect(container.read(todayModelProvider)!.snapshot.starts, [today - 3], reason: 'a following day extends the period');
      await n().togglePeriodDay(today - 3);
      expect(container.read(todayModelProvider)!.snapshot.starts, [today - 2], reason: 'unmarking the first day moves the start');
      await n().togglePeriodDay(today - 30);
      final m = container.read(todayModelProvider)!;
      expect(m.snapshot.starts, [today - 30, today - 2]);
      expect(m.cycleLengths, [28]);
      await n().togglePeriodDay(today + 2);
      expect(container.read(todayModelProvider)!.snapshot.isBleeding(today + 2), isFalse, reason: 'future days are blocked');
    });

    test('Decoy PIN set from the real vault opens a separate, empty space', () async {
      await n().saveDay(entryFrom(const LogDraft({'flow:heavy'}, LogExtras()), today));
      await n().setDecoyPin('0000');
      expect(container.read(sessionProvider).hasDecoy, isTrue);
      await n().lock();
      expect(await n().unlock('0000'), isTrue);
      expect(container.read(sessionProvider).kind, VaultKind.decoy);
      expect(container.read(todayModelProvider)!.snapshot.logs, isEmpty);
      expect(container.read(sessionProvider).hasDecoy, isFalse, reason: 'the decoy never reveals that a decoy exists');
    });

    test('Privacy monitor reads the active cipher from the open database', () async {
      final cipher = await n().cipherName();
      expect(cipher, isNotNull);
      expect(cipher, isNotEmpty);
    });

    test('Condition diaries, teen intimacy and neutral notifications persist', () async {
      await n().setConditions({'pcos', 'pmdd'});
      await n().setTeenIntimacy(true);
      await n().setNeutralNotifications(false);
      await n().lock();
      await n().unlock('2468');
      final s = container.read(todayModelProvider)!.snapshot;
      expect(s.conditions, {'pcos', 'pmdd'});
      expect(s.teenIntimacy, isTrue);
      expect(s.neutralNotifications, isFalse);
    });
  });

  group('Ask Laine offline', () {
    final lib = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync());

    test('Bundled JSON library has 40+ draft articles', () {
      expect(lib.articles.length, greaterThanOrEqualTo(40));
      expect(lib.status, contains('Pending OB-GYN review'));
      expect(lib.articles.map((a) => a.id).toSet().length, lib.articles.length);
      final raw = jsonDecode(File(libraryAssetPath).readAsStringSync()) as Map<String, dynamic>;
      expect(raw['articles'], isA<List<dynamic>>());
    });

    test('Stopwords never match on their own: "my period is late" returns only the late article', () {
      expect(ask('my period is late', lib.articles).results.map((a) => a.id), ['late']);
      expect(ask('what is normal?', lib.articles).results, isEmpty);
      expect(ask('is my discharge normal', lib.articles).results.map((a) => a.id), contains('discharge'));
    });

    test('Crisis words route to help first, in English and Filipino', () {
      for (final q in ['I want to end my life', 'thinking about suicide', 'Gusto kong magpakamatay', 'gusto kong saktan ang sarili']) {
        final r = ask(q, lib.articles);
        expect(r.crisis, isTrue, reason: q);
        expect(r.results, isEmpty, reason: q);
      }
      expect(ask('I hurt myself', const []).crisis, isTrue, reason: 'crisis routing works even without the library');
    });
  });

  group('Doctor report and PDF', () {
    // Two cycles of mood ratings (heavy before the period), one episode of pain with sex.
    VaultSnapshot pmddSnapshot() {
      final base = regularSnapshot();
      final logs = {...base.logs};
      final s = base.starts;
      for (var c = s.length - 3; c < s.length - 1; c++) {
        final len = s[c + 1] - s[c];
        for (var cd = 6; cd <= 10; cd++) {
          final d = s[c] + cd - 1;
          logs[d] = DayLog(day: d, moodWeight: 0);
        }
        for (var cd = len - 5; cd <= len; cd++) {
          final d = s[c] + cd - 1;
          logs[d] = DayLog(day: d, moodWeight: 3, symptoms: const ['Bloating']);
        }
      }
      return VaultSnapshot(
        starts: s,
        logs: logs,
        intimacy: [IntimacyEntry(day: today - 41, protection: 'protected', pain: true)],
      );
    }

    test('PMDD pattern syncs into "Things to ask about"; never "Nothing flagged" when flagged', () {
      final m = TodayModel.from(pmddSnapshot(), today);
      expect(m.pmdd.notable, isTrue);
      final r = m.report;
      expect(r.asks.any((a) => a.startsWith('My mood feels noticeably heavier before my period')), isTrue);
      expect(r.plainText, isNot(contains('Nothing flagged')));
      expect(r.plainText, contains('Things I want to ask about:'));
    });

    test('Singular and plural counts read naturally ("1 time (Nov 5)")', () {
      final r = TodayModel.from(pmddSnapshot(), today).report;
      final sex = r.rows.firstWhere((x) => x.$1 == 'Pain or bleeding with sex').$2;
      expect(sex, matches(RegExp(r'^1 time \([A-Z][a-z]{2} \d{1,2}\)$')));
      final empty = TodayModel.from(regularSnapshot(), today).report;
      expect(empty.rows.firstWhere((x) => x.$1 == 'Pain or bleeding with sex').$2, 'None logged');
      expect(empty.asks, isEmpty);
      expect(empty.plainText, contains('- Nothing flagged'));
    });

    test('Offline PDF: valid, non-empty bytes made on the device', () async {
      final r = TodayModel.from(pmddSnapshot(), today).report;
      final bytes = await buildReportPdf(r);
      expect(bytes.length, greaterThan(1500));
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
      final tail = latin1.decode(bytes.sublist(bytes.length - 64));
      expect(tail, contains('%%EOF'));
    });

    test('PDF text is mapped to characters the built-in fonts can draw', () {
      final s = pdfSafe('Range 24–38 · it’s ≥ 1.0 “quoted” 36.5 °C — ok…');
      expect(s.runes.every((r) => r <= 0xFF), isTrue);
      expect(s, contains('24-38'));
      expect(s, contains('°C'));
    });
  });

  group('Logger catalogue', () {
    test('72 searchable symptoms and discharge types', () {
      expect(symptomCount, 72);
      expect(allTiles.map((t) => t.id).toSet().length, allTiles.length, reason: 'tile ids are unique');
    });

    test('Groups are exclusive and flooding implies heavy flow', () {
      var d = const LogDraft({}, LogExtras());
      d = d.toggle(tileById['flow:light']!).toggle(tileById['flow:medium']!);
      expect(d.picked.where((k) => k.startsWith('flow:')), ['flow:medium']);
      d = d.toggle(tileById['flooding']!);
      expect(d.picked, containsAll(['flooding', 'flow:heavy']));
      expect(entryFrom(d, today).log.flow, FlowLevel.heavy);
    });

    test('Intimacy is dropped when the life stage hides it', () {
      final d = const LogDraft({'prot:protected', 'sym:Cramps'}, LogExtras());
      expect(entryFrom(d, today, allowIntimacy: false).intimacy, isNull);
      expect(entryFrom(d, today).intimacy?.protection, 'protected');
    });

    test('Quick tap shows the 4 most frequent items', () {
      final logs = [
        for (var i = 0; i < 6; i++) DayLog(day: today - i, symptoms: const ['Headache']),
        for (var i = 0; i < 3; i++) DayLog(day: today - 10 - i, symptoms: const ['Acne']),
      ];
      final ids = frequentTiles(logs).map((t) => t.id).toList();
      expect(ids, hasLength(4));
      expect(ids.take(2), ['sym:Headache', 'sym:Acne']);
    });
  });
}
