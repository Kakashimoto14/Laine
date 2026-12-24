import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backup/backup_codec.dart';
import '../data/app_prefs.dart';
import '../data/database.dart' show LaineDatabase, openSampleDatabase;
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
import '../engine/track_record.dart';
import '../partner/partner_crypto.dart' show PartnerRoom;
import '../ui/native.dart' as native;
import 'onboarding_state.dart' show onboardingProvider;
import 'partner_state.dart' show partnerOwnerProvider, partnerRelayProvider, partnerViewerProvider;
import 'ui_state.dart';
import 'update_state.dart' show updateProvider;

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
    this.blockScreenshots = false,
    this.pinLength = 6,
    this.partnerOnly = false,
    this.sample = false,
    this.bootError,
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

  /// User opted to block all screenshots app-wide (FLAG_SECURE on Android 13+; always on <13).
  final bool blockScreenshots;

  /// Configured PIN length (4 or 6; legacy v0.7.1 vaults keep 4 until changed).
  final int pinLength;

  /// Chosen "I'm a partner" mode: unlocks straight into the partner dashboard behind PIN lock.
  final bool partnerOnly;

  /// Looking around with made-up entries before setting Laine up. [kind] is null then, so
  /// everything that belongs to the real vault (partner sync, reminders, backups, the update
  /// check) stays off, and nothing is written to the phone.
  final bool sample;

  /// Set when device keystore could not be read on boot (non-destructive; never wipes keys).
  final String? bootError;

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
    bool? blockScreenshots,
    int? pinLength,
    bool? partnerOnly,
    bool? sample,
    String? bootError,
    bool clearBootError = false,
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
        blockScreenshots: blockScreenshots ?? this.blockScreenshots,
        pinLength: pinLength ?? this.pinLength,
        partnerOnly: partnerOnly ?? this.partnerOnly,
        sample: clearVault ? false : sample ?? this.sample,
        bootError: clearBootError ? null : (bootError ?? this.bootError),
      );
}

/// Overridable for tests.
final vaultServiceProvider = Provider<VaultService>((ref) => VaultService(uptime: native.uptimeInfo));

// The backup KDF is deliberately slow, so it runs on a background isolate. Top-level functions
// keep the isolate message to just the data it needs.
Future<Uint8List> _encryptOffThread(Map<String, Object?> snapshot, List<String> phrase) =>
    Isolate.run(() => encryptBackup(snapshot, phrase));

Future<Map<String, Object?>> _decryptOffThread(Uint8List file, List<String> phrase) =>
    Isolate.run(() => decryptBackup(file, phrase));

/// App-level settings stored in the platform keystore.
final appPrefsProvider = Provider<AppPrefs>((ref) => AppPrefs(ref.watch(vaultServiceProvider).keyStore));

/// The local calendar day, kept current. It refreshes at local midnight while Laine is open and
/// whenever Laine comes back to the screen or unlocks, so "Today" never shows yesterday.
class DayClock extends Notifier<int> {
  Timer? _midnight;

  /// Overridable for tests.
  int Function() now = todayDay;

  @override
  int build() {
    ref.onDispose(() => _midnight?.cancel());
    _schedule();
    return now();
  }

  /// Re-reads the clock. Cheap; safe to call often.
  void refresh() {
    final d = now();
    if (d != state) state = d;
    _schedule();
  }

  void _schedule() {
    _midnight?.cancel();
    final t = DateTime.now();
    final next = DateTime(t.year, t.month, t.day + 1, 0, 0, 1);
    _midnight = Timer(next.difference(t), refresh);
  }
}

final dayClockProvider = NotifierProvider<DayClock, int>(DayClock.new);

/// "Today" as an engine day. Overridable for tests.
final todayProvider = Provider<int>((ref) => ref.watch(dayClockProvider));

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);

class SessionNotifier extends Notifier<SessionState> {
  LaineRepository? _repo;

  VaultService get _vault => ref.read(vaultServiceProvider);

  @override
  SessionState build() {
    // When the day rolls over, a selection that was "today" follows to the new today.
    ref.listen<int>(todayProvider, (prev, next) {
      if (prev != null && prev != next && state.selected == prev) {
        state = state.copyWith(selected: next);
      }
    });
    Future.microtask(_boot);
    return const SessionState();
  }

  AppPrefs get _prefs => ref.read(appPrefsProvider);

  Future<void> _boot() async {
    try {
      final ready = await _vault.isSetUp();
      final bio = ready && await _prefs.biometricEnabled();
      final disguised = await _prefs.disguised();
      final blockShots = await _prefs.blockScreenshots();
      final pinLen = ready ? await _vault.pinLength() : 6;
      final partnerOnly = await _prefs.partnerOnly();
      await native.setScreenSecure(blockShots);
      if (state.phase != SessionPhase.booting) return;
      state = state.copyWith(
        phase: ready ? SessionPhase.locked : SessionPhase.setup,
        biometric: bio,
        disguised: disguised,
        blockScreenshots: blockShots,
        pinLength: pinLen,
        partnerOnly: partnerOnly,
        clearBootError: true,
      );
    } on VaultKeyStoreError catch (e) {
      if (state.phase != SessionPhase.booting) return;
      state = state.copyWith(phase: SessionPhase.locked, bootError: e.message);
    }
  }

  /// First-run setup. Choices made earlier in onboarding (life stage, imported history,
  /// fingerprint unlock) are applied to the new real vault right after it is created.
  Future<void> setUp(
    String realPin,
    String? decoyPin, {
    LifeMode? mode,
    HistoryImport? history,
    bool biometric = false,
    bool partnerOnly = false,
  }) async {
    final v = await _vault.setUp(realPin: realPin, decoyPin: decoyPin);
    await _prefs.setPartnerOnly(partnerOnly);
    state = state.copyWith(pinLength: realPin.length, partnerOnly: partnerOnly, clearBootError: true);
    await _enter(v);
    if (mode != null && mode != LifeMode.cycling) await setLifeStage(mode);
    if (history != null && !history.isEmpty) await importHistory(history);
    if (biometric) await setBiometric(true);
  }

  // ---- Look around with sample data -----------------------------------------

  LaineDatabase? _sampleDb;
  bool _openingSample = false;

  /// Opens the whole app on generated entries, before a PIN or a vault exists. The data lives in
  /// memory only. Not possible once Laine is set up, so it can never sit beside real entries.
  Future<void> openSample() async {
    if (state.phase != SessionPhase.setup || _openingSample) return;
    _openingSample = true;
    final db = openSampleDatabase();
    try {
      final r = LaineRepository(db);
      _refreshDay();
      final today = ref.read(todayProvider);
      if (state.dusk) await r.setDusk(true);
      await r.loadSampleHistory(today);
      final snap = await r.load();
      _sampleDb = db;
      _repo = r;
      ref.read(tabProvider.notifier).go(AppTab.today);
      state = state.copyWith(phase: SessionPhase.unlocked, sample: true, snapshot: snap, selected: today);
    } finally {
      _openingSample = false;
      if (_sampleDb != db) await db.close();
    }
  }

  /// Back to the welcome screen. Everything in the sample is gone.
  Future<void> leaveSample() async {
    if (!state.sample) return;
    final db = _sampleDb;
    _sampleDb = null;
    _repo = null;
    ref.read(tabProvider.notifier).go(AppTab.today);
    state = state.copyWith(phase: SessionPhase.setup, clearVault: true);
    await _drainWrites();
    await db?.close();
  }

  /// Switches out of Partner-only mode into full cycle tracking (keeping the existing PIN/vault).
  Future<void> exitPartnerOnly() async {
    await _prefs.setPartnerOnly(false);
    state = state.copyWith(partnerOnly: false);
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
    final pinLen = await _vault.pinLength();
    _refreshDay();
    ref.read(tabProvider.notifier).go(AppTab.today);
    state = SessionState(
      phase: SessionPhase.unlocked,
      kind: v.kind,
      snapshot: snap,
      dusk: snap.dusk,
      selected: ref.read(todayProvider),
      hasDecoy: decoy,
      periRatings: snap.periRatings,
      biometric: state.biometric,
      disguised: state.disguised,
      blockScreenshots: state.blockScreenshots,
      pinLength: pinLen,
      partnerOnly: state.partnerOnly,
    );
    await native.setScreenSecure(state.blockScreenshots);
    await _syncReminders();
  }

  // ---- Biometric unlock (real vault only) -----------------------------------

  /// Unlocks the real vault with fingerprint or face. Returns a message on failure, null on
  /// success or when cancelled (the keypad stays right there).
  Future<String?> unlockWithBiometric() async {
    final wait = await _vault.lockoutRemaining();
    if (wait > Duration.zero) {
      final s = wait.inSeconds;
      final when = s >= 60 ? '${(s / 60).ceil()} min' : '$s s';
      return 'Too many tries. For your safety, try again in $when.';
    }
    final blob = await _prefs.biometricBlob();
    if (blob == null) return null;
    final (key, err) = await native.biometricUnlock(blob.$1, blob.$2, alias: blob.$3);
    if (err == native.BioUnlockError.invalidated) {
      await _prefs.setBiometric(null, null);
      state = state.copyWith(biometric: false);
      return 'Fingerprint or face unlock was turned off because your biometrics changed. Use your PIN.';
    }
    if (err == native.BioUnlockError.lockout) {
      return 'Too many biometric tries. Use your PIN to unlock.';
    }
    if (err == native.BioUnlockError.unavailable) {
      return 'Biometrics are unavailable right now. Use your PIN.';
    }
    if (key == null) return err == native.BioUnlockError.failed ? 'Use your PIN to unlock.' : null;
    try {
      final v = await _vault.unlockWithRealKey(key);
      if (v == null) return 'Use your PIN to unlock.';
      await _enter(v);
      return null;
    } on PinLockedOut catch (e) {
      final s = e.remaining.inSeconds;
      final when = s >= 60 ? '${(s / 60).ceil()} min' : '$s s';
      return 'Too many tries. For your safety, try again in $when.';
    }
  }

  /// Turns biometric unlock on or off. Only possible inside the real vault.
  Future<void> setBiometric(bool on) async {
    if (state.kind != VaultKind.real) return;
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
    await _prefs.setBiometric(blob.$1, blob.$2, alias: blob.$3);
    state = state.copyWith(biometric: true, toast: 'Fingerprint and face unlock are on');
  }

  // ---- Disguise & Screen Security -------------------------------------------

  Future<void> setDisguise(bool on) async {
    if (state.kind != VaultKind.real) return;
    await _prefs.setDisguised(on);
    await native.setLauncherDisguise(on);
    state = state.copyWith(disguised: on, toast: on ? 'The app now appears as "Notes"' : 'The app now appears as "Laine"');
  }

  Future<void> setBlockScreenshots(bool on) async {
    if (state.kind != VaultKind.real) return;
    await _prefs.setBlockScreenshots(on);
    await native.setScreenSecure(on);
    state = state.copyWith(
      blockScreenshots: on,
      toast: on ? 'Screenshots are blocked across Laine' : 'Screenshots allowed (recent apps stay hidden)',
    );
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
  /// session can never change or reveal the real reminders. When a decoy PIN exists, neutral
  /// notification copy is always enforced so real health alerts cannot leak during decoy use.
  Future<void> _syncReminders() async {
    if (state.kind != VaultKind.real) return;
    final snap = state.snapshot;
    if (snap == null) return;
    final m = TodayModel.from(snap, ref.read(todayProvider));
    final items = reminderPayload(
      settings: snap.reminders,
      neutral: snap.neutralNotifications || state.hasDecoy,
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
  /// untouched unless the phrase is right and the file is intact. Disconnects active Partner
  /// sync before importing so restored history is never pushed silently to a partner.
  Future<void> restoreBackup(Uint8List file, List<String> phrase, List<String> wordlist) async {
    final r = _repo;
    if (r == null || state.kind != VaultKind.real) return;
    if (!isValidPhrase(phrase, wordlist)) throw const BackupException(BackupFailure.invalidPhrase);
    final snapshot = await _decryptOffThread(file, phrase);
    // Pause/clear any existing Partner Mode link before replacing vault contents so restored
    // history is not pushed automatically without her explicit consent.
    try {
      final roomJson = await _prefs.partnerRoom();
      if (roomJson != null && roomJson['revokePending'] != true) {
        final room = PartnerRoom.fromJson(roomJson);
        if (room.writeTokenHex != null) {
          await ref.read(partnerRelayProvider).revoke(room.roomId, room.writeTokenHex!).timeout(const Duration(seconds: 5));
        }
      }
      await _prefs.setPartnerRoom(null);
    } on Object {
      await _prefs.setPartnerRoom(null);
    }
    await _drainWrites(); // no earlier write may land on top of the restored data
    await r.clearPartnerLink();
    ref.invalidate(partnerOwnerProvider);
    try {
      await r.importVault(snapshot);
    } on BackupException {
      rethrow;
    } on Object {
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
  /// app. If Laine stays hidden for more than 20 seconds after that, it locks anyway.
  void pauseAutoLock() => _pauseUntil = DateTime.now().add(const Duration(minutes: 2));

  void onAppHidden() {
    if (state.sample) return; // made-up entries: nothing to protect, so she keeps her place
    final pause = _pauseUntil;
    if (pause != null && DateTime.now().isBefore(pause)) {
      _graceLock?.cancel();
      _graceLock = Timer(const Duration(seconds: 20), lock);
      return;
    }
    lock();
  }

  void onAppShown() {
    _graceLock?.cancel();
    _graceLock = null;
    _pauseUntil = null;
    _refreshDay();
  }

  /// Brings "today" up to date. When a test pins today with an override this changes nothing;
  /// the clock's midnight timer is cancelled when its container is disposed.
  void _refreshDay() => ref.read(dayClockProvider.notifier).refresh();

  /// Locks immediately: the database is closed and nothing from it stays in app state.
  Future<void> lock() async {
    if (state.sample) return leaveSample();
    _graceLock?.cancel();
    _pauseUntil = null;
    if (state.phase != SessionPhase.unlocked) return;
    _repo = null;
    state = state.copyWith(phase: SessionPhase.locked, clearVault: true);
    await _drainWrites(); // finish saving before the database closes
    await _vault.lock();
  }

  /// Deletes data cleanly:
  /// - Inside the DECOY vault: wipes ONLY `laine_decoy.db` and locks. Never touches the real
  ///   vault, real keys, biometrics, reminders, or Partner Mode room.
  /// - Inside the REAL vault: revokes the Partner Mode relay room (best effort, 5 s timeout),
  ///   wipes all local caches/reminders/notifications/clipboard, wipes both DBs & keystore,
  ///   and resets all in-memory providers (including onboarding Flo history) to first-run setup.
  Future<void> deleteEverything() async {
    if (state.sample) return leaveSample();
    if (state.kind == VaultKind.decoy) {
      _repo = null;
      await _drainWrites();
      await _vault.wipeDecoyOnly();
      state = state.copyWith(phase: SessionPhase.locked, clearVault: true);
      return;
    }
    try {
      final roomJson = await ref.read(appPrefsProvider).partnerRoom();
      if (roomJson != null) {
        final room = PartnerRoom.fromJson(roomJson);
        if (room.writeTokenHex != null) {
          await ref.read(partnerRelayProvider).revoke(room.roomId, room.writeTokenHex!).timeout(const Duration(seconds: 5));
        }
      }
    } on Object {
      // Never block deletion on the network.
    }
    _repo = null;
    await _drainWrites();
    await native.clearAllLocalArtifacts();
    await native.clearExports();
    await native.biometricClear();
    await native.scheduleReminders('[]');
    await native.schedulePartnerReminder('[]');
    if (state.disguised) await native.setLauncherDisguise(false);
    await _vault.wipe();
    // Reset all in-memory session providers so deleted Flo history or Partner state cannot linger.
    ref.read(onboardingProvider.notifier).reset();
    ref.invalidate(partnerOwnerProvider);
    ref.invalidate(partnerViewerProvider);
    ref.invalidate(updateProvider);
    ref.read(tabProvider.notifier).go(AppTab.today);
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

  Future<void> setPeriRating(String item, int value) {
    state = state.copyWith(periRatings: {...state.periRatings, item: value});
    return _mutate((r) => r.setPeriRating(item, value, ref.read(todayProvider)));
  }

  Future<void> setLanguage(String lang) => _mutate((r) => r.setLanguage(lang));

  Future<void> setPacked(int cycleStart, bool done) => _mutate((r) => r.setPacked(cycleStart, done));

  Future<void> togglePrenatalCheck(String item, bool done) =>
      _mutate((r) => r.togglePrenatalCheck(item, done, ref.read(todayProvider)));

  /// Sets or replaces the decoy PIN. Only possible inside the real vault.
  Future<void> setDecoyPin(String pin) async {
    await _vault.setDecoyPin(pin);
    state = state.copyWith(hasDecoy: true, toast: 'Decoy PIN saved');
    await _syncReminders();
  }

  /// Removes the decoy PIN and deletes `laine_decoy.db`. Only possible inside the real vault.
  Future<void> removeDecoyPin() async {
    await _vault.removeDecoyPin();
    state = state.copyWith(hasDecoy: false, toast: 'Decoy PIN removed');
    await _syncReminders();
  }

  /// Changes the real vault PIN (re-wraps DEK without touching DB data).
  Future<void> changeRealPin({required String currentPin, required String newPin}) async {
    await _vault.changeRealPin(currentPin: currentPin, newPin: newPin);
    state = state.copyWith(pinLength: newPin.length, toast: 'PIN updated');
  }

  /// Active cipher of the open vault, for the privacy monitor.
  Future<String?> cipherName() async => _repo?.cipherName();

  void showToast(String message) => state = state.copyWith(toast: message);

  /// The tail of the write queue. Writes run strictly one after another, so a slower earlier
  /// write can never land its snapshot over a newer one, and lock/wipe can wait for them.
  Future<void> _writes = Future<void>.value();

  /// Runs [fn] against the open vault after every earlier write, then refreshes the snapshot.
  /// The repository is captured when the write is asked for: if Laine locks while it waits,
  /// the write still reaches the database (lock waits for the queue), but the hidden screen is
  /// not refreshed.
  Future<void> _mutate(Future<void> Function(LaineRepository r) fn, {String? toast}) {
    final r = _repo;
    if (r == null) return Future<void>.value();
    final run = _writes.then((_) async {
      await fn(r);
      if (_repo != r) return; // locked meanwhile: saved, nothing on screen to refresh
      final snap = await r.load();
      if (_repo != r) return;
      state = state.copyWith(
        snapshot: snap,
        dusk: snap.dusk,
        periRatings: snap.periRatings,
        toast: state.sample && toast != null && toast.startsWith('Saved on this phone') ? 'Sample updated · nothing is saved' : toast,
      );
      await _syncReminders();
    });
    // Keep the queue moving after a failed write; the caller still sees the error.
    _writes = run.then((_) {}, onError: (Object _) {});
    return run;
  }

  /// Waits for every queued write to finish (successfully or not).
  Future<void> _drainWrites() => _writes;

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
        packStart: mode == LifeMode.pill && (snap?.method.monthlyBleed ?? true) && snap?.packStart == null ? (snap?.starts.lastOrNull ?? today) : null,
      ),
      toast: 'Life stage updated',
    );
  }

  /// Switching method starts a new round today, except the shot, whose date she enters.
  Future<void> setHormonalMethod(HormonalMethod method) {
    final snap = state.snapshot;
    if (snap == null || method == snap.method) return Future.value();
    final keep = method.monthlyBleed && snap.method.monthlyBleed;
    final since = keep ? snap.packStart : (method.monthlyBleed ? ref.read(todayProvider) : null);
    return _mutate((r) => r.setHormonalMethod(method, since), toast: '${method.label} saved');
  }

  /// First day of the pack, patch or ring, or the day of the last shot.
  Future<void> setMethodDay(int day) {
    final snap = state.snapshot;
    if (snap == null) return Future.value();
    return _mutate((r) => r.setHormonalMethod(snap.method, day), toast: 'Date saved');
  }

  Future<void> setKicks(int day, int count) => _mutate((r) => r.setKicks(day, count));

  Future<void> setDusk(bool dusk) {
    state = state.copyWith(dusk: dusk);
    return _mutate((r) => r.setDusk(dusk));
  }

  // ---- Pregnancy tools, loss support, tags and pattern checks -------------------------

  Future<void> logWeight(double kg) => _mutate((r) => r.logWeight(ref.read(todayProvider), kg), toast: 'Weight saved');

  Future<void> deleteWeight(int day) => _mutate((r) => r.deleteWeight(day), toast: 'Weight removed');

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
      method: s.method,
      packStart: s.packStart,
      bbt: s.bbt,
      lhPositiveDays: s.lhPositive,
      eggWhiteDays: s.eggWhite,
    ));
    final skipped = p.skipped.map((g) => g.key).toSet();
    final lens = [
      for (final g in gapsFrom(s.starts).gaps)
        if (!skipped.contains(g.key) && (g.len >= shortestCycle || s.confirmedGaps.contains(g.key))) g.len,
    ];
    // Compute months since last period prior to any recent (<=30d) bleed so postmenopausal
    // bleeding (12+ months without a period followed by a new bleed) triggers the pmb alert.
    final priorStarts = s.starts.where((d) => today - d > 30).toList();
    final monthsWithoutPeriod = priorStarts.isEmpty ? 0 : ((today - priorStarts.last) / 30.4375).floor();
    final flags = redFlags(RulesInput(
      today: today,
      mode: s.mode,
      logs: s.logs.values.toList(),
      intimacy: s.showIntimacy ? s.intimacy : const [],
      pills: s.pills,
      fertile: p.fertile,
      prediction: p,
      cycleLengths: lens,
      monthsSinceLastPeriod: monthsWithoutPeriod,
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

  /// How close past predictions were, replayed from what was logged at the time.
  late final TrackRecord record = trackRecord(
    starts: snapshot.starts,
    mode: snapshot.mode,
    conditions: snapshot.conditions,
    confirmedGaps: snapshot.confirmedGaps,
  );

  /// The doctor report's "Things to ask about" (includes the PMDD bullet when notable).
  List<String> get doctorAsks => report.asks;

  late final DoctorReport report = buildDoctorReport(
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
