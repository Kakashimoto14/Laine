// v0.13.0: "Look around with sample data". It must show a full app, and must never write to the
// phone, touch the keystore, or open once a real vault exists.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/app.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/rules.dart';
import 'package:laine/state/onboarding_state.dart';
import 'package:laine/state/session.dart';
import 'package:laine/state/ui_state.dart';
import 'package:laine/ui/onboarding.dart';
import 'package:laine/ui/shell.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

class _RecordingStore extends MemoryKeyStore {
  int writes = 0;
  @override
  Future<void> write(String key, String value) {
    writes++;
    return super.write(key, value);
  }
}

class _SampleSession extends FakeSession {
  _SampleSession(super.initial);
  bool left = false;
  @override
  Future<void> leaveSample() async {
    left = true;
    state = state.copyWith(phase: SessionPhase.setup, clearVault: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late _RecordingStore keys;
  late ProviderContainer box;

  Future<SessionNotifier> boot() async {
    final n = box.read(sessionProvider.notifier);
    for (var i = 0; i < 100 && box.read(sessionProvider).phase == SessionPhase.booting; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return n;
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('laine_sample');
    keys = _RecordingStore();
    box = ProviderContainer(overrides: [
      vaultServiceProvider.overrideWithValue(VaultService(keyStore: keys, directory: () async => dir)),
      todayProvider.overrideWithValue(today),
    ]);
  });
  tearDown(() {
    box.dispose();
    dir.deleteSync(recursive: true);
  });

  test('opens a full app without a PIN, a file or a stored key', () async {
    final n = await boot();
    await n.openSample();
    final s = box.read(sessionProvider);
    expect((s.phase, s.sample, s.kind), (SessionPhase.unlocked, true, null));
    expect(n.realRepository, isNull, reason: 'Partner Mode, reminders and backups read only the real vault');

    await n.saveDay(DayEntry(DayLog(day: today, symptoms: const ['Headache']), null));
    expect(box.read(sessionProvider).snapshot!.logs[today]!.symptoms, ['Headache']);
    expect(box.read(sessionProvider).toast, 'Sample updated · nothing is saved');
    expect(dir.listSync(), isEmpty);
    expect(keys.writes, 0);
  });

  test('stays open in the background, and leaving clears it', () async {
    final n = await boot();
    await n.openSample();
    n.onAppHidden();
    expect(box.read(sessionProvider).phase, SessionPhase.unlocked);
    await n.lock();
    final s = box.read(sessionProvider);
    expect((s.phase, s.sample, s.snapshot), (SessionPhase.setup, false, null));
    await n.openSample(); // and it opens again, fresh
    expect(box.read(sessionProvider).snapshot!.starts, hasLength(7));
    await n.deleteEverything();
    expect(box.read(sessionProvider).phase, SessionPhase.setup);
  });

  test('never opens once Laine is set up', () async {
    final n = await boot();
    await n.setUp('135790', null);
    await n.openSample();
    expect(box.read(sessionProvider).sample, isFalse);
    await n.lock();
    await n.openSample();
    expect(box.read(sessionProvider).phase, SessionPhase.locked);
  });

  test('shows patterns, raises no health alert, and matches the welcome example', () async {
    final n = await boot();
    await n.openSample();
    final m = box.read(todayModelProvider)!;
    expect(m.flags, isEmpty);
    expect(m.pmdd.notable, isFalse);
    expect(patterns(m.snapshot.logs.values.toList(), m.snapshot.starts, m.prediction.typical).map((p) => p.symptom),
        contains('Bloating'));
    // The dates drawn on the welcome screen (_Preview in onboarding.dart).
    final p = m.prediction, start = p.anchor!;
    expect(p.cycleDay, 13);
    expect((p.fertile!.lo - start + 1, p.fertile!.hi - start + 1), (8, 21));
    expect((p.next!.lo - start + 1, p.next!.hi - start + 1, p.next!.mid - start + 1), (27, 33, 30));
  });

  Future<_SampleSession> pump(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 873);
    addTearDown(tester.view.reset);
    final fake = _SampleSession(
        SessionState(phase: SessionPhase.unlocked, sample: true, snapshot: regularSnapshot(), selected: today));
    await tester.pumpWidget(ProviderScope(
      overrides: [sessionProvider.overrideWith(() => fake), todayProvider.overrideWithValue(today)],
      child: const LaineApp(),
    ));
    await tester.pumpAndSettle();
    return fake;
  }

  testWidgets('the sample bar is on every tab, and "Start mine" goes to setup', (tester) async {
    await pump(tester);
    for (final t in AppTab.values) {
      await tester.tap(find.byKey(ValueKey('nav-${t.name}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('sample-bar')), findsOneWidget, reason: t.name);
      expect(find.byIcon(Icons.lock_outline), findsNothing, reason: t.name);
    }
    await tester.tap(find.byKey(const ValueKey('sample-start')));
    await tester.pumpAndSettle();
    expect(find.text('What are you tracking?'), findsOneWidget);
  });

  testWidgets('Android Back leaves the sample for the welcome screen, not the app', (tester) async {
    final fake = await pump(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(fake.left, isTrue);
    final scope = ProviderScope.containerOf(tester.element(find.byType(OnboardingScreen)));
    expect(scope.read(onboardingProvider).step, OnboardingStep.welcome);
  });

  testWidgets('the welcome dial can be moved and then rests', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 873);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sessionProvider.overrideWith(() => FakeSession(const SessionState(phase: SessionPhase.setup))),
        todayProvider.overrideWithValue(today),
      ],
      child: const LaineApp(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('17 days'), findsOneWidget);
    final dial = tester.getRect(find.byKey(const ValueKey('onboarding-preview')));
    // Just right of the top of the ring is day 1.
    await tester.tapAt(Offset(dial.center.dx + 6, dial.center.dy - 240 * 0.418));
    await tester.pumpAndSettle();
    expect(find.text('Day 1'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a real session has no sample bar', (tester) async {
    await pumpShell(tester, regularSnapshot());
    expect(find.byType(HomeShell), findsOneWidget);
    expect(find.byKey(const ValueKey('sample-bar')), findsNothing);
  });
}
