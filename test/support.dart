// Shared helpers for Milestone 2 widget and flow tests.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/dates.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/state/session.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/shell.dart';
import 'package:material_ui/material_ui.dart';

final int today = dayOf(DateTime.utc(2026, 12, 16));

/// A session that is already unlocked with [initial], and records saves instead of writing.
class FakeSession extends SessionNotifier {
  FakeSession(this.initial);
  final SessionState initial;
  final List<DayEntry> saved = [];
  final List<int> toggled = [];

  @override
  SessionState build() => initial;

  @override
  Future<void> saveDay(DayEntry entry) async => saved.add(entry);

  final packed = <(int, bool)>[];

  @override
  Future<void> setPacked(int cycleStart, bool done) async => packed.add((cycleStart, done));

  final kicks = <(int, int)>[];
  final methods = <HormonalMethod>[];
  final methodDays = <int>[];

  @override
  Future<void> setKicks(int day, int count) async => kicks.add((day, count));

  @override
  Future<void> setHormonalMethod(HormonalMethod method) async => methods.add(method);

  @override
  Future<void> setMethodDay(int day) async => methodDays.add(day);

  @override
  Future<void> togglePeriodDay(int day) async => toggled.add(day);
}

/// Six regular cycles, the last starting [endOffset] days ago, with 5 bleeding days each.
VaultSnapshot regularSnapshot({LifeMode mode = LifeMode.cycling, int endOffset = 12, int? lmpDay}) {
  const lens = [28, 30, 27, 29, 31, 28];
  var d = today - endOffset;
  final starts = [d];
  for (final l in lens.reversed) {
    d -= l;
    starts.insert(0, d);
  }
  final logs = <int, DayLog>{};
  for (final s in starts) {
    for (var i = 0; i < 5; i++) {
      logs[s + i] = DayLog(day: s + i, flow: i < 4 ? FlowLevel.medium : FlowLevel.spotting, symptoms: i < 2 ? const ['Cramps'] : const []);
    }
  }
  return VaultSnapshot(mode: mode, starts: starts, logs: logs, lmpDay: lmpDay);
}

SessionState unlocked(VaultSnapshot snap, {bool dusk = false}) => SessionState(
      phase: SessionPhase.unlocked,
      kind: VaultKind.real,
      snapshot: snap,
      dusk: dusk,
      selected: today,
    );

/// Pumps the unlocked app shell at a phone-sized logical [size].
Future<FakeSession> pumpShell(WidgetTester tester, VaultSnapshot snap,
    {Size size = const Size(390, 844), bool dusk = false, double textScale = 1}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = Size(size.width * 3, size.height * 3);
  addTearDown(tester.view.reset);
  late FakeSession fake;
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sessionProvider.overrideWith(() => fake = FakeSession(unlocked(snap, dusk: dusk))),
      todayProvider.overrideWithValue(today),
    ],
    child: MaterialApp(
      theme: LaineTheme.of(dusk: dusk),
      themeAnimationDuration: Duration.zero,
      // System text size, as set in Android Settings › Display › Font size.
      builder: textScale == 1
          ? null
          : (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
      home: const HomeShell(),
    ),
  ));
  await tester.pumpAndSettle();
  return fake;
}
