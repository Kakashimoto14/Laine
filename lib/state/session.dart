import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backup/backup_codec.dart';
import '../data/app_prefs.dart';
import '../data/flo_importer.dart';
import '../data/repository.dart';
import '../data/vault_service.dart';
import '../engine/catalog.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/pattern_check.dart';
import '../engine/predictor.dart';
import '../engine/reminders.dart';
import '../engine/report.dart';
import '../engine/rules.dart';
import '../partner/partner_crypto.dart' show PartnerRoom;
import '../ui/native.dart' as native;
import 'partner_state.dart' show partnerRelayProvider;
import 'ui_state.dart';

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
    this.hasDecoy = false,
    this.periRatings = const {},
    this.biometric = false,
    this.disguised = false,
  });

  final SessionPhase phase;
  final VaultKind? kind;
  final VaultSnapshot? snapshot;
  final bool dusk;
  final int? selected;
  final String? toast;

  /// Bumped for every toast, so the same message twice still shows twice.
  final int toastSeq;

  /// Whether a decoy PIN exists. Only ever true inside the real vault.
  final bool hasDecoy;

  /// Perimenopause score answers for this session (cleared on lock).
  final Map<String, int> periRatings;

  /// Fingerprint / face unlock is set up (app-level; opens the real vault only).
  final bool biometric;

  /// "Notes" disguise is on (app-level).
  final bool disguised;

  SessionState copyWith({
    SessionPhase? phase,
    VaultKind? kind,
    VaultSnapshot? snapshot,
    bool? dusk,
    int? selected,
    String? toast,
    bool? hasDecoy,
    Map<String, int>? periRatings,
    bool? biometric,
    bool? disguised,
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
        hasDecoy: clearVault ? false : hasDecoy ?? this.hasDecoy,
        periRatings: clearVault ? const {} : periRatings ?? this.periRatings,
        biometric: biometric ?? this.biometric,
        disguised: disguised ?? this.disguised,
      );
}

/// Overridable for tests.
final vaultServiceProvider = Provider<VaultService>((ref) => VaultService());

// The backup KDF is deliberately slow, so it runs on a background isolate. Top-level functions
// keep the isolate message to just the data it needs.
Future<Uint8List> _encryptOffThread(Map<String, Object?> snapshot, List<String> phrase) =>
    Isolate.run(() => encryptBackup(snapshot, phrase));

Future<Map<String, Object?>> _decryptOffThread(Uint8List file, List<String> phrase) =>
    Isolate.run(() => decryptBackup(file, phrase));

/// App-level settings stored in the platform keystore.
final appPrefsProvider = Provider<AppPrefs>((ref) => AppPrefs(ref.watch(vaultServiceProvider).keyStore));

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

  AppPrefs get _prefs => ref.read(appPrefsProvider);

  Future<void> _boot() async {
    final ready = await _vault.isSetUp();
    final bio = ready && await _prefs.biometricEnabled();
    final disguised = await _prefs.disguised();
    if (state.phase != SessionPhase.booting) return;
    state = state.copyWith(phase: ready ? SessionPhase.locked : SessionPhase.setup, biometric: bio, disguised: disguised);
  }

  /// First-run setup. Choices made earlier in onboarding (life stage, imported history,
  /// fingerprint unlock) are applied to the new real vault right after it is created.
  Future<void> setUp(String realPin, String? decoyPin, {LifeMode? mode, HistoryImport? history, bool biometric = false}) async {
    final v = await _vault.setUp(realPin: realPin, decoyPin: decoyPin);
    await _enter(v);
    if (mode != null && mode != LifeMode.cycling) await setLifeStage(mode);
    if (history != null && !history.isEmpty) await importHistory(history);
    if (biometric) await setBiometric(true);
  }

  /// The open real vault's repository, or null (locked or decoy). Partner Mode only uses this,
  /// so decoy data can never be shared.
  LaineRepository? get realRepository => state.kind == VaultKind.real ? _repo : null;

  /// "Switch from Flo" / quick-tap past periods: one atomic import into the real vault.
  /// Returns null in the decoy vault (nothing is imported there).
  Future<ImportResult?> importHistory(HistoryImport plan) async {
    final r = realRepository;
    if (r == null) return null;
    ImportResult? result;
    await _mutate((r) async => result = await r.importHistory(plan));
    final res = result;
    if (res != null) {
      state = state.copyWith(
        toast: res.newPeriods == 0 && res.newDays == 0
            ? 'Nothing new to add · your history is already here'
            : 'Imported ${res.newPeriods} ${res.newPeriods == 1 ? 'period' : 'periods'} · predictions updated',
      );
    }
    return res;
  }

  /// Time left before another PIN may be tried.
  Future<Duration> pinLockoutRemaining() => _vault.lockoutRemaining();

  /// Returns false for a wrong PIN. Throws [PinLockedOut] while wrong-PIN throttling is on.
  Future<bool> unlock(String pin) async {
    final v = await _vault.unlock(pin);
    if (v == null) return false;
    await _enter(v);
    return true;
  }

  Future<void> _enter(OpenVault v) async {
    _repo = LaineRepository(v.db);
    final snap = await _repo!.load();
    final decoy = v.kind == VaultKind.real && await _vault.hasDecoy();
    ref.read(tabProvider.notifier).go(AppTab.today);
    state = SessionState(
      phase: SessionPhase.unlocked,
      kind: v.kind,
      snapshot: snap,
      dusk: snap.dusk,
      selected: ref.read(todayProvider),
      hasDecoy: decoy,
      biometric: state.biometric,
      disguised: state.disguised,
    );
    await _syncReminders();
  }

  // ---- Biometric unlock (real vault only) -----------------------------------

  /// Unlocks the real vault with fingerprint or face. Returns a message on failure, null on
  /// success or when cancelled (the keypad stays right there).
  Future<String?> unlockWithBiometric() async {
    final blob = await _prefs.biometricBlob();
    if (blob == null) return null;
    final (key, err) = await native.biometricUnlock(blob.$1, blob.$2);
    if (err == native.BioUnlockError.invalidated) {
      await _prefs.setBiometric(null, null);
      state = state.copyWith(biometric: false);
      return 'Fingerprint or face unlock was turned off because your biometrics changed. Use your PIN.';
    }
    if (key == null) return err == native.BioUnlockError.failed ? 'Use your PIN to unlock.' : null;
    final v = await _vault.unlockWithRealKey(key);
    if (v == null) return 'Use your PIN to unlock.';
    await _enter(v);
    return null;
  }

  /// Turns biometric unlock on or off. Only possible inside the real vault.
  Future<void> setBiometric(bool on) async {
    if (!on) {
      await native.biometricClear();
      await _prefs.setBiometric(null, null);
      state = state.copyWith(biometric: false, toast: 'Fingerprint and face unlock are off');
      return;
    }
    final key = await _vault.realDbKeyWhileOpen();
    if (key == null) return;
    if (!await native.biometricAvailable()) {
      state = state.copyWith(toast: 'Set up a fingerprint or face in Android settings first');
      return;
    }
    final blob = await native.biometricEnroll(key);
    if (blob == null) return;
    await _prefs.setBiometric(blob.$1, blob.$2);
    state = state.copyWith(biometric: true, toast: 'Fingerprint and face unlock are on');
  }

  // ---- Disguise -------------------------------------------------------------

  Future<void> setDisguise(bool on) async {
    await _prefs.setDisguised(on);
    await native.setLauncherDisguise(on);
    state = state.copyWith(disguised: on, toast: on ? 'The app now appears as "Notes"' : 'The app now appears as "Laine"');
  }

  // ---- Reminders ------------------------------------------------------------

  /// Saves one reminder; turning one on first asks for notification permission (Android 13+).
  Future<void> setReminder(ReminderSetting s) async {
    if (state.kind != VaultKind.real) return;
    if (s.enabled && !await native.requestNotificationPermission()) {
      state = state.copyWith(toast: 'Allow notifications in Android settings to get reminders');
      return;
    }
    await _mutate((r) => r.setReminder(s));
  }

  /// Hands the current reminders to Android. Only the real vault ever schedules, so a decoy
  /// session can never change or reveal the real reminders.
  Future<void> _syncReminders() async {
    if (state.kind != VaultKind.real) return;
    final snap = state.snapshot;
    if (snap == null) return;
    final m = TodayModel.from(snap, ref.read(todayProvider));
    final items = reminderPayload(
      settings: snap.reminders,
      neutral: snap.neutralNotifications,
      nextPeriod: m.prediction.live && !m.prediction.paused ? m.prediction.next : null,
      mode: snap.mode,
      now: DateTime.now(),
      lossSupport: snap.lossRecovery(ref.read(todayProvider)),
    );
    await native.scheduleReminders(jsonEncode(items));
  }

  // ---- Encrypted backup -------------------------------------------------------

  /// Builds an encrypted backup of the real vault. Returns the phrase and the file bytes.
  Future<(List<String>, Uint8List)?> createBackup(List<String> wordlist) async {
    final r = _repo;
    if (r == null || state.kind != VaultKind.real) return null;
    final snapshot = await r.exportVault();
    final phrase = generatePhrase(wordlist);
    final bytes = await _encryptOffThread(snapshot, phrase);
    return (phrase, bytes);
  }

  /// Restores the real vault from a backup. Throws [BackupException]; current data is
  /// untouched unless the phrase is right and the file is intact.
  Future<void> restoreBackup(Uint8List file, List<String> phrase, List<String> wordlist) async {
    final r = _repo;
    if (r == null || state.kind != VaultKind.real) return;
    if (!isValidPhrase(phrase, wordlist)) throw const BackupException(BackupFailure.invalidPhrase);
    final snapshot = await _decryptOffThread(file, phrase);
    try {
      await r.importVault(snapshot);
    } on FormatException {
      throw const BackupException(BackupFailure.unreadable);
    }
    final snap = await r.load();
    state = state.copyWith(snapshot: snap, dusk: snap.dusk, toast: 'Backup restored · predictions updated');
    await _syncReminders();
  }

  // ---- Auto-lock ---------------------------------------------------------

  DateTime? _pauseUntil;
  Timer? _graceLock;

  /// Called just before Laine opens the system share or save screen, which briefly hides the
  /// app. If Laine stays hidden for more than a minute after that, it locks anyway.
  void pauseAutoLock() => _pauseUntil = DateTime.now().add(const Duration(minutes: 2));

  void onAppHidden() {
    final pause = _pauseUntil;
    if (pause != null && DateTime.now().isBefore(pause)) {
      _graceLock?.cancel();
      _graceLock = Timer(const Duration(seconds: 60), lock);
      return;
    }
    lock();
  }

  void onAppShown() {
    _graceLock?.cancel();
    _graceLock = null;
    _pauseUntil = null;
  }

  /// Locks immediately: the database is closed and nothing from it stays in app state.
  Future<void> lock() async {
    _graceLock?.cancel();
    _pauseUntil = null;
    if (state.phase != SessionPhase.unlocked) return;
    _repo = null;
    state = state.copyWith(phase: SessionPhase.locked, clearVault: true);
    await _vault.lock();
  }

  /// Deletes both vaults and every key. Returns to first-time setup.
  Future<void> deleteEverything() async {
    // While the write token still exists, erase the encrypted Partner Mode copy on the relay
    // (best effort: offline, it stays there, unreadable to the relay, until it expires).
    try {
      final roomJson = await ref.read(appPrefsProvider).partnerRoom();
      if (roomJson != null) {
        final room = PartnerRoom.fromJson(roomJson);
        if (room.writeTokenHex != null) {
          await ref.read(partnerRelayProvider).revoke(room.roomId, room.writeTokenHex!).timeout(const Duration(seconds: 8));
        }
      }
    } on Object {
      // Never block deletion on the network.
    }
    _repo = null;
    // Shared report PDFs sit in the app cache until the next share; remove them too.
    await native.clearExports();
    await native.biometricClear();
    await native.scheduleReminders('[]');
    if (state.disguised) await native.setLauncherDisguise(false);
    await _vault.wipe();
    state = const SessionState(phase: SessionPhase.setup);
  }

  void select(int day) => state = state.copyWith(selected: day);

  /// Logger "Save log": persists the day, recomputes predictions, shows a calm toast.
  Future<void> saveDay(DayEntry entry) {
    final selfHarm = entry.log.selfHarm;
    if (selfHarm) {
      state = state.copyWith(selected: ref.read(todayProvider));
      ref.read(tabProvider.notifier).go(AppTab.today);
    }
    return _mutate(
      (r) => r.saveDay(entry),
      toast: selfHarm ? 'Saved. Support is at the top of Today.' : 'Saved on this phone · predictions updated',
    );
  }

  /// Calendar "Edit period dates": mark or unmark one day; predictions update live.
  Future<void> togglePeriodDay(int day) {
    if (day > ref.read(todayProvider)) return Future.value();
    return _mutate((r) => r.togglePeriodDay(day));
  }

  Future<void> setConditions(Set<String> conditions) => _mutate((r) => r.setConditions(conditions));

  Future<void> setTeenIntimacy(bool on) => _mutate((r) => r.setTeenIntimacy(on));

  Future<void> setNeutralNotifications(bool on) => _mutate((r) => r.setNeutralNotifications(on));

  void setPeriRating(String item, int value) => state = state.copyWith(periRatings: {...state.periRatings, item: value});

  /// Sets or replaces the decoy PIN. Only possible inside the real vault.
  Future<void> setDecoyPin(String pin) async {
    await _vault.setDecoyPin(pin);
    state = state.copyWith(hasDecoy: true, toast: 'Decoy PIN saved');
  }

  /// Active cipher of the open vault, for the privacy monitor.
  Future<String?> cipherName() async => _repo?.cipherName();

  void showToast(String message) => state = state.copyWith(toast: message);

  Future<void> _mutate(Future<void> Function(LaineRepository r) fn, {String? toast}) async {
    final r = _repo;
    if (r == null) return;
    await fn(r);
    final snap = await r.load();
    if (_repo != r) return; // locked meanwhile
    state = state.copyWith(snapshot: snap, dusk: snap.dusk, toast: toast);
    await _syncReminders();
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

  // ---- Pregnancy tools, loss support, tags and pattern checks -------------------------

  Future<void> logWeight(double kg) => _mutate((r) => r.logWeight(ref.read(todayProvider), kg), toast: 'Weight saved');

  Future<void> addContraction(DateTime start, DateTime end) => _mutate((r) => r.addContraction(start, end));

  Future<void> clearContractions() => _mutate((r) => r.clearContractions());

  /// "Baby was born" switches to After birth; "Pregnancy ended / loss" leaves pregnancy mode
  /// at once and turns on gentle recovery and grief support.
  Future<void> endPregnancy({required bool loss}) => _mutate(
        (r) => r.endPregnancy(loss: loss, today: ref.read(todayProvider)),
        toast: loss ? 'Pregnancy content is paused. Take care of yourself.' : 'Congratulations. Switched to After birth.',
      );

  /// Library: save or unsave an article.
  Future<void> setBookmark(String id, bool on) =>
      _mutate((r) => r.setArticleState(id, bookmarked: on, day: ref.read(todayProvider)), toast: on ? 'Saved to your library' : null);

  /// Library: 1 when opened, 2 when read to the end. Never moves backward.
  Future<void> markArticle(String id, int progress) {
    final cur = state.snapshot?.articles[id]?.$2 ?? 0;
    if (progress <= cur) return Future.value();
    return _mutate((r) => r.setArticleState(id, progress: progress, day: ref.read(todayProvider)));
  }

  Future<void> addTag(String name) {
    final clean = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (clean.isEmpty || clean.length > 30) return Future.value();
    return _mutate((r) => r.addTag(clean, ref.read(todayProvider)), toast: 'Tag "$clean" added');
  }

  Future<void> deleteTag(String name) => _mutate((r) => r.deleteTag(name), toast: 'Tag removed');

  Future<void> savePatternCheck(PatternKind kind, Map<String, bool> answers) {
    final res = evaluatePatternCheck(kind, answers);
    return _mutate(
      (r) => r.savePatternCheck(kind, answers, res.doctorQuestions, ref.read(todayProvider)),
      toast: res.worthDiscussing ? 'Added to your OB-GYN report' : 'Saved on this phone',
    );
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
  List<String> get doctorAsks => report.asks;

  DoctorReport get report => buildDoctorReport(
        today: today,
        mode: snapshot.mode,
        starts: snapshot.starts,
        logs: snapshot.logs.values,
        intimacy: snapshot.intimacy,
        prediction: prediction,
        flags: flags,
        cycleLengths: cycleLengths,
        pmdd: pmdd,
        extraAsks: snapshot.patternQuestions,
        weights: snapshot.mode == LifeMode.pregnant ? snapshot.weights : const [],
      );
}

/// Derived model for the open vault (null while locked).
final todayModelProvider = Provider<TodayModel?>((ref) {
  final snap = ref.watch(sessionProvider.select((s) => s.snapshot));
  if (snap == null) return null;
  return TodayModel.from(snap, ref.watch(todayProvider));
});
