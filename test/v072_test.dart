// v0.7.2 security, data-safety, Partner Mode v2, and clinical-safety regression tests.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/backup/backup_codec.dart';
import 'package:laine/data/app_prefs.dart';
import 'package:laine/data/database.dart';
import 'package:laine/data/flo_importer.dart';
import 'package:laine/data/pin_hash.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/chat.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/log_feedback.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/partner.dart';
import 'package:laine/engine/predictor.dart';
import 'package:laine/engine/pregnancy_tools.dart';
import 'package:laine/engine/rules.dart';
import 'package:laine/engine/stories.dart';
import 'package:laine/partner/partner_crypto.dart';
import 'package:laine/partner/relay_client.dart';
import 'package:laine/state/onboarding_state.dart';
import 'package:laine/state/partner_state.dart';
import 'package:laine/state/session.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/bot/laine_bot.dart';
import 'package:laine/ui/companion.dart';
import 'package:laine/ui/library_screen.dart';
import 'package:laine/ui/you_tab.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final lib = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync()).articles;
  const today = 20804;

  // ---------------------------------------------------------------------------
  // Phase 1: Storage, PIN-wrapped DEK, migration, Change PIN, monotonic lockout
  // ---------------------------------------------------------------------------

  group('Phase 1: Vault key hierarchy & hardening', () {
    test('defaultSecureStorage sets resetOnError=false and unlocked_this_device', () {
      expect(defaultSecureStorage.aOptions.params['resetOnError'], 'false');
      expect(defaultSecureStorage.iOptions.accessibility, KeychainAccessibility.unlocked_this_device);
    });

    test('PIN-wrapped DEK stores zero raw dbkey, supports changeRealPin & removeDecoyPin', () async {
      final dir = await Directory.systemTemp.createTemp('laine_v072_vault');
      final keys = MemoryKeyStore();
      final vault = VaultService(keyStore: keys, directory: () async => dir, iterations: 1000);
      addTearDown(() async {
        await vault.lock();
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      final real = await vault.setUp(realPin: '135790', decoyPin: '246810');
      await LaineRepository(real.db).setFlow(today, FlowLevel.medium);
      expect(await vault.pinLength(), 6);
      expect(keys.values['laine.real.dbkey'], isNull);
      expect(keys.values['laine.decoy.dbkey'], isNull);
      expect(keys.values['laine.real.wrapped_dek'], isNotNull);
      expect(keys.values['laine.decoy.wrapped_dek'], isNotNull);

      // While a decoy exists, the PIN length cannot change (v0.7.4): the decoy would become
      // impossible to enter on the lock screen.
      await expectLater(vault.changeRealPin(currentPin: '135790', newPin: '4321'), throwsA(isA<PinSetupError>()));
      expect(await vault.pinLength(), 6);

      // Remove decoy PIN deletes laine_decoy.db and decoy slot.
      await vault.removeDecoyPin();
      expect(await vault.hasDecoy(), isFalse);
      expect(keys.values['laine.decoy.wrapped_dek'], isNull);
      expect(await (await vault.fileFor(VaultKind.decoy)).exists(), isFalse);

      // Change real PIN from 6 digits to 4 digits without losing data.
      await vault.changeRealPin(currentPin: '135790', newPin: '4321');
      expect(await vault.pinLength(), 4);
      await vault.lock();

      expect(await vault.unlock('135790'), isNull);
      expect(await vault.unlock('246810'), isNull);
      final reopened = await vault.unlock('4321');
      expect(reopened, isNotNull);
      expect(reopened!.kind, VaultKind.real);
      expect((await LaineRepository(reopened.db).load()).starts, [today]);
    });

    test('Transparent v0.7.1 legacy dbkey migration preserves real encrypted SQLite data', () async {
      final dir = await Directory.systemTemp.createTemp('laine_v072_mig');
      final keys = MemoryKeyStore();
      final legacyDbKey = toHex(randomBytes(32));
      final legacySaltBytes = randomBytes(16);
      final legacySalt = toHex(legacySaltBytes);
      final legacyHash = toHex(await hashPin('2468', legacySaltBytes, iterations: 1000));

      final vault = VaultService(keyStore: keys, directory: () async => dir, iterations: 1000);
      addTearDown(() async {
        await vault.lock();
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      // Seed a legacy v0.7.1 keystore & real encrypted DB on disk.
      final dbFile = await vault.fileFor(VaultKind.real);
      final legacyDb = openEncryptedDatabase(dbFile, legacyDbKey);
      await LaineRepository(legacyDb).setFlow(today - 2, FlowLevel.heavy);
      await legacyDb.close();

      await keys.write('laine.real.salt', legacySalt);
      await keys.write('laine.real.hash', legacyHash);
      await keys.write('laine.real.dbkey', legacyDbKey);

      expect(await vault.isSetUp(), isTrue);
      expect(await vault.pinLength(), 4, reason: 'legacy vaults default to 4 digits');

      // Unlocking with the legacy PIN migrates transparently to wrapped_dek and deletes raw dbkey.
      final opened = await vault.unlock('2468');
      expect(opened, isNotNull);
      expect(opened!.kind, VaultKind.real);
      final snap = await LaineRepository(opened.db).load();
      expect(snap.logs[today - 2]?.flow, FlowLevel.heavy);
      expect(keys.values['laine.real.wrapped_dek'], isNotNull);
      expect(keys.values['laine.real.dbkey'], isNull, reason: 'legacy raw dbkey deleted after migration');
      expect(keys.values['laine.real.hash'], isNull);
      expect(keys.values['laine.real.salt'], isNull);

      // Re-unlock works using the newly wrapped DEK.
      await vault.lock();
      final second = await vault.unlock('2468');
      expect(second, isNotNull);
      expect((await LaineRepository(second!.db).load()).logs[today - 2]?.flow, FlowLevel.heavy);
    });

    test('Monotonic uptime lockout resists wall-clock +24h advance and reboot', () async {
      final dir = await Directory.systemTemp.createTemp('laine_v072_lockout');
      final keys = MemoryKeyStore();
      var wall = DateTime(2026, 12, 20, 10, 0);
      var uptimeMs = 100000;
      var bootCount = 1;
      final vault = VaultService(
        keyStore: keys,
        directory: () async => dir,
        iterations: 1000,
        clock: () => wall,
        uptime: () async => (uptimeMs: uptimeMs, bootCount: bootCount),
      );
      addTearDown(() async {
        await vault.lock();
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      await vault.setUp(realPin: '123456');
      await vault.lock();

      // 5 wrong attempts trigger a 30-second lockout.
      for (var i = 0; i < 5; i++) {
        expect(await vault.unlock('000000'), isNull);
      }
      expect(await vault.lockoutRemaining(), greaterThan(const Duration(seconds: 25)));

      // Advancing the wall clock +24 hours does NOT bypass uptime-based lockout.
      wall = wall.add(const Duration(hours: 24));
      expect(await vault.lockoutRemaining(), greaterThan(const Duration(seconds: 25)));
      await expectLater(vault.unlock('123456'), throwsA(isA<PinLockedOut>()));

      // Rebooting (bootCount increments, uptime resets to 0) re-anchors the remaining lockout instead of clearing it.
      bootCount = 2;
      uptimeMs = 1000;
      expect(await vault.lockoutRemaining(), greaterThan(const Duration(seconds: 20)));

      // Once monotonic uptime advances past 30s, unlock succeeds.
      uptimeMs += 31000;
      expect(await vault.lockoutRemaining(), Duration.zero);
      final v = await vault.unlock('123456');
      expect(v?.kind, VaultKind.real);
    });

    test('fromHex rejects odd-length and non-hex strings strictly', () {
      expect(() => fromHex('abc'), throwsFormatException);
      expect(() => fromHex('zzzz'), throwsFormatException);
      expect(fromHex('deadbeef'), Uint8List.fromList([0xde, 0xad, 0xbe, 0xef]));
    });
  });

  // ---------------------------------------------------------------------------
  // Phase 2: Decoy wipe isolation, backup fuzzing, Flo import merge, schema sync
  // ---------------------------------------------------------------------------

  group('Phase 2: Decoy isolation, backup hardening & import merge', () {
    test('Decoy wipeDecoyOnly preserves real vault, real keys, and real data 100%', () async {
      final dir = await Directory.systemTemp.createTemp('laine_v072_decoy');
      final keys = MemoryKeyStore();
      final vault = VaultService(keyStore: keys, directory: () async => dir, iterations: 1000);
      addTearDown(() async {
        await vault.lock();
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      final real = await vault.setUp(realPin: '111111', decoyPin: '222222');
      await LaineRepository(real.db).setFlow(today, FlowLevel.heavy);
      await vault.lock();

      final decoy = await vault.unlock('222222');
      expect(decoy!.kind, VaultKind.decoy);
      await LaineRepository(decoy.db).setFlow(today - 1, FlowLevel.light);

      // Wiping from decoy deletes only laine_decoy.db, never laine_real.db or real keys.
      await vault.wipeDecoyOnly();
      expect(await (await vault.fileFor(VaultKind.decoy)).exists(), isFalse);
      expect(await (await vault.fileFor(VaultKind.real)).exists(), isTrue);
      expect(keys.values['laine.real.wrapped_dek'], isNotNull);

      final realAgain = await vault.unlock('111111');
      expect(realAgain?.kind, VaultKind.real);
      expect((await LaineRepository(realAgain!.db).load()).logs[today]?.flow, FlowLevel.heavy);
    });

    test('importHistory preserves imported flow/notes on symptom-only days', () async {
      final dir = await Directory.systemTemp.createTemp('laine_v072_import');
      final vault = VaultService(keyStore: MemoryKeyStore(), directory: () async => dir, iterations: 1000);
      addTearDown(() async {
        await vault.lock();
        if (await dir.exists()) await dir.delete(recursive: true);
      });

      final real = await vault.setUp(realPin: '123456');
      final repo = LaineRepository(real.db);
      // Pre-existing day with ONLY a symptom (no day_logs row or empty flow).
      await repo.saveDay(DayEntry(DayLog(day: today - 5, symptoms: const ['Headache']), null));

      // Import Flo history for that exact day with flow + note.
      final impDay = ImportedDay(today - 5)
        ..flow = FlowLevel.medium
        ..symptoms.add('Cramps')
        ..notes.add('Imported note');
      final res = await repo.importHistory(HistoryImport(
        source: 'flo-json',
        periods: [DayRange(today - 5, today - 2)],
        days: {today - 5: impDay},
        skipped: const {},
      ));
      expect(res.newDays + res.mergedDays, 1);
      final snap = await repo.load();
      expect(snap.logs[today - 5]?.flow, FlowLevel.medium);
      expect(snap.logs[today - 5]?.note, contains('Imported note'));
      expect(snap.logs[today - 5]?.symptoms, containsAll(['Headache', 'Cramps']));
    });

    test('Backup codec rejects DoS iterations, version 0, odd hex, and invalid payloads', () {
      final words = parseWordlist(File('assets/backup/bip39_english.txt').readAsStringSync());
      final phrase = generatePhrase(words);
      final valid = encryptBackup({'schema': LaineRepository.snapshotSchema, 'hello': 'world'}, phrase, iterations: 1000);
      expect(decryptBackup(valid, phrase)['hello'], 'world');

      Uint8List craft(Map<String, Object?> hdr, Uint8List body) {
        final hb = utf8.encode(jsonEncode(hdr));
        final len = ByteData(4)..setUint32(0, hb.length);
        return (BytesBuilder()
              ..add(ascii.encode(backupMagic))
              ..add(len.buffer.asUint8List())
              ..add(hb)
              ..add(body))
            .toBytes();
      }

      // 1) Excess iterations (DoS)
      expect(
        () => decryptBackup(
          craft({
            'format': 'laine-backup',
            'version': 1,
            'kdf': 'pbkdf2-hmac-sha256',
            'iterations': 1000000000,
            'cipher': 'aes-256-gcm',
            'salt': '00' * 16,
            'nonce': '00' * 12,
          }, Uint8List(32)),
          phrase,
        ),
        throwsA(isA<BackupException>()),
      );

      // 2) Version 0
      expect(
        () => decryptBackup(
          craft({
            'format': 'laine-backup',
            'version': 0,
            'kdf': 'pbkdf2-hmac-sha256',
            'iterations': 1000,
            'cipher': 'aes-256-gcm',
            'salt': '00' * 16,
            'nonce': '00' * 12,
          }, Uint8List(32)),
          phrase,
        ),
        throwsA(isA<BackupException>()),
      );

      // 3) Odd-length hex salt
      expect(
        () => decryptBackup(
          craft({
            'format': 'laine-backup',
            'version': 1,
            'kdf': 'pbkdf2-hmac-sha256',
            'iterations': 1000,
            'cipher': 'aes-256-gcm',
            'salt': 'abc',
            'nonce': '00' * 12,
          }, Uint8List(32)),
          phrase,
        ),
        throwsA(isA<BackupException>()),
      );
    });

    test('OnboardingNotifier.reset clears cached Flo history', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final n = container.read(onboardingProvider.notifier);
      n.setHistory(HistoryImport(source: 'flo-json', periods: [DayRange(today - 10, today - 6)], days: const {}, skipped: const {}));
      n.choosePartner(true);
      expect(container.read(onboardingProvider).history, isNotNull);
      expect(container.read(onboardingProvider).partnerOnly, isTrue);
      n.reset();
      expect(container.read(onboardingProvider).history, isNull);
      expect(container.read(onboardingProvider).partnerOnly, isFalse);
      expect(container.read(onboardingProvider).step, OnboardingStep.welcome);
    });
  });

  // ---------------------------------------------------------------------------
  // Phase 3: Partner Mode v2 crypto, header tamper, rollback seq, key rotation
  // ---------------------------------------------------------------------------

  group('Phase 3: Partner Mode v2 hardening', () {
    test('128-bit Crockford Base32 invite code tolerates lookalikes & rejects header tamper', () {
      final room = PartnerRoom.generate();
      final code = newPairingCode();
      final formatted = formatPairingCode(code);
      expect(normalizePairingCode(formatted.toLowerCase().replaceAll('1', 'l').replaceAll('0', 'o')), code);

      final sealed = sealHandshake(room, code);
      final m = jsonDecode(utf8.decode(base64Decode(sealed))) as Map<String, dynamic>;
      // Tampering with salt in header must fail GCM AAD authentication.
      final badSalt = 'ff${(m['salt'] as String).substring(2)}';
      final tamperedHdr = base64Encode(utf8.encode(jsonEncode({...m, 'salt': badSalt})));
      expect(() => openHandshake(tamperedHdr, code), throwsA(isA<PartnerCryptoException>()));
    });

    test('Viewer rejects rollback to older seq while accepting refresh of same/newer seq', () async {
      final relay = MemoryPartnerRelay();
      final keys = MemoryKeyStore();
      final room = PartnerRoom.generate();
      final code = newPairingCode();
      await relay.createPairing(pairingLookup(code), sealHandshake(room, code));

      final pred = predict(const PredictInput(today: today, mode: LifeMode.cycling, starts: []));
      final payload1 = buildPartnerPayload(
        PartnerSource(mode: LifeMode.cycling, today: today, prediction: pred, starts: const [], isBleeding: (_) => false),
        const PartnerScopes(),
      );
      final payload2 = buildPartnerPayload(
        PartnerSource(
          mode: LifeMode.cycling,
          today: today,
          prediction: pred,
          starts: const [],
          isBleeding: (_) => false,
          careSignal: CareSignal.hugs,
        ),
        const PartnerScopes(),
      );

      final blob1 = sealRoom(payload1, room, seq: 1);
      final blob2 = sealRoom(payload2, room, seq: 2);
      await relay.push(room.roomId, room.writeTokenHex!, blob2);

      final container = ProviderContainer(overrides: [
        partnerRelayProvider.overrideWithValue(relay),
        appPrefsProvider.overrideWithValue(AppPrefs(keys)),
        todayProvider.overrideWithValue(today),
      ]);
      addTearDown(container.dispose);

      final err = await container.read(partnerViewerProvider.notifier).claim(code);
      expect(err, isNull);
      expect(container.read(partnerViewerProvider).view?.care, CareSignal.hugs);

      // Refreshing same seq=2 succeeds cleanly.
      await container.read(partnerViewerProvider.notifier).refresh();
      expect(container.read(partnerViewerProvider).error, isNull);

      // Malicious server rolls back room to older seq=1 blob.
      await relay.push(room.roomId, room.writeTokenHex!, blob1);
      await container.read(partnerViewerProvider.notifier).refresh();
      expect(container.read(partnerViewerProvider).error, contains('outdated'));
      expect(container.read(partnerViewerProvider).view?.care, CareSignal.hugs, reason: 'state was not rolled back');
    });
  });

  // ---------------------------------------------------------------------------
  // Phase 4: Clinical safety, Crisis routing, Library v7, Companion & Badges
  // ---------------------------------------------------------------------------

  group('Phase 4: Clinical safety & Library v7', () {
    test('Pregnancy bleeding triggers urgent preg_bleed red flag and Check-In alert, and suppresses liver tip', () {
      final log = DayLog(day: today, flow: FlowLevel.spotting, flooding: true);
      final flags = redFlags(RulesInput(today: today, mode: LifeMode.pregnant, logs: [log]));
      expect(flags.any((f) => f.id == 'preg_bleed'), isTrue);

      final check = buildCheckIn(CheckInInput(log: log, mode: LifeMode.pregnant, pregnancyWeek: 10, flags: flags));
      expect(check, isNotNull);
      expect(check!.alerts.any((a) => a.id == 'preg_bleed'), isTrue);
      expect(check.tips.join(' ').toLowerCase(), isNot(contains('or liver')));
    });

    test('PMB flag fires via TodayModel when peri mode has >= 12 months since last period', () {
      final snap = VaultSnapshot(
        mode: LifeMode.peri,
        starts: [today - 400],
        logs: {today: DayLog(day: today, flow: FlowLevel.light)},
      );
      final m = TodayModel.from(snap, today);
      expect(m.flags.any((f) => f.id == 'pmb'), isTrue);
    });

    test('longestBleed in redFlags respects 90-day recency cutoff', () {
      final oldLogs = [for (var i = 0; i < 10; i++) DayLog(day: today - 120 + i, flow: FlowLevel.medium)];
      final flags = redFlags(RulesInput(today: today, mode: LifeMode.cycling, logs: oldLogs));
      expect(flags.any((f) => f.id == 'long'), isFalse, reason: 'bleed > 90 days ago should not fire current red flag');
    });

    test('Stories block NSAID Cramps deck in pregnancy and route loss deck to miscarriage', () {
      final pregDecks = storyDecksFor(mode: LifeMode.pregnant, recentSymptoms: ['Cramps']);
      expect(pregDecks.any((d) => d.title == 'Cramp relief'), isFalse);

      final lossDecks = storyDecksFor(mode: LifeMode.cycling, phase: UiPhase.fertile, lossSupport: true);
      expect(lossDecks.any((d) => d.title == 'Fertile days'), isFalse);
      final lossQuery = lossDecks.first.askQuery!;
      expect(ask(lossQuery, lib).results.first.id, 'miscarriage');

      final teenDecks = storyDecksFor(mode: LifeMode.teen, phase: UiPhase.fertile);
      expect(teenDecks.any((d) => d.title == 'Fertile days'), isFalse);
    });

    test('contractionStats filters by now, rejects end < start, and requires consistent intervals', () {
      final now = DateTime(2026, 12, 20, 12, 0);
      // Old contractions from 2 days ago must not trigger 5-1-1.
      final old = [
        for (var i = 0; i < 13; i++)
          Contraction(now.subtract(Duration(days: 2, minutes: 60 - 5 * i)), now.subtract(Duration(days: 2, minutes: 59 - 5 * i))),
      ];
      expect(contractionStats(old, now: now).meets511, isFalse);

      // Invalid negative duration is ignored.
      final bad = [Contraction(now, now.subtract(const Duration(minutes: 1)))];
      expect(contractionStats(bad, now: now).count, 0);

      // Sparse cluster with a 40-min gap must NOT trigger 5-1-1.
      final sparse = [
        Contraction(now.subtract(const Duration(minutes: 58)), now.subtract(const Duration(minutes: 57))),
        Contraction(now.subtract(const Duration(minutes: 53)), now.subtract(const Duration(minutes: 52))),
        Contraction(now.subtract(const Duration(minutes: 10)), now.subtract(const Duration(minutes: 9))),
        Contraction(now.subtract(const Duration(minutes: 5)), now.subtract(const Duration(minutes: 4))),
      ];
      expect(contractionStats(sparse, now: now).meets511, isFalse);
    });

    test('Expanded EN/FIL crisis routing, Taglish emergency routing & stopwords', () {
      for (final q in ['feeling suicidal', 'ayoko na mabuhay', 'gusto ko na mamatay', 'overdose', 'cutting myself', 'laslas']) {
        expect(isCrisisQuestion(q), isTrue, reason: q);
        final reply = replyTo(q, lib, const ChatContext(mode: LifeMode.cycling));
        expect(reply.node.crisis, isTrue, reason: q);
      }
      // Localized Filipino crisis message
      final filCrisis = replyTo('ayoko na mabuhay', lib, const ChatContext(mode: LifeMode.cycling));
      expect(filCrisis.node.text, contains('Hindi mo kailangang'));

      // Taglish pregnancy bleeding routes directly to pregwarn!
      final pregBleed = ask('nagdudugo ako habang buntis', lib);
      expect(pregBleed.results.first.id, 'pregwarn');

      // Filipino stopword "hindi" must not match "late" article!
      final sleepQ = ask('hindi ako makatulog', lib);
      expect(sleepQ.results.map((a) => a.id), isNot(contains('late')));

      // Unknown chatNode must NEVER fall back to emergency contraception!
      final unknown = chatNode('nonexistent_id', const ChatContext(mode: LifeMode.cycling));
      expect(unknown.id, isNot('ec'));

      // New P0 articles exist and pcos.tl has all 3 points.
      expect(lib.any((a) => a.id == 'miscarriage'), isTrue);
      expect(lib.any((a) => a.id == 'ectopic'), isTrue);
      final pcos = lib.firstWhere((a) => a.id == 'pcos');
      expect(pcos.filipino!.points, hasLength(3));
      expect(pcos.filipino!.points.last, contains('ultrasound'));
    });

    testWidgets('Library never displays verified icon on unreviewed articles', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [todayProvider.overrideWithValue(today)],
        child: MaterialApp(theme: LaineTheme.of(dusk: false), home: const Scaffold(body: LibraryView())),
      ));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.verified_outlined), findsNothing);
    });

    testWidgets('LaineCompanion does not cheer when tapped in concerned state', (tester) async {
      final ctrl = BotController(BotState.concerned);
      addTearDown(ctrl.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: LaineTheme.of(dusk: false),
        home: Scaffold(body: Center(child: LaineCompanion(mood: CompanionMood.curious, size: 64, controller: ctrl))),
      ));
      await tester.tap(find.byType(LaineCompanion));
      await tester.pump();
      final botState = tester.state<LaineBotState>(find.byType(LaineBot));
      expect(botState.activeReaction, BotReaction.nod, reason: 'trauma-informed nod instead of cheer during concern');
    });

    testWidgets('Decoy YouTab hides decoy wording from Privacy row subtitle', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => _FixedSession(SessionState(
                phase: SessionPhase.unlocked,
                kind: VaultKind.decoy,
                snapshot: const VaultSnapshot(),
                hasDecoy: false,
              ))),
          todayProvider.overrideWithValue(today),
        ],
        child: MaterialApp(theme: LaineTheme.of(dusk: false), home: const Scaffold(body: YouTab())),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('decoy'), findsNothing);
      expect(find.textContaining('Decoy'), findsNothing);
    });
  });
}

class _FixedSession extends SessionNotifier {
  _FixedSession(this._initial);
  final SessionState _initial;

  @override
  SessionState build() => _initial;
}
