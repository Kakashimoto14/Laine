import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/app_prefs.dart';
import '../ui/native.dart';
import '../update/update_manifest.dart';
import 'session.dart';

enum UpdateStatus {
  idle,
  checking,
  upToDate,

  /// A newer version exists. [UpdateState.received] above zero means part of it is already here.
  available,
  downloading,

  /// Downloaded and verified: only Android's own installer is left.
  ready,
  needsPermission,
  offline,
  failed,
  unavailable,
}

class UpdateState {
  const UpdateState({
    this.status = UpdateStatus.idle,
    this.version,
    this.manifest,
    this.received = 0,
    this.message,
    this.retrying = false,
    this.dismissed = false,
    this.autoCheck = true,
    this.lastCheck,
    this.whatsNew = false,
  });

  final UpdateStatus status;
  final AppVersion? version;
  final UpdateManifest? manifest;

  /// Bytes of the update already on this phone.
  final int received;
  final String? message;

  /// The connection dropped and the download is trying again by itself.
  final bool retrying;

  /// "Not now": hidden on Today for a few days, still offered under You.
  final bool dismissed;
  final bool autoCheck;
  final DateTime? lastCheck;

  /// Laine was just updated and "What's new" has not been opened or closed yet.
  final bool whatsNew;

  bool get hasUpdate => manifest != null && version != null && manifest!.isNewerThan(version!.code);

  /// 0 to 1.
  double get progress {
    final total = manifest?.sizeBytes ?? 0;
    return total <= 0 ? 0 : (received / total).clamp(0.0, 1.0).toDouble();
  }

  UpdateState copyWith({
    UpdateStatus? status,
    AppVersion? version,
    UpdateManifest? manifest,
    int? received,
    String? message,
    bool? retrying,
    bool? dismissed,
    bool? autoCheck,
    DateTime? lastCheck,
    bool? whatsNew,
  }) =>
      UpdateState(
        status: status ?? this.status,
        version: version ?? this.version,
        manifest: manifest ?? this.manifest,
        received: received ?? this.received,
        message: message,
        retrying: retrying ?? false,
        dismissed: dismissed ?? this.dismissed,
        autoCheck: autoCheck ?? this.autoCheck,
        lastCheck: lastCheck ?? this.lastCheck,
        whatsNew: whatsNew ?? this.whatsNew,
      );
}

const String offlineMessage = "You're offline. Everything in Laine works without internet. Try again when you're connected.";

/// What went wrong with a download, and what to do about it.
String downloadProblem(String code, {required bool partKept}) => switch (code) {
      'cancelled' => partKept ? 'Paused. What you downloaded is kept.' : 'Paused.',
      'offline' => partKept ? "The connection dropped. What you downloaded is kept, so you can continue later." : offlineMessage,
      'storage' => 'Your phone needs more free space for this update. Free some up, then try again.',
      'stale' => 'A newer update replaced this one. Please try again.',
      'checksum' => 'The download arrived damaged, so it was deleted. Please try again.',
      'not_laine' || 'blocked' => 'That file did not pass the safety checks, so it was deleted. Your Laine is unchanged.',
      _ => "Couldn't download the update. Please try again.",
    };

/// RELEASE_NOTES.md, bundled with the app.
final releaseNotesProvider = FutureProvider<List<ReleaseNotes>>((ref) async => parseReleaseNotes(await rootBundle.loadString('RELEASE_NOTES.md')));

final updateProvider = NotifierProvider<UpdateNotifier, UpdateState>(UpdateNotifier.new);

/// Talks to the native AppUpdater (the only networking code). Never blocks startup and fails
/// silently when offline during automatic checks.
class UpdateNotifier extends Notifier<UpdateState> {
  static const _channel = MethodChannel('com.laine.app/updater');
  static const _progress = EventChannel('com.laine.app/update_progress');
  StreamSubscription<Object?>? _sub;
  bool _autoTried = false;
  UpdateState _last = const UpdateState();

  // Checks and downloads outlive a screen; once this notifier is disposed, late results are dropped.
  @override
  UpdateState get state => ref.mounted ? super.state : _last;

  @override
  set state(UpdateState value) {
    _last = value;
    if (ref.mounted) super.state = value;
  }

  @override
  UpdateState build() {
    ref.onDispose(() => _sub?.cancel());
    _boot = Future.microtask(_init);
    return const UpdateState();
  }

  late Future<void> _boot;

  AppPrefs get _prefs => ref.read(appPrefsProvider);

  Map<String, Object?> _target(UpdateManifest m) => {'versionCode': m.versionCode, 'sha256': m.sha256, 'sizeBytes': m.sizeBytes};

  Future<void> _init() async {
    final prefs = _prefs;
    final v = await appVersion();
    final auto = await prefs.autoUpdate();
    final last = await prefs.lastUpdateCheck();
    if (!ref.mounted) return;
    state = state.copyWith(version: v, autoCheck: auto, lastCheck: last, status: v == null ? UpdateStatus.unavailable : null);
    if (v == null) return;

    // After an update, offer "What's new" once. A first install has nothing to compare with.
    final seen = await prefs.seenVersion();
    if (seen == null && last == null) {
      await prefs.setSeenVersion(v.name);
    } else if (seen != v.name) {
      state = state.copyWith(whatsNew: true);
    }

    // An update found earlier is still there after a restart, without asking the network again.
    final saved = await prefs.updateManifest();
    if (saved == null || saved.isEmpty) return;
    try {
      final m = UpdateManifest.parse(saved);
      if (m.isNewerThan(v.code)) await _offer(m, v);
    } on FormatException {
      // Written by another version of Laine; the next check replaces it.
    }
  }

  /// Announces [m], picking up a finished or partial download if there is one.
  Future<void> _offer(UpdateManifest m, AppVersion v) async {
    final snoozed = isSnoozed(await _prefs.updateSnoozed(), m.versionCode, DateTime.now());
    var ready = false;
    var received = 0;
    try {
      final r = await _channel.invokeMapMethod<String, Object?>('prepared', _target(m));
      ready = r?['ready'] == true;
      received = (r?['received'] as num?)?.toInt() ?? 0;
    } on MissingPluginException {
      // Not on Android.
    } on PlatformException {
      // Nothing prepared; it downloads from the start.
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      version: v,
      manifest: m,
      received: received,
      dismissed: snoozed,
      status: ready ? UpdateStatus.ready : UpdateStatus.available,
    );
  }

  Future<void> setAutoCheck(bool on) async {
    await _prefs.setAutoUpdate(on);
    state = state.copyWith(autoCheck: on);
  }

  /// Called once after unlock: checks silently if allowed and due (at most every 12 hours).
  Future<void> autoCheck() async {
    if (_autoTried) return;
    _autoTried = true;
    await _boot;
    if (!ref.mounted) return;
    if (!await _prefs.autoUpdate()) return;
    if (!autoCheckDue(await _prefs.lastUpdateCheck(), DateTime.now())) return;
    await check(silent: true);
  }

  Future<void> check({bool silent = false}) async {
    await _boot;
    if (!ref.mounted) return;
    if (state.status == UpdateStatus.checking || state.status == UpdateStatus.downloading) return;
    final before = state.status;
    state = state.copyWith(status: UpdateStatus.checking);
    final v = state.version ?? await appVersion();
    // A failed check never hides an update that was already found.
    UpdateStatus fallback(UpdateStatus s) => state.hasUpdate ? before : s;
    try {
      final json = await _channel.invokeMethod<String>('check') ?? '';
      final m = UpdateManifest.parse(json);
      final now = DateTime.now();
      await _prefs.setLastUpdateCheck(now);
      await _prefs.setUpdateManifest(json);
      if (!ref.mounted) return;
      state = state.copyWith(lastCheck: now);
      if (v != null && m.isNewerThan(v.code)) {
        await _offer(m, v);
      } else {
        state = state.copyWith(version: v, manifest: m, status: UpdateStatus.upToDate, message: silent ? null : "You're on the latest version.");
      }
    } on MissingPluginException {
      state = state.copyWith(status: UpdateStatus.unavailable, message: silent ? null : 'Updates are available on Android.');
    } on PlatformException catch (e) {
      final offline = e.code == 'offline';
      state = state.copyWith(
        status: fallback(offline ? UpdateStatus.offline : UpdateStatus.failed),
        message: silent ? null : (offline ? offlineMessage : "Couldn't check for updates right now. Please try again in a while."),
      );
    } on FormatException {
      state = state.copyWith(status: fallback(UpdateStatus.failed), message: silent ? null : "Couldn't read the update details. Please try again in a while.");
    }
  }

  /// "Not now": quiet for a few days. A newer version is announced right away.
  Future<void> dismiss() async {
    state = state.copyWith(dismissed: true);
    final m = state.manifest;
    if (m != null) await _prefs.setUpdateSnoozed(m.versionCode, DateTime.now().add(updateSnooze));
  }

  /// "What's new" was opened or closed.
  Future<void> seenWhatsNew() async {
    if (!state.whatsNew) return;
    state = state.copyWith(whatsNew: false);
    final v = state.version;
    if (v != null) await _prefs.setSeenVersion(v.name);
  }

  /// Downloads (or continues), verifies, then opens Android's installer.
  Future<void> download() async {
    if (state.status == UpdateStatus.downloading) return;
    final m = state.manifest;
    if (m == null || !isAllowedUpdateUrl(m.apkUrl, requireRepo: true)) return;
    state = state.copyWith(status: UpdateStatus.downloading);
    _sub?.cancel();
    _sub = _progress.receiveBroadcastStream().listen((e) {
      if (e is Map && state.status == UpdateStatus.downloading) {
        state = state.copyWith(received: (e['received'] as num?)?.toInt() ?? state.received, retrying: e['retrying'] == true);
      }
    }, onError: (Object _) {});
    try {
      await _channel.invokeMethod<String>('download', {'url': m.apkUrl, ..._target(m)});
      await _sub?.cancel();
      state = state.copyWith(status: UpdateStatus.ready, received: m.sizeBytes);
      await install();
    } on PlatformException catch (e) {
      await _sub?.cancel();
      if (e.code == 'stale') {
        // The release changed after it was announced: read the new details, then let her decide.
        state = state.copyWith(status: UpdateStatus.available, received: 0);
        await check(silent: true);
        if (state.hasUpdate) state = state.copyWith(message: downloadProblem('stale', partKept: false));
        return;
      }
      final kept = const {'cancelled', 'offline', 'failed', 'storage'}.contains(e.code);
      state = state.copyWith(
        status: UpdateStatus.available,
        received: kept ? null : 0,
        message: downloadProblem(e.code, partKept: kept && state.received > 0),
      );
    } on MissingPluginException {
      state = state.copyWith(status: UpdateStatus.unavailable);
    }
  }

  /// Pauses the download; the part that arrived is kept.
  Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('cancel');
    } on MissingPluginException {
      // Nothing running.
    }
  }

  /// Hands the verified file to Android. Laine cannot see what happens there, so the update simply
  /// stays "ready": if she comes back without installing, the button still works.
  Future<void> install() async {
    final m = state.manifest;
    if (m == null) return;
    // The installer and the settings screen briefly hide Laine; don't lock for that trip.
    ref.read(sessionProvider.notifier).pauseAutoLock();
    try {
      final r = await _channel.invokeMethod<String>('install', _target(m));
      state = r == 'needs_permission'
          ? state.copyWith(
              status: UpdateStatus.needsPermission,
              message: 'Android needs your OK first: allow Laine to install updates, then come back here.',
            )
          : state.copyWith(status: UpdateStatus.ready, message: 'Follow the steps from Android to finish. Your entries stay as they are.');
    } on PlatformException catch (e) {
      final gone = e.code == 'missing';
      state = state.copyWith(
        status: gone ? UpdateStatus.available : UpdateStatus.ready,
        received: gone ? 0 : null,
        message: gone ? 'The download is no longer on this phone. Please download it again.' : "Couldn't open Android's installer. Please try again.",
      );
    } on MissingPluginException {
      state = state.copyWith(status: UpdateStatus.unavailable);
    }
  }
}
