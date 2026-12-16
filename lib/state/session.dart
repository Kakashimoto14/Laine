import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repository.dart';
import '../data/vault_service.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/predictor.dart';
import '../engine/rules.dart';

enum SessionPhase { booting, setup, locked, unlocked }

class SessionState {
  const SessionState({
    this.phase = SessionPhase.booting,
    this.kind,
    this.snapshot,
    this.dusk = false,
    this.selected,
    this.toast,
    this.toastSeq = 0,
  });

  final SessionPhase phase;
  final VaultKind? kind;
  final VaultSnapshot? snapshot;
  final bool dusk;
  final int? selected;
  final String? toast;

  /// Bumped for every toast, so the same message twice still shows twice.
  final int toastSeq;

  SessionState copyWith({
    SessionPhase? phase,
    VaultKind? kind,
    VaultSnapshot? snapshot,
    bool? dusk,
    int? selected,
    String? toast,
    bool clearVault = false,
  }) =>
      SessionState(
        phase: phase ?? this.phase,
        kind: clearVault ? null : kind ?? this.kind,
        snapshot: clearVault ? null : snapshot ?? this.snapshot,
        dusk: dusk ?? this.dusk,
        selected: clearVault ? null : selected ?? this.selected,
        toast: toast ?? this.toast,
        toastSeq: toast != null ? toastSeq + 1 : toastSeq,
      );
}

/// Overridable for tests.
final vaultServiceProvider = Provider<VaultService>((ref) => VaultService());

/// "Today" as an engine day. Overridable for tests.
final todayProvider = Provider<int>((ref) => todayDay());

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);

class SessionNotifier extends Notifier<SessionState> {
  LaineRepository? _repo;

  VaultService get _vault => ref.read(vaultServiceProvider);

  @override
  SessionState build() {
    Future.microtask(_boot);
    return const SessionState();
  }

  Future<void> _boot() async {
    final ready = await _vault.isSetUp();
    state = state.copyWith(phase: ready ? SessionPhase.locked : SessionPhase.setup);
  }

  Future<void> setUp(String realPin, String? decoyPin) async {
    final v = await _vault.setUp(realPin: realPin, decoyPin: decoyPin);
    await _enter(v);
  }

  /// Returns false for a wrong PIN.
  Future<bool> unlock(String pin) async {
    final v = await _vault.unlock(pin);
    if (v == null) return false;
    await _enter(v);
    return true;
  }

  Future<void> _enter(OpenVault v) async {
    _repo = LaineRepository(v.db);
    final snap = await _repo!.load();
    state = SessionState(
      phase: SessionPhase.unlocked,
      kind: v.kind,
      snapshot: snap,
      dusk: snap.dusk,
      selected: ref.read(todayProvider),
    );
  }

  /// Locks immediately: the database is closed and nothing from it stays in app state.
  Future<void> lock() async {
    if (state.phase != SessionPhase.unlocked) return;
    _repo = null;
    state = state.copyWith(phase: SessionPhase.locked, clearVault: true);
    await _vault.lock();
  }

  /// Deletes both vaults and every key. Returns to first-time setup.
  Future<void> deleteEverything() async {
    _repo = null;
    await _vault.wipe();
    state = const SessionState(phase: SessionPhase.setup);
  }

  void select(int day) => state = state.copyWith(selected: day);

  Future<void> _mutate(Future<void> Function(LaineRepository r) fn, {String? toast}) async {
    final r = _repo;
    if (r == null) return;
    await fn(r);
    final snap = await r.load();
    if (_repo != r) return; // locked meanwhile
    state = state.copyWith(snapshot: snap, dusk: snap.dusk, toast: toast);
  }

  /// "Log period" / "Log bleed": medium flow on the selected day (never in the future).
  Future<void> logPeriod() {
    final today = ref.read(todayProvider);
    final day = (state.selected ?? today) > today ? today : (state.selected ?? today);
    return _mutate((r) => r.setFlow(day, FlowLevel.medium), toast: 'Saved on this phone · predictions updated');
  }

  Future<void> setFlow(int day, FlowLevel flow) =>
      _mutate((r) => r.setFlow(day, flow), toast: 'Saved on this phone · predictions updated');

  Future<void> confirmGap(String key) => _mutate((r) => r.confirmGap(key), toast: 'Kept as a long cycle');

  Future<void> addMissedStart(int day) => _mutate((r) => r.addStart(day), toast: 'Period added · predictions updated');

  Future<void> setLifeStage(LifeMode mode) {
    final today = ref.read(todayProvider);
    final snap = state.snapshot;
    return _mutate(
      (r) => r.setLifeStage(
        mode,
        lmpDay: mode == LifeMode.pregnant && snap?.lmpDay == null ? (snap?.starts.lastOrNull ?? today - 70) : null,
        packStart: mode == LifeMode.pill && snap?.packStart == null ? (snap?.starts.lastOrNull ?? today) : null,
      ),
      toast: 'Life stage updated',
    );
  }

  Future<void> setDusk(bool dusk) {
    state = state.copyWith(dusk: dusk);
    return _mutate((r) => r.setDusk(dusk));
  }

  Future<void> loadSampleHistory() {
    final today = ref.read(todayProvider);
    state = state.copyWith(selected: today);
    return _mutate((r) => r.loadSampleHistory(today), toast: 'Sample history loaded');
  }
}

/// Everything the Today screen derives from a snapshot: one prediction, one set of flags.
class TodayModel {
  TodayModel._(this.snapshot, this.today, this.prediction, this.flags, this.cycleLengths, this.pmdd);

  factory TodayModel.from(VaultSnapshot s, int today) {
    final p = predict(PredictInput(
      today: today,
      starts: s.starts,
      mode: s.mode,
      conditions: s.conditions,
      confirmedGaps: s.confirmedGaps,
      packStart: s.packStart,
      bbt: s.bbt,
      lhPositiveDays: s.lhPositive,
      eggWhiteDays: s.eggWhite,
    ));
    final skipped = p.skipped.map((g) => g.key).toSet();
    final lens = gapsFrom(s.starts).gaps.where((g) => !skipped.contains(g.key)).map((g) => g.len).toList();
    final flags = redFlags(RulesInput(
      today: today,
      mode: s.mode,
      logs: s.logs.values.toList(),
      intimacy: s.showIntimacy ? s.intimacy : const [],
      pills: s.pills,
      fertile: p.fertile,
      prediction: p,
      cycleLengths: lens,
    ));
    final pm = pmddSummary(s.logs.values.toList(), s.starts, p.typical);
    return TodayModel._(s, today, p, flags, lens, pm);
  }

  final VaultSnapshot snapshot;
  final int today;
  final Prediction prediction;
  final List<Flag> flags;
  final List<int> cycleLengths;
  final PmddSummary pmdd;

  /// The doctor report's "Things to ask about" (includes the PMDD bullet when notable).
  List<String> get doctorAsks => reportAsks(flags, pmdd);
}

/// Derived model for the open vault (null while locked).
final todayModelProvider = Provider<TodayModel?>((ref) {
  final snap = ref.watch(sessionProvider.select((s) => s.snapshot));
  if (snap == null) return null;
  return TodayModel.from(snap, ref.watch(todayProvider));
});
