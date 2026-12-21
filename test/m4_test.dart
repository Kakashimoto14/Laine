// Milestone 4: QA copy fixes, Laine Check-In, Partner Mode (scopes, crypto, relay, live flow),
// Ask Laine conciseness, visual models and the Flo importer.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/flo_importer.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/chat.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/dates.dart';
import 'package:laine/engine/log_feedback.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/partner.dart';
import 'package:laine/engine/rules.dart';
import 'package:laine/engine/visuals.dart';
import 'package:laine/partner/partner_crypto.dart';
import 'package:laine/partner/relay_client.dart';
import 'package:laine/state/partner_state.dart';
import 'package:laine/state/session.dart';
import 'package:laine/ui/ask_sheet.dart' show typingDuration;

import 'support.dart';

/// Bleeding for [days] days in a row, ending today.
VaultSnapshot bleedingSnapshot(int days) {
  final base = regularSnapshot();
  final start = today - days + 1;
  final logs = {for (final e in base.logs.entries) if (e.key < start - 10) e.key: e.value};
  for (var d = start; d <= today; d++) {
    logs[d] = DayLog(day: d, flow: FlowLevel.medium);
  }
  return VaultSnapshot(starts: [...base.starts.where((s) => s < start - 10), start], logs: logs);
}

PhaseInfo phaseOn(VaultSnapshot s, int day) {
  final m = TodayModel.from(s, today);
  return uiPhase(day: day, starts: s.starts, isBleeding: s.isBleeding, p: m.prediction);
}

final RegExp _diagnosis = RegExp(r'\byou have\b|\byou are (pregnant|infertile)\b|\b(PCOS|PMDD|endometriosis)\b', caseSensitive: false);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('M3 QA fixes', () {
    test('Day 8+ of bleeding never shows tapering copy; it shows calm check-in guidance', () {
      for (final days in [8, 9, 12]) {
        final s = bleedingSnapshot(days);
        final u = phaseOn(s, today);
        expect(u.bleedDay, days);
        final text = bodyToday(mode: LifeMode.cycling, needsData: false, phase: u.phase, bleedDay: u.bleedDay);
        expect(text, prolongedBleedCopy);
        expect(text, isNot(contains('usually eases')));
        expect(text, allOf(contains('Rest'), contains('water'), contains('pads or tampons fill up'), contains('OB-GYN')));
        final teen = bodyToday(mode: LifeMode.teen, needsData: false, phase: u.phase, bleedDay: u.bleedDay);
        expect(teen, isNot(contains('monthly reset')));
        expect(teen, contains('trusted adult'));
      }
      final normal = bodyToday(mode: LifeMode.cycling, needsData: false, phase: UiPhase.period, bleedDay: 4);
      expect(normal, contains('usually eases'));
    });

    test('Hero says the day once: "Day N of bleeding", with no repeated "Period · Day"', () {
      final s = bleedingSnapshot(3);
      final m = TodayModel.from(s, today);
      final h = heroFor(mode: s.mode, p: m.prediction, day: today, starts: s.starts, isBleeding: s.isBleeding);
      expect(h.eyebrow, 'Day 3 of bleeding');
      expect(h.head, 'On your period');
      expect(h.sub, 'Log how you feel for sharper dates');
      expect('${h.eyebrow} ${h.head}'.split('Day').length - 1, 1);
      final long = bleedingSnapshot(9);
      final lm = TodayModel.from(long, today);
      final lh = heroFor(mode: long.mode, p: lm.prediction, day: today, starts: long.starts, isBleeding: long.isBleeding);
      expect([lh.eyebrow, lh.head], ['Day 9 of bleeding', 'A longer period']);
      final r = regularSnapshot();
      final rm = TodayModel.from(r, today);
      final rh = heroFor(mode: r.mode, p: rm.prediction, day: today, starts: r.starts, isBleeding: r.isBleeding);
      expect(rh.eyebrow, matches(RegExp(r'^(Follicular phase|Fertile window) · Day 13$')));
      expect(rh.eyebrow, isNot(contains('Cycle Day')));
    });

    test('Trust pill: "Learning your rhythm" until 2 cycles, then "Based on N cycles"', () {
      final r = TodayModel.from(regularSnapshot(), today);
      expect(trustLabel(r.prediction, r.cycleLengths.length), 'Based on 6 cycles');
      final one = VaultSnapshot(starts: [today - 30, today - 2], logs: {today - 2: DayLog(day: today - 2, flow: FlowLevel.medium)});
      final m = TodayModel.from(one, today);
      expect(trustLabel(m.prediction, 1), 'Learning your rhythm');
    });
  });

  group('Laine Check-In (Body Readout)', () {
    CheckIn check(DayLog log, {VaultSnapshot? snap, IntimacyEntry? intimacy, LifeMode mode = LifeMode.cycling, List<Flag> flags = const []}) {
      final s = snap ?? regularSnapshot();
      return buildCheckIn(CheckInInput(
        log: log,
        intimacy: intimacy,
        mode: mode,
        phase: phaseOn(s, log.day),
        history: s.logs,
        starts: s.starts,
        flags: flags,
      ))!;
    }

    void nonDiagnostic(CheckIn c) {
      for (final t in [c.why, c.pattern ?? '', ...c.tips, for (final a in c.alerts) '${a.title} ${a.body}']) {
        expect(_diagnosis.hasMatch(t), isFalse, reason: t);
      }
    }

    test('Nothing meaningful logged: no check-in', () {
      expect(buildCheckIn(CheckInInput(log: DayLog(day: today), mode: LifeMode.cycling)), isNull);
    });

    test('Late luteal + irritable, bloating, headache: hormone-dip explanation and 2 tips', () {
      final s = regularSnapshot(endOffset: 25);
      final c = check(DayLog(day: today, symptoms: const ['Irritable', 'Bloating', 'Headache']), snap: s);
      expect(phaseOn(s, today).phase, UiPhase.premenstrual);
      expect(c.why, contains('estrogen and progesterone drop'));
      expect(c.why, contains('irritable, bloating and headache'));
      expect(c.tips, hasLength(2));
      expect(c.alerts, isEmpty);
      nonDiagnostic(c);
      expect(checkInFooter, 'Based on your logs & cycle science · Not a medical diagnosis');
    });

    test('Period day 1–2 + cramps and fatigue: prostaglandin explanation', () {
      final s = regularSnapshot(endOffset: 1);
      final c = check(DayLog(day: today, flow: FlowLevel.heavy, symptoms: const ['Cramps', 'Fatigue'], pain: 4), snap: s);
      expect(c.why, contains('prostaglandins'));
      expect(c.tips.first, contains('warm compress'));
      nonDiagnostic(c);
    });

    test('Mid-cycle egg-white discharge: estrogen peak and fertile window', () {
      final c = check(DayLog(day: today, mucus: 'egg-white', discharge: 'Egg-white'));
      expect(c.why, contains('estrogen is peaking'));
      expect(c.tips.join(' '), contains('condom'));
      final ttc = check(DayLog(day: today, mucus: 'egg-white'), mode: LifeMode.ttc);
      expect(ttc.tips.join(' '), contains('trying to conceive'));
    });

    test('Bleeding past 7 days: calm medical check-in, saved to the report', () {
      final s = bleedingSnapshot(9);
      final c = check(DayLog(day: today, flow: FlowLevel.medium), snap: s);
      expect(c.why, contains('9 days'));
      expect(c.alerts.single.id, 'long');
      expect(c.alerts.single.inReport, isTrue);
      nonDiagnostic(c);
    });

    test('Red flags escalate to the top, with crisis help always first', () {
      final c = check(DayLog(day: today, flow: FlowLevel.heavy, flooding: true, selfHarm: true, pain: 9, missedActivity: true));
      expect(c.alerts.map((a) => a.id), ['crisis', 'flooding', 'pain']);
      expect(c.alerts.first.crisis, isTrue);
      expect(c.hasCrisis, isTrue);
      expect(c.alerts.where((a) => a.id != 'crisis').every((a) => a.inReport), isTrue);
      nonDiagnostic(c);
    });

    test('Unprotected sex in the fertile window or after a missed pill: EC guidance (not in teen mode)', () {
      const ec = Flag(id: 'ec', level: FlagLevel.info, title: 'If you want to avoid pregnancy, there is still time to act', body: 'Dedicated emergency contraceptive pills are not registered in the Philippines.');
      final x = IntimacyEntry(day: today, protection: 'unprotected');
      final c = check(DayLog(day: today), intimacy: x, flags: const [ec]);
      expect(c.alerts.single.id, 'ec');
      expect(c.alerts.single.body, contains('not registered in the Philippines'));
      expect(check(DayLog(day: today), intimacy: x, flags: const [ec], mode: LifeMode.teen).alerts, isEmpty);
      const dys = Flag(id: 'dyspareunia', level: FlagLevel.doctor, title: 't', body: 'b');
      final pain = check(DayLog(day: today), intimacy: IntimacyEntry(day: today, pain: true), flags: const [dys]);
      expect(pain.alerts.single.id, 'dyspareunia');
      expect(pain.why, contains('common and usually treatable'));
    });

    test('Personal pattern from real on-device history', () {
      final base = regularSnapshot(endOffset: 25);
      final logs = {...base.logs};
      for (final s in base.starts) {
        for (final d in [s - 3, s - 2]) {
          logs[d] = DayLog(day: d, symptoms: const ['Headache']);
        }
      }
      logs[base.starts.first + 12] = DayLog(day: base.starts.first + 12, symptoms: const ['Headache']);
      final snap = VaultSnapshot(starts: base.starts, logs: logs);
      final c = check(DayLog(day: today, symptoms: const ['Headache']), snap: snap);
      expect(c.pattern, isNotNull);
      expect(c.pattern, startsWith('Matches your rhythm — headaches show up '));
      expect(c.pattern, endsWith('more often for you in the days before your period.'));
      expect(check(DayLog(day: today, symptoms: const ['Acne']), snap: snap).pattern, isNull, reason: 'no history, no claim');
    });
  });

  group('Partner Mode: scopes and payload', () {
    PartnerSource source({DayLog? log, LifeMode mode = LifeMode.cycling, CareSignal? care, VaultSnapshot? snap}) {
      final s = snap ?? regularSnapshot();
      final m = TodayModel.from(s, today);
      return PartnerSource(
        mode: mode,
        today: today,
        prediction: m.prediction,
        starts: s.starts,
        isBleeding: s.isBleeding,
        todayLog: log,
        lmpDay: today - 70,
        careSignal: care,
      );
    }

    final private = DayLog(
      day: today,
      symptoms: const ['Cramps', 'Irritable', 'Energetic', 'Vaginal itching', 'Unusual odor', 'Took medicine'],
      note: 'secret note about my ex',
      selfHarm: true,
      moodWeight: 4,
      discharge: 'Unusual or itchy',
      mucus: 'egg-white',
      bbt: 36.7,
      lh: 'positive',
      pill: 'missed',
      pain: 7,
    );

    test('Only allowlisted fields serialize; notes, intimacy, self-harm and tests never do', () {
      final p = buildPartnerPayload(source(log: private, care: CareSignal.comfortFood), const PartnerScopes());
      const allowed = {'v', 'day', 'at', 'mode', 'care', 'phase', 'cycleDay', 'bleedDay', 'typical', 'next', 'fertile', 'ovulation', 'week', 'mood', 'energy', 'comfort'};
      expect(allowed.containsAll(p.keys), isTrue, reason: '${p.keys}');
      final json = jsonEncode(p);
      for (final secret in ['secret note', 'selfHarm', 'self', 'moodWeight', 'Unusual', 'itching', 'odor', 'medicine', 'egg', '36.7', 'positive', 'missed', 'protection', 'pain']) {
        expect(json.toLowerCase(), isNot(contains(secret.toLowerCase())), reason: secret);
      }
      expect(p['mood'], ['Irritable', 'Energetic']);
      expect(p['comfort'], ['Cramps']);
      expect(p['energy'], 'high');
      expect(p['care'], 'comfortFood');
      expect(p.containsKey('fertile'), isFalse, reason: 'fertile window is off by default');
    });

    test('Scopes turn each part off, and the fertile phase reads as follicular without the fertile scope', () {
      final off = buildPartnerPayload(source(log: private), const PartnerScopes(phase: false, mood: false, comfort: false));
      expect(off.keys.toSet(), {'v', 'day', 'at', 'mode'});
      final r = regularSnapshot();
      final m = TodayModel.from(r, today);
      final f = m.prediction.fertile!;
      final inFertile = PartnerSource(mode: LifeMode.cycling, today: f.lo, prediction: m.prediction, starts: r.starts, isBleeding: r.isBleeding);
      final hidden = buildPartnerPayload(inFertile, const PartnerScopes());
      expect(hidden['phase'], isNot('fertile'));
      final shown = buildPartnerPayload(inFertile, const PartnerScopes(fertile: true));
      expect(shown['phase'], 'fertile');
      expect(shown['fertile'], [f.lo, f.hi]);
      final preg = buildPartnerPayload(source(log: private, mode: LifeMode.pregnant), const PartnerScopes());
      expect(preg.keys.toSet(), {'v', 'day', 'at', 'mode', 'week'});
      expect(preg['week'], 10);
    });

    test('Care Signals serialize and decode', () {
      for (final c in CareSignal.values) {
        final v = PartnerView.fromPayload(buildPartnerPayload(source(care: c), const PartnerScopes()));
        expect(v.care, c);
      }
      expect(CareSignal.values.map((c) => c.label),
          ['Extra hugs please', 'Craving comfort food', 'Cramps kicking in', 'Low battery — quiet time', 'Feeling great today']);
      expect(() => PartnerView.fromPayload({'v': 99, 'day': 1}), throwsFormatException);
    });

    test('Partner dashboard content: hero, why, 3 ideas, coming up', () {
      final late = regularSnapshot(endOffset: 25);
      final v = PartnerView.fromPayload(buildPartnerPayload(
          source(snap: late, care: CareSignal.comfortFood, log: DayLog(day: today, symptoms: const ['Cramps', 'Fatigue'])),
          const PartnerScopes()));
      final hero = partnerHero(v, today);
      expect(hero.title, 'Late luteal');
      expect(hero.sub, startsWith('Period likely in'));
      expect(partnerWhy(v, today), contains("not about you"));
      final ideas = partnerSupportIdeas(v, today);
      expect(ideas, hasLength(3));
      expect(ideas.first, contains('comfort food'));
      expect(partnerComingUp(v, today).join(' '), contains('Next period window starts'));
      final preg = PartnerView.fromPayload(buildPartnerPayload(source(mode: LifeMode.pregnant), const PartnerScopes()));
      expect(partnerHero(preg, today).title, 'Week 10');
      expect(partnerHero(preg, today).sub, contains('calamansi'));
      expect(partnerGuides, hasLength(4));
    });
  });

  group('Partner Mode: zero-knowledge crypto', () {
    test('128-bit pairing handshake opens only with the right code, binds header AAD, and never carries write token', () {
      final room = PartnerRoom.generate();
      expect(room.roomId, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      final code = newPairingCode();
      expect(code, hasLength(pairingCodeLength));
      expect(normalizePairingCode(formatPairingCode(code).toLowerCase()), code);
      final sealed = sealHandshake(room, code);
      expect(utf8.decode(base64Decode(sealed)), isNot(contains(room.roomKeyHex)));
      final opened = openHandshake(sealed, code);
      expect([opened.roomId, opened.roomKeyHex, opened.writeTokenHex], [room.roomId, room.roomKeyHex, null]);
      final wrong = newPairingCode();
      expect(() => openHandshake(sealed, wrong), throwsA(isA<PartnerCryptoException>()));
      final m = jsonDecode(utf8.decode(base64Decode(sealed))) as Map<String, dynamic>;
      final ct = base64Decode(m['ct'] as String)..[0] ^= 1;
      final tampered = base64Encode(utf8.encode(jsonEncode({...m, 'ct': base64Encode(ct)})));
      expect(() => openHandshake(tampered, code), throwsA(isA<PartnerCryptoException>()));
      expect(pairingLookup(code), hasLength(64));
      expect(pairingLookup(code), isNot(contains(code)));
      expect(formatPairingCode(code), contains('-'));
      expect(normalizePairingCode('short'), isNull);
    });

    test('Room blob AEAD round trip; wrong key, other room and tampering are rejected', () {
      final room = PartnerRoom.generate();
      final payload = {'v': 1, 'day': today, 'phase': 'luteal', 'comfort': ['Cramps']};
      final blob = sealRoom(payload, room);
      expect(base64Decode(blob.nonce), hasLength(12));
      expect(utf8.decode(base64Decode(blob.ciphertext), allowMalformed: true), isNot(contains('luteal')));
      expect(openRoom(blob, room), payload);
      final other = PartnerRoom.generate();
      expect(() => openRoom(blob, other), throwsA(isA<PartnerCryptoException>()));
      final moved = PartnerRoom(roomId: other.roomId, roomKeyHex: room.roomKeyHex);
      expect(() => openRoom(blob, moved), throwsA(isA<PartnerCryptoException>()), reason: 'room id is bound as AAD');
      final ct = base64Decode(blob.ciphertext)..[3] ^= 0x80;
      expect(() => openRoom(SealedBlob(base64Encode(ct), blob.nonce), room), throwsA(isA<PartnerCryptoException>()));
      expect(sealRoom(payload, room).nonce, isNot(blob.nonce), reason: 'fresh nonce every update');
    });

    test('Relay rules: single-use codes, immune to bogus-claim DoS, write token required, 10-min expiry', () async {
      final relay = MemoryPartnerRelay();
      await relay.createPairing('a' * 64, 'blob');
      expect(await relay.claimPairing('b' * 64), isNull);
      expect(await relay.claimPairing('a' * 64), 'blob');
      expect(await relay.claimPairing('a' * 64), isNull, reason: 'single use');
      await relay.createPairing('c' * 64, 'blob2');
      // Bogus claims must NOT wipe other users' pending pairings (no global DoS).
      for (var i = 0; i < 10; i++) {
        expect(await relay.claimPairing('d' * 64), isNull);
      }
      expect(await relay.claimPairing('c' * 64), 'blob2', reason: 'unrelated pending pairing survives bogus claims');
      final room = PartnerRoom.generate();
      final blob = sealRoom({'v': 1, 'day': today}, room);
      await relay.push(room.roomId, room.writeTokenHex!, blob);
      await expectLater(relay.push(room.roomId, 'ff' * 32, blob), throwsA(isA<RelayException>()));
      expect(await relay.revoke(room.roomId, 'ff' * 32), isFalse);
      expect(await relay.revoke(room.roomId, room.writeTokenHex!), isTrue);
      expect(await relay.pull(room.roomId), isNull);
      relay.now = () => DateTime.now().add(const Duration(minutes: 11));
      await relay.createPairing('e' * 64, 'x');
      relay.now = () => DateTime.now().add(const Duration(minutes: 30));
      expect(await relay.claimPairing('e' * 64), isNull, reason: 'expires after 10 minutes');
    });
  });

  group('Partner Mode: live end-to-end flow', () {
    late Directory dir;
    late ProviderContainer container;
    late MemoryPartnerRelay relay;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('laine_m4');
      relay = MemoryPartnerRelay();
      final vault = VaultService(keyStore: MemoryKeyStore(), directory: () async => dir, iterations: 1000);
      container = ProviderContainer(overrides: [
        vaultServiceProvider.overrideWithValue(vault),
        todayProvider.overrideWithValue(today),
        partnerRelayProvider.overrideWithValue(relay),
      ]);
      container.read(sessionProvider);
      container.read(partnerOwnerProvider);
      container.read(partnerViewerProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await container.read(sessionProvider.notifier).setUp('2468', '0000');
      await container.read(sessionProvider.notifier).saveDay(entryFrom(const LogDraft({'flow:medium'}, LogExtras()), today - 12));
    });

    tearDown(() async {
      await container.read(sessionProvider.notifier).lock();
      container.dispose();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
    }

    test('Pair with a code, sync live, care signals, decoy isolation, disconnect & wipe', () async {
      final owner = container.read(partnerOwnerProvider.notifier);
      final viewer = container.read(partnerViewerProvider.notifier);
      await owner.startPairing();
      final st = container.read(partnerOwnerProvider);
      expect(st.linked, isTrue);
      expect(st.code, hasLength(pairingCodeLength));
      expect(relay.pairings, hasLength(1));
      expect(relay.rooms, hasLength(1));

      final wrongCode = newPairingCode();
      expect(await viewer.claim(wrongCode == st.code ? newPairingCode() : wrongCode), contains("didn't work"));
      expect(await viewer.claim(st.code!), isNull);
      var v = container.read(partnerViewerProvider);
      expect(v.linked, isTrue);
      expect(v.view, isNotNull);
      expect(v.view!.phase, isNotNull);
      expect(relay.pairings, isEmpty, reason: 'the code is single use');

      // A private log syncs only its shareable parts.
      await container.read(sessionProvider.notifier).saveDay(entryFrom(
          LogDraft({'sym:Cramps', 'sym:Irritable', 'prot:unprotected'}, const LogExtras(note: 'secret diary line')), today));
      await settle();
      await owner.sync();
      await owner.setCare(CareSignal.hugs);
      await viewer.refresh();
      v = container.read(partnerViewerProvider);
      expect(v.view!.care, CareSignal.hugs);
      expect(v.view!.comfort, ['Cramps']);
      expect(v.view!.mood, ['Irritable']);

      final stored = jsonEncode([for (final r in relay.rooms.values) [r.$1.ciphertext, r.$1.nonce, r.$2]]);
      for (final plain in ['Cramps', 'Irritable', 'secret', 'phase', 'luteal', 'follicular', 'hugs']) {
        expect(stored, isNot(contains(plain)), reason: 'the relay sees ciphertext only');
      }
      final room = PartnerRoom.fromJson((await container.read(appPrefsProvider).partnerRoom())!);
      final latest = openRoom(relay.rooms[room.roomId]!.$1, room);
      expect(jsonEncode(latest), allOf(isNot(contains('secret')), isNot(contains('unprotected'))));

      // The decoy session never loads or shares partner data.
      await container.read(sessionProvider.notifier).lock();
      expect(await container.read(sessionProvider.notifier).unlock('0000'), isTrue);
      await settle();
      expect(container.read(partnerOwnerProvider).linked, isFalse);
      expect(container.read(partnerOwnerProvider.notifier).currentPayload(), isNull);
      final before = relay.rooms[room.roomId]!.$1.ciphertext;
      await container.read(partnerOwnerProvider.notifier).sync(force: true);
      expect(relay.rooms[room.roomId]!.$1.ciphertext, before);

      // Back in the real vault: disconnect erases the server copy and local keys.
      await container.read(sessionProvider.notifier).lock();
      expect(await container.read(sessionProvider.notifier).unlock('2468'), isTrue);
      await settle();
      expect(container.read(partnerOwnerProvider).linked, isTrue);
      await container.read(partnerOwnerProvider.notifier).disconnect();
      expect(relay.rooms, isEmpty);
      expect(await container.read(appPrefsProvider).partnerRoom(), isNull);
      expect(container.read(partnerOwnerProvider).linked, isFalse);
      await viewer.refresh();
      expect(container.read(partnerViewerProvider).ended, isTrue);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('Ask Laine: short, crisp answers', () {
    final lib = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync()).articles;

    test('Every article is a 1–2 sentence bottom line plus 2–3 bullets, 35–65 words', () {
      expect(lib.length, greaterThanOrEqualTo(40));
      for (final a in lib) {
        expect(a.answer, isNotNull, reason: a.id);
        expect(a.points.length, inInclusiveRange(2, 3), reason: a.id);
        expect(a.words, inInclusiveRange(35, 65), reason: '${a.id}: ${a.words}');
        expect(RegExp(r'[.!?](\s|$)').allMatches(a.answer!).length, inInclusiveRange(1, 2), reason: a.id);
      }
    });

    test('Guided answers stay scannable', () {
      for (final n in chatNodes.values.where((n) => n.points.isNotEmpty)) {
        expect(n.points.length, inInclusiveRange(2, 3), reason: n.id);
        expect(n.words, inInclusiveRange(25, 70), reason: '${n.id}: ${n.words}');
      }
      expect(chatNodes['pill_sex']!.words, lessThanOrEqualTo(70));
    });

    test('Smart starters: 4–5 chips for today, long bleeding first; the rest go to "More topics"', () {
      const ctx = ChatContext(mode: LifeMode.cycling, cycleDay: 13, phase: UiPhase.follicular);
      final s = starterTopics(ctx);
      expect(s.length, inInclusiveRange(4, 5));
      final more = moreTopics(ctx);
      expect(more.map((o) => o.next).toSet().intersection(s.map((o) => o.next).toSet()), isEmpty);
      expect(s.length + more.length, quickTopics.length);
      final long = starterTopics(const ChatContext(mode: LifeMode.cycling, cycleDay: 9, bleedDay: 9, phase: UiPhase.period));
      expect(long.first.label, 'Period lasting over 7 days');
      expect(long.first.next, 'heavy_long');
      expect(starterTopics(const ChatContext(mode: LifeMode.cycling, late: true)).first.next, 'late');
      expect(starterTopics(const ChatContext(mode: LifeMode.pregnant, pregnancyWeek: 20)).first.next, 'preg');
      expect(starterTopics(const ChatContext(mode: LifeMode.teen, cycleDay: 4)).any((o) => o.next == 'sex'), isFalse);
    });

    test('Typing reveal is fast and bounded', () {
      expect(typingDuration(40).inMilliseconds, lessThanOrEqualTo(850));
      expect(typingDuration(500).inMilliseconds, 800);
      expect(typingDuration(1).inMilliseconds, greaterThanOrEqualTo(200));
    });
  });

  group('Visual models', () {
    test('Hormone curves, lining and follicle follow the cycle', () {
      const len = 28;
      final ov = ovulationDayFor(len);
      expect(ov, 14);
      expect(estrogenAt(ov - 1, len), greaterThan(estrogenAt(3, len)));
      expect(progesteroneAt(8, len), lessThan(0.1));
      expect(progesteroneAt(21, len), greaterThan(0.8));
      expect(liningAt(1, len), greaterThan(liningAt(5, len)));
      expect(liningAt(20, len), greaterThan(liningAt(6, len)));
      expect(follicleAt(13, len), greaterThan(follicleAt(5, len)));
      expect(follicleAt(20, len), 0);
      expect(cycleCaption(2, len), contains('period'));
      expect(cycleCaption(14, len), contains('Ovulation'));
      expect(cycleCaption(14, len, mode: CycleVisualMode.teen), isNot(contains('egg')));
      expect(cycleCaption(10, len, mode: CycleVisualMode.pill), contains('no egg'));
    });

    test('Weeks 4–40 with Philippine size comparisons', () {
      for (var w = 4; w <= 40; w++) {
        final f = fetalWeek(w);
        expect(f.week, w);
        expect(f.fruit, isNotEmpty);
        expect(f.growing, isNotEmpty);
        expect(f.feel, isNotEmpty);
        if (w > 4) expect(f.lengthCm, greaterThanOrEqualTo(fetalWeek(w - 1).lengthCm));
        final s = fetalShapeAt(w.toDouble());
        expect(s.size, inInclusiveRange(0.18, 0.9));
      }
      expect([fetalWeek(4).fruit, fetalWeek(10).fruit, fetalWeek(12).fruit, fetalWeek(19).fruit, fetalWeek(28).fruit, fetalWeek(40).fruit],
          ['poppy seed', 'calamansi', 'rambutan', 'mango', 'papaya', 'watermelon']);
      expect(fetalWeek(2).week, 4);
      expect(fetalWeek(44).week, 40);
    });
  });

  group('Switch from Flo importer', () {
    final json = jsonEncode({
      'operationalData': {
        'cycles': [
          {'period_start_date': '2026-09-03 00:00:00.0', 'period_end_date': '2026-09-07 00:00:00.0', 'period_intensity': '{"0": 2, "1": 3, "2": 2, "3": 1, "4": 0}', 'pregnant': false},
          {'period_start_date': '2026-10-01 00:00:00.0', 'period_end_date': '2026-10-05 00:00:00.0', 'pregnant': false},
          {'period_start_date': '2026-10-29', 'period_end_date': '2026-11-02'},
          {'period_start_date': '2026-10-29', 'period_end_date': '2026-11-01'},
          {'period_start_date': null},
          {'period_start_date': '2026-08-20', 'period_end_date': '2026-08-10'},
          {'period_start_date': '2027-05-01', 'period_end_date': '2027-05-04'},
        ],
        'notes': [
          {'date': '2026-09-04 00:00:00.0', 'text': 'Cramps day two, stayed home.'},
          {'date': 'nope', 'text': 'orphan'},
        ],
        'point_events_manual_v2': [
          {'category': 'Symptom', 'subcategory': 'DrawingPain', 'date': '2026-09-03T23:00:00Z', 'local_date': '2026-09-04'},
          {'category': 'Symptom', 'subcategory': 'Headache', 'local_date': '2026-09-29'},
          {'category': 'Mood', 'subcategory': 'Swings', 'local_date': '2026-09-28'},
          {'category': 'Fluid', 'subcategory': 'Eggwhite', 'local_date': '2026-09-17'},
          {'category': 'Sex', 'subcategory': 'SexUnprotected', 'local_date': '2026-09-17'},
          {'category': 'OvulationTest', 'subcategory': 'Positive', 'local_date': '2026-09-16'},
          {'category': 'Bbt', 'subcategory': 'N/A', 'local_date': '2026-09-10', 'value': 36.6},
          {'category': 'Symptom', 'subcategory': 'Acne'},
          {'subcategory': 'Headache', 'local_date': '2026-09-12'},
          {'category': 'Weird', 'subcategory': 'Thing', 'local_date': '2026-09-12'},
        ],
      },
    });

    test('Reads cycles, flow, symptoms, moods, discharge, intimacy, BBT and notes', () {
      final p = parseFloExport(json, today: today);
      expect(p.source, 'flo-json');
      expect(p.periods.map((r) => [r.lo, r.hi]), [
        [dayOf(DateTime.utc(2026, 9, 3)), dayOf(DateTime.utc(2026, 9, 7))],
        [dayOf(DateTime.utc(2026, 10, 1)), dayOf(DateTime.utc(2026, 10, 5))],
        [dayOf(DateTime.utc(2026, 10, 29)), dayOf(DateTime.utc(2026, 11, 1))],
      ]);
      final s3 = dayOf(DateTime.utc(2026, 9, 3));
      expect([for (var d = s3; d < s3 + 5; d++) p.days[d]!.flow],
          [FlowLevel.medium, FlowLevel.heavy, FlowLevel.medium, FlowLevel.light, FlowLevel.spotting]);
      final d4 = p.days[dayOf(DateTime.utc(2026, 9, 4))]!;
      expect(d4.symptoms, {'Cramps'}, reason: 'local_date wins over the UTC date');
      expect(d4.notes, ['Cramps day two, stayed home.']);
      expect(p.days[dayOf(DateTime.utc(2026, 9, 28))]!.symptoms, {'Mood swings'});
      final d17 = p.days[dayOf(DateTime.utc(2026, 9, 17))]!;
      expect([d17.discharge, d17.mucus, d17.protection], ['Egg-white', 'egg-white', 'unprotected']);
      expect(p.days[dayOf(DateTime.utc(2026, 9, 16))]!.lh, 'positive');
      expect(p.days[dayOf(DateTime.utc(2026, 9, 10))]!.bbt, 36.6);
      expect(p.skipped, containsPair('duplicate_period', 1));
      expect(p.skipped, containsPair('period_without_start_date', 1));
      expect(p.skipped, containsPair('period_ends_before_it_starts', 1));
      expect(p.skipped, containsPair('future_date', 1));
      expect(p.skipped, containsPair('event_without_date', 1));
      expect(p.skipped, containsPair('event_without_category', 1));
      expect(p.skipped, containsPair('note_without_date', 1));
      expect(p.summary, endsWith('0 bytes sent online'));
    });

    test('Reads the plain-text export (res.txt)', () {
      const txt = '''cycle 1
Period start date: 2026-09-03
Period end date: 2026-09-07
Pregnant: False
---------------
cycle 2
Period start date: 2026-10-01
Period end date: 2026-10-05
---------------
manual events
1 - 2026-09-04 00:00:00 - Symptom - DrawingPain
2 - 2026-09-17 00:00:00 - Fluid - Eggwhite
3 - 2026-09-28 - Mood - Swings
garbage line
''';
      final p = parseFloExport(txt, today: today);
      expect(p.source, 'flo-txt');
      expect(p.periods, hasLength(2));
      expect(p.days[dayOf(DateTime.utc(2026, 9, 4))]!.symptoms, {'Cramps'});
      expect(p.days[dayOf(DateTime.utc(2026, 9, 17))]!.discharge, 'Egg-white');
      expect(p.days[dayOf(DateTime.utc(2026, 9, 28))]!.symptoms, {'Mood swings'});
    });

    test('Malformed and non-Flo files are rejected cleanly', () {
      for (final bad in ['{"foo": 1}', '[1, 2, 3]', '{not json', 'hello world', '']) {
        expect(() => parseFloExport(bad, today: today), throwsA(isA<FloImportException>()), reason: bad);
      }
    });

    test('Quick-tap past periods', () {
      final p = quickTapImport([today - 60, today - 32, today - 32, today - 4], 5);
      expect(p.periods.map((r) => r.lo), [today - 60, today - 32, today - 4]);
      expect(p.periods.every((r) => r.hi - r.lo == 4), isTrue);
      expect(p.days[today - 60]!.flow, FlowLevel.medium);
    });

    test('Saving: atomic import, Laine entries win, re-importing adds nothing (deduplication)', () async {
      final dir = await Directory.systemTemp.createTemp('laine_m4_flo');
      final vault = VaultService(keyStore: MemoryKeyStore(), directory: () async => dir, iterations: 1000);
      final c = ProviderContainer(overrides: [vaultServiceProvider.overrideWithValue(vault), todayProvider.overrideWithValue(today)]);
      c.read(sessionProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final n = c.read(sessionProvider.notifier);
      await n.setUp('2468', null);
      final mine = dayOf(DateTime.utc(2026, 9, 4));
      await n.saveDay(entryFrom(const LogDraft({'flow:light', 'sym:Headache'}, LogExtras(note: 'my own note')), mine));

      final plan = parseFloExport(json, today: today);
      final r = (await n.importHistory(plan))!;
      expect(r.newPeriods, 2, reason: 'the September period is already logged');
      expect(r.duplicatePeriods, 1);
      final s = c.read(todayModelProvider)!.snapshot;
      expect(s.logs[mine]!.flow, FlowLevel.light, reason: 'Laine entry wins');
      expect(s.logs[mine]!.note, 'my own note');
      expect(s.logs[mine]!.symptoms.toSet(), {'Headache', 'Cramps'}, reason: 'missing symptoms are added');
      expect(s.starts, containsAll([dayOf(DateTime.utc(2026, 10, 1)), dayOf(DateTime.utc(2026, 10, 29))]));
      expect(s.logs[dayOf(DateTime.utc(2026, 9, 17))]!.discharge, 'Egg-white');
      expect(s.intimacy.any((x) => x.day == dayOf(DateTime.utc(2026, 9, 17)) && x.protection == 'unprotected'), isTrue);

      final again = (await n.importHistory(plan))!;
      expect(again.newPeriods, 0);
      expect(c.read(todayModelProvider)!.snapshot.starts, s.starts);

      await n.lock();
      expect(await n.unlock('2468'), isTrue);
      expect(c.read(todayModelProvider)!.prediction.n, greaterThanOrEqualTo(1));
      await n.lock();
      c.dispose();
      await dir.delete(recursive: true);
    });
  });
}
