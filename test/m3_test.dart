// Milestone 3: guided chat, backup crypto, reminders, updater rules and vault flows.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/backup/backup_codec.dart';
import 'package:laine/data/pin_hash.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/chat.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/reminders.dart';
import 'package:laine/state/session.dart';
import 'package:laine/update/update_manifest.dart';

import 'support.dart';

final List<LibraryArticle> lib = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync()).articles;
final List<String> wordlist = parseWordlist(File(backupWordlistAsset).readAsStringSync());
const ChatContext ctx = ChatContext(mode: LifeMode.cycling, cycleDay: 13);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Ask Laine guided chat', () {
    test('Greeting is warm and context-aware', () {
      expect(chatGreeting(ctx), "Hi — you're on Cycle Day 13. Everything here stays on your phone. What would you like help with?");
      expect(chatGreeting(const ChatContext(mode: LifeMode.pregnant, pregnancyWeek: 20)), contains('week 20 of pregnancy'));
      expect(chatGreeting(const ChatContext(mode: LifeMode.pill, cycleDay: 9)), contains('day 9 of your pill pack'));
    });

    test('Quick-start topics cover the 11 prompts and every one resolves', () {
      expect(quickTopics.map((o) => o.label), containsAll([
        'My period is late', 'I missed a birth control pill', "What's happening in my body today?", //
        'Pain or bleeding with sex', 'PMS vs PMDD', 'Heavy bleeding or clots', 'Emergency contraception (PH)',
        'Irregular cycles & PMOS (PCOS)', 'First periods', 'Pregnancy & postpartum', 'Perimenopause',
      ]));
      for (final o in quickTopics) {
        expect(chatNode(o.next!, ctx).text, isNotEmpty, reason: o.label);
      }
    });

    test('Every option points to a real node, and every article id exists in the library', () {
      final ids = lib.map((a) => a.id).toSet();
      for (final n in chatNodes.values) {
        for (final o in n.options) {
          if (o.next != null) expect(chatNodes.containsKey(o.next) || o.next == 'body', isTrue, reason: '${n.id} -> ${o.next}');
          expect(o.next != null || o.action != null, isTrue, reason: '${n.id}: ${o.label}');
        }
        for (final a in n.articles) {
          expect(ids, contains(a), reason: '${n.id} article $a');
        }
      }
    });

    test('Missed pill: asks how many, then gives PH-aware guidance with no dosing', () {
      final start = chatNode('pill', ctx);
      expect(start.text, contains('How many active pills were missed?'));
      expect(start.options.map((o) => o.label), ['1 pill', '2 or more pills', 'Missed pill + unprotected sex']);
      final end = chatNode(start.options[2].next!, ctx);
      expect(end.text, contains('not registered in the Philippines'));
      expect(end.text, isNot(matches(RegExp(r'\d+\s*(mg|mcg|µg|tablets?)', caseSensitive: false))));
      expect(end.options.map((o) => o.label), containsAll(['Open Doctor Report', 'Ask another topic']));
      expect(end.options.firstWhere((o) => o.label == 'Open Doctor Report').action, ChatAction.report);
    });

    test('Late period branches to testing guidance or a doctor', () {
      final few = chatNode(chatNode('late', ctx).options.first.next!, ctx);
      expect(few.options.map((o) => o.label), ['Yes', 'No']);
      expect(chatNode(few.options.first.next!, ctx).text, contains('pregnancy test'));
      expect(chatNode('late_three', ctx).text, contains('see a doctor'));
    });

    test('Intimacy: pain that keeps happening leads to an OB-GYN and the report', () {
      final pain = chatNode('sex_pain', ctx);
      final repeat = chatNode(pain.options.last.next!, ctx);
      expect(repeat.text, contains('OB-GYN'));
      expect(repeat.articles, contains('dysp'));
    });

    test('Heavy bleeding with faintness is urgent; mood with self-harm thoughts is crisis', () {
      expect(chatNode('heavy_urgent', ctx).urgent, isTrue);
      expect(chatNode('heavy_urgent', ctx).text, contains('911'));
      final mood = chatNode('mood', ctx);
      expect(chatNode(mood.options.last.next!, ctx).crisis, isTrue);
      expect(chatNode('teen', ctx).options, hasLength(4));
    });

    test('Free text: English and Filipino crisis phrases route to crisis help first', () {
      for (final q in ['I want to kill myself', 'gusto kong magpakamatay', 'gusto kong saktan ang sarili', 'ayoko nang mabuhay']) {
        final r = replyTo(q, lib, ctx);
        expect(r.node.crisis, isTrue, reason: q);
        expect(r.articles, isEmpty, reason: q);
      }
    });

    test('Taglish retrieval across the 40+ article library', () {
      expect(lib.length, greaterThanOrEqualTo(40));
      expect(replyTo('masakit ang puson ko', lib, ctx).articles.map((a) => a.id), contains('cramps'));
      expect(replyTo('delay ako ng regla', lib, ctx).articles.map((a) => a.id), contains('late'));
      expect(replyTo('buntis ba ako? pregnancy test', lib, ctx).articles.map((a) => a.id), contains('test'));
      expect(replyTo('may discharge na makati', lib, ctx).articles.map((a) => a.id), contains('discharge'));
      final pill = replyTo('nakalimutan ko ang pills ko', lib, ctx);
      expect(pill.node.options.any((o) => o.next == 'pill'), isTrue, reason: 'offers the guided missed-pill flow');
      expect(replyTo('xyzzy', lib, ctx).articles, isEmpty);
    });

    test('Library covers all 13 branches, with English and Filipino keywords', () {
      final raw = jsonDecode(File(libraryAssetPath).readAsStringSync()) as Map<String, dynamic>;
      final branches = (raw['articles'] as List).map((a) => (a as Map)['branch']).toSet();
      expect(branches.length, 13);
      final tags = lib.map((a) => a.tags).join(' ');
      for (final w in ['regla', 'delay', 'buntis', 'pills', 'masakit', 'puson', 'mens', 'discharge']) {
        expect(tags, contains(w), reason: w);
      }
    });
  });

  group('Encrypted .laine backup', () {
    test('BIP-39 phrases: known vectors and checksum validation', () {
      expect(phraseFromEntropy(Uint8List(16), wordlist).join(' '),
          'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about');
      expect(phraseFromEntropy(Uint8List.fromList(List.filled(16, 0x7f)), wordlist).join(' '),
          'legal winner thank year wave sausage worth useful legal winner thank yellow');
      expect(isValidPhrase(normalizePhrase('Abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon ABOUT'), wordlist), isTrue);
      expect(isValidPhrase(List.filled(12, 'abandon'), wordlist), isFalse, reason: 'bad checksum');
      expect(isValidPhrase(['abandon', 'notaword', ...List.filled(10, 'abandon')], wordlist), isFalse);
      final p = generatePhrase(wordlist);
      expect(p, hasLength(12));
      expect(isValidPhrase(p, wordlist), isTrue);
    });

    test('AES-256-GCM matches a reference implementation', () {
      final ct = aesGcm(true, Uint8List.fromList(List.generate(32, (i) => i)), Uint8List.fromList(List.generate(12, (i) => i)),
          Uint8List.fromList(utf8.encode('laine-aad')), Uint8List.fromList(utf8.encode('hello laine')));
      expect(toHex(ct), '2f67ba77aac5ae7ae42ff2f567d237dc352cd524693b26f3666c15');
    });

    test('PBKDF2 key derivation matches a reference implementation', () {
      final k = pbkdf2Sha256(
          utf8.encode('abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about'),
          utf8.encode('0123456789abcdef'), 2000, 32);
      expect(toHex(k), 'c73b7728ee516ae1151109c5c7c5e256adec21405029289fdad08bd352c57a82');
    });

    final phrase = phraseFromEntropy(Uint8List.fromList(List.generate(16, (i) => i * 7)), wordlist);
    final other = phraseFromEntropy(Uint8List.fromList(List.generate(16, (i) => 255 - i)), wordlist);
    final snapshot = <String, Object?>{'schema': 2, 'tables': {'profiles': [{'id': 1}], 'note': 'ünïcödé ✓'}};

    test('Round trip; header documents the KDF and cipher', () {
      final file = encryptBackup(snapshot, phrase, iterations: 1000);
      expect(ascii.decode(file.sublist(0, 8)), 'LAINEBK1');
      final h = backupHeader(file)!;
      expect(h['kdf'], 'pbkdf2-hmac-sha256');
      expect(h['cipher'], 'aes-256-gcm');
      expect(h['iterations'], 1000);
      expect(h['version'], 1);
      expect(decryptBackup(file, phrase), snapshot);
      expect(utf8.decode(file, allowMalformed: true), isNot(contains('ünïcödé')), reason: 'contents are encrypted');
      expect(backupKdfIterations, greaterThanOrEqualTo(210000));
    });

    test('Wrong phrase and tampering fail cleanly', () {
      final file = encryptBackup(snapshot, phrase, iterations: 1000);
      expect(() => decryptBackup(file, other),
          throwsA(isA<BackupException>().having((e) => e.failure, 'failure', BackupFailure.wrongPhraseOrDamaged)));
      final body = Uint8List.fromList(file)..[file.length - 20] ^= 0x01;
      expect(() => decryptBackup(body, phrase),
          throwsA(isA<BackupException>().having((e) => e.failure, 'failure', BackupFailure.wrongPhraseOrDamaged)));
      final headerText = utf8.decode(file.sublist(12, 12 + ByteData.sublistView(file, 8, 12).getUint32(0)));
      final nonceHex = (jsonDecode(headerText) as Map)['nonce'] as String;
      final swapped = nonceHex.replaceRange(0, 1, nonceHex[0] == 'a' ? 'b' : 'a');
      final tamperedHeader = Uint8List.fromList(latin1.encode(latin1.decode(file).replaceFirst(nonceHex, swapped)));
      expect(() => decryptBackup(tamperedHeader, phrase), throwsA(isA<BackupException>()));
      expect(() => decryptBackup(Uint8List.fromList(utf8.encode('not a backup at all')), phrase),
          throwsA(isA<BackupException>().having((e) => e.failure, 'failure', BackupFailure.notABackup)));
    });
  });

  group('Reminders', () {
    final settings = {
      for (final k in ReminderKind.values) k: ReminderSetting(k, enabled: true, minuteOfDay: defaultReminderMinute[k]!),
    };
    final now = DateTime(2026, 12, 16, 10);

    test('Neutral notifications: every reminder says only "Reminder" / "Check your notes"', () {
      final items = reminderPayload(settings: settings, neutral: true, nextPeriod: const DayRange(0, 0), mode: LifeMode.cycling, now: now);
      final next = today + 10;
      final withPeriod = reminderPayload(
          settings: settings, neutral: true, nextPeriod: DayRange(next, next + 4), mode: LifeMode.cycling, now: now);
      expect(withPeriod, hasLength(3));
      for (final i in [...items, ...withPeriod]) {
        expect(i['title'], 'Reminder');
        expect(i['body'], 'Check your notes');
        final text = '${i['title']} ${i['body']}'.toLowerCase();
        for (final w in ['period', 'pill', 'laine', 'bleed', 'cycle']) {
          expect(text, isNot(contains(w)));
        }
      }
    });

    test('Period reminder fires once, 2 days before the window at 9:00 AM; skipped when past or paused', () {
      final next = today + 10;
      final items = reminderPayload(settings: settings, neutral: false, nextPeriod: DayRange(next, next + 4), mode: LifeMode.cycling, now: now);
      final p = items.firstWhere((i) => i['kind'] == 'period');
      expect(p['daily'], isFalse);
      final at = DateTime.fromMillisecondsSinceEpoch(p['atMillis']! as int);
      expect([at.year, at.month, at.day, at.hour, at.minute], [2026, 12, 24, 9, 0]);
      expect(p['body'], 'Your period may start in about 2 days');
      final daily = items.firstWhere((i) => i['kind'] == 'pill');
      expect([daily['daily'], daily['hour'], daily['minute'], daily['id']], [true, 20, 0, 1]);
      expect(reminderPayload(settings: settings, neutral: true, nextPeriod: DayRange(today, today + 3), mode: LifeMode.cycling, now: now)
          .where((i) => i['kind'] == 'period'), isEmpty, reason: 'already past');
      expect(reminderPayload(settings: settings, neutral: true, nextPeriod: DayRange(next, next + 3), mode: LifeMode.pregnant, now: now)
          .where((i) => i['kind'] == 'period'), isEmpty, reason: 'forecasting paused');
      expect(reminderPayload(settings: defaultReminders(), neutral: true, nextPeriod: null, mode: LifeMode.cycling, now: now), isEmpty);
      expect(formatMinute(20 * 60 + 30), '8:30 PM');
      expect(formatMinute(0), '12:00 AM');
    });
  });

  group('In-app updater rules', () {
    const sha = 'a3f1c2d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90';
    String manifest({String url = latestApkUrl, String s = sha, Object code = 2042}) => jsonEncode({
          'versionName': '0.3.0',
          'versionCode': code,
          'apkUrl': url,
          'sha256': s,
          'sizeBytes': 20834001,
          'notes': 'feat(m3): offline chat',
        });

    test('Parses a valid manifest and compares versionCode', () {
      final m = UpdateManifest.parse(manifest());
      expect([m.versionName, m.versionCode, m.sizeBytes, m.notes], ['0.3.0', 2042, 20834001, 'feat(m3): offline chat']);
      expect(m.sizeLabel, '19.9 MB');
      expect(m.isNewerThan(2041), isTrue);
      expect(m.isNewerThan(2042), isFalse);
      expect(m.isNewerThan(3000), isFalse);
    });

    test('Rejects bad manifests', () {
      for (final bad in [
        '{}',
        'not json',
        '[1,2]',
        manifest(s: 'XYZ'),
        manifest(s: sha.substring(1)),
        manifest(code: '42'),
        manifest(url: 'https://evil.example/Laine.apk'),
        manifest(url: 'http://github.com/Kakashimoto14/Laine/releases/latest/download/Laine-arm64-v8a.apk'),
        manifest(url: 'https://github.com/someone/else/releases/latest/download/x.apk'),
      ]) {
        expect(() => UpdateManifest.parse(bad), throwsFormatException, reason: bad);
      }
    });

    test('Domain allowlist: GitHub hosts over HTTPS only', () {
      expect(isAllowedUpdateUrl(updateManifestUrl), isTrue);
      expect(isAllowedUpdateUrl('https://objects.githubusercontent.com/github-production-release-asset/x'), isTrue);
      expect(isAllowedUpdateUrl('https://release-assets.githubusercontent.com/github-production-release-asset/x'), isTrue);
      for (final bad in [
        'http://github.com/Kakashimoto14/Laine',
        'https://github.com.evil.com/x',
        'https://evilgithub.com/x',
        'https://user:pass@github.com/x',
        'https://github.com:8443/x',
        'ftp://github.com/x',
        'https://api.example.com/x',
        'not a url',
      ]) {
        expect(isAllowedUpdateUrl(bad), isFalse, reason: bad);
      }
    });

    test('SHA-256 mismatch is rejected', () {
      expect(digestMatches(sha, sha), isTrue);
      expect(digestMatches(sha.toUpperCase(), sha), isTrue);
      expect(digestMatches(sha, '${sha.substring(0, 63)}1'), isFalse);
      expect(digestMatches('', sha), isFalse);
      expect(digestMatches('zz${sha.substring(2)}', sha), isFalse);
    });

    test('Auto-check runs at most every 12 hours', () {
      final now = DateTime(2026, 12, 16, 12);
      expect(autoCheckDue(null, now), isTrue);
      expect(autoCheckDue(now.subtract(const Duration(hours: 11)), now), isFalse);
      expect(autoCheckDue(now.subtract(const Duration(hours: 12)), now), isTrue);
    });
  });

  group('Vault flows', () {
    late Directory dir;
    late ProviderContainer container;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('laine_m3');
      final vault = VaultService(keyStore: MemoryKeyStore(), directory: () async => dir, iterations: 1000);
      container = ProviderContainer(overrides: [
        vaultServiceProvider.overrideWithValue(vault),
        todayProvider.overrideWithValue(today),
      ]);
      container.read(sessionProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await container.read(sessionProvider.notifier).setUp('2468', '0000');
    });

    tearDown(() async {
      await container.read(sessionProvider.notifier).lock();
      container.dispose();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    SessionNotifier n() => container.read(sessionProvider.notifier);

    test('Backup export -> wrong phrase rejected without changes -> valid restore round-trip', () async {
      await n().saveDay(entryFrom(const LogDraft({'flow:heavy', 'sym:Cramps'}, LogExtras(moodWeight: 3)), today - 20));
      await n().saveDay(entryFrom(const LogDraft({'flow:medium'}, LogExtras()), today - 19));
      await n().setReminder(const ReminderSetting(ReminderKind.pill, enabled: true, minuteOfDay: 21 * 60));
      final made = await n().createBackup(wordlist);
      expect(made, isNotNull);
      final (phrase, file) = made!;
      expect(isValidPhrase(phrase, wordlist), isTrue);

      // Change data after the backup.
      await n().saveDay(entryFrom(const LogDraft({'flow:light'}, LogExtras()), today - 2));
      expect(container.read(todayModelProvider)!.snapshot.starts, [today - 20, today - 2]);

      final wrong = phraseFromEntropy(Uint8List(16), wordlist);
      await expectLater(n().restoreBackup(file, wrong, wordlist),
          throwsA(isA<BackupException>().having((e) => e.failure, 'failure', BackupFailure.wrongPhraseOrDamaged)));
      await expectLater(n().restoreBackup(file, List.filled(12, 'abandon'), wordlist),
          throwsA(isA<BackupException>().having((e) => e.failure, 'failure', BackupFailure.invalidPhrase)));
      expect(container.read(todayModelProvider)!.snapshot.starts, [today - 20, today - 2], reason: 'untouched');

      await n().restoreBackup(file, phrase, wordlist);
      final m = container.read(todayModelProvider)!;
      expect(m.snapshot.starts, [today - 20], reason: 'restored and predictions recalculated');
      expect(m.snapshot.logs[today - 20]!.symptoms, ['Cramps']);
      expect(m.snapshot.logs[today - 20]!.moodWeight, 3);
      expect(m.snapshot.logs.containsKey(today - 2), isFalse);
      expect(m.snapshot.reminder(ReminderKind.pill).enabled, isTrue);
      expect(m.snapshot.reminder(ReminderKind.pill).minuteOfDay, 21 * 60);
      expect(m.prediction.live, isTrue);

      // Survives a lock and unlock.
      await n().lock();
      expect(await n().unlock('2468'), isTrue);
      expect(container.read(todayModelProvider)!.snapshot.starts, [today - 20]);
    }, timeout: const Timeout(Duration(minutes: 4)));

    test('Backups and reminders are real-vault only', () async {
      await n().lock();
      expect(await n().unlock('0000'), isTrue);
      expect(container.read(sessionProvider).kind, VaultKind.decoy);
      expect(await n().createBackup(wordlist), isNull);
      await n().setReminder(const ReminderSetting(ReminderKind.pill, enabled: true, minuteOfDay: 600));
      expect(container.read(todayModelProvider)!.snapshot.reminder(ReminderKind.pill).enabled, isFalse);
    });

    test('Biometric unlock opens only the real vault, with the real key', () async {
      final vault = container.read(vaultServiceProvider);
      final key = await vault.realDbKeyWhileOpen();
      expect(key, isNotNull);
      await n().lock();
      expect(await vault.unlockWithRealKey('ab' * 32), isNull, reason: 'wrong key never opens anything');
      final v = await vault.unlockWithRealKey(key!);
      expect(v?.kind, VaultKind.real);
      await vault.lock();
      expect(await vault.unlock('0000').then((d) => d?.kind), VaultKind.decoy);
      expect(await vault.realDbKeyWhileOpen(), isNull, reason: 'the decoy session cannot read the real key');
      await vault.lock();
    });
  });

  group('Logger flow icons', () {
    test('Light, Medium and Heavy use outlined, half-filled and solid drops; Flooding uses waves', () {
      expect(tileById['flow:light']!.icon, 'drop');
      expect(tileById['flow:medium']!.icon, 'drop2');
      expect(tileById['flow:heavy']!.icon, 'drop3');
      expect(tileById['flooding']!.icon, 'flood');
      expect(tileById['com:Connected']!.icon, 'link');
    });
  });
}
