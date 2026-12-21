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
  available,
  downloading,
  needsPermission,
  installing,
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
    this.total = 0,
    this.message,
    this.dismissed = false,
    this.autoCheck = true,
  });

  final UpdateStatus status;
  final AppVersion? version;
  final UpdateManifest? manifest;
  final int received;
  final int total;
  final String? message;
  final bool dismissed;
  final bool autoCheck;

  bool get hasUpdate => manifest != null && version != null && manifest!.isNewerThan(version!.code);

  UpdateState copyWith({
    UpdateStatus? status,
    AppVersion? version,
    UpdateManifest? manifest,
    int? received,
    int? total,
    String? message,
    bool? dismissed,
    bool? autoCheck,
  }) =>
      UpdateState(
        status: status ?? this.status,
        version: version ?? this.version,
        manifest: manifest ?? this.manifest,
        received: received ?? this.received,
        total: total ?? this.total,
        message: message,
        dismissed: dismissed ?? this.dismissed,
        autoCheck: autoCheck ?? this.autoCheck,
      );
}

const String offlineMessage = "You're offline. Everything in Laine works without internet — check again when connected.";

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
    Future.microtask(_init);
    return const UpdateState();
  }

  AppPrefs get _prefs => ref.read(appPrefsProvider);

  Future<void> _init() async {
    final v = await appVersion();
    final auto = await _prefs.autoUpdate();
    state = state.copyWith(version: v, autoCheck: auto, status: v == null ? UpdateStatus.unavailable : null);
  }

  Future<void> setAutoCheck(bool on) async {
    await _prefs.setAutoUpdate(on);
    state = state.copyWith(autoCheck: on);
  }

  /// Called once after unlock: checks silently if allowed and due (at most every 12 hours).
  Future<void> autoCheck() async {
    if (_autoTried) return;
    _autoTried = true;
    if (!await _prefs.autoUpdate()) return;
    if (!autoCheckDue(await _prefs.lastUpdateCheck(), DateTime.now())) return;
    await check(silent: true);
  }

  Future<void> check({bool silent = false}) async {
    if (state.status == UpdateStatus.checking || state.status == UpdateStatus.downloading) return;
    state = state.copyWith(status: UpdateStatus.checking, message: silent ? null : 'Checking…');
    final v = state.version ?? await appVersion();
    try {
      final json = await _channel.invokeMethod<String>('check');
      await _prefs.setLastUpdateCheck(DateTime.now());
      final m = UpdateManifest.parse(json ?? '');
      final newer = v != null && m.isNewerThan(v.code);
      state = state.copyWith(
        version: v,
        manifest: m,
        status: newer ? UpdateStatus.available : UpdateStatus.upToDate,
        message: newer ? null : (silent ? null : "You're on the latest version."),
        dismissed: false,
      );
    } on MissingPluginException {
      state = state.copyWith(status: UpdateStatus.unavailable, message: silent ? null : 'Updates are available on Android.');
    } on PlatformException catch (e) {
      final offline = e.code == 'offline';
      state = state.copyWith(
        status: offline ? UpdateStatus.offline : UpdateStatus.failed,
        message: silent ? null : (offline ? offlineMessage : "Couldn't check for updates right now."),
      );
    } on FormatException {
      state = state.copyWith(status: UpdateStatus.failed, message: silent ? null : "Couldn't read the update details.");
    }
  }

  void dismiss() => state = state.copyWith(dismissed: true);

  Future<void> download() async {
    if (state.status == UpdateStatus.downloading) return;
    final m = state.manifest;
    if (m == null || !isAllowedUpdateUrl(m.apkUrl, requireRepo: true)) return;
    state = state.copyWith(status: UpdateStatus.downloading, received: 0, total: m.sizeBytes);
    _sub?.cancel();
    _sub = _progress.receiveBroadcastStream().listen((e) {
      if (e is Map) {
        state = state.copyWith(
          received: (e['received'] as num?)?.toInt() ?? state.received,
          total: (e['total'] as num?)?.toInt() ?? state.total,
        );
      }
    }, onError: (Object _) {});
    try {
      await _channel.invokeMethod<String>('download', {'url': m.apkUrl, 'sha256': m.sha256, 'sizeBytes': m.sizeBytes});
      await _sub?.cancel();
      await install();
    } on PlatformException catch (e) {
      await _sub?.cancel();
      state = state.copyWith(
        status: UpdateStatus.available,
        message: switch (e.code) {
          'checksum' => 'The download did not match its checksum, so it was deleted. Please try again.',
          'cancelled' => 'Download cancelled.',
          'offline' => offlineMessage,
          _ => "Couldn't download the update. Please try again.",
        },
      );
    } on MissingPluginException {
      state = state.copyWith(status: UpdateStatus.unavailable);
    }
  }

  Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('cancel');
    } on MissingPluginException {
      // Nothing running.
    }
  }

  Future<void> install() async {
    // The installer and the settings screen briefly hide Laine; don't lock for that trip.
    ref.read(sessionProvider.notifier).pauseAutoLock();
    state = state.copyWith(
      status: UpdateStatus.installing,
      message: 'If Android asks, allow Laine to install updates once in settings, then return here.',
    );
    try {
      final r = await _channel.invokeMethod<String>('install');
      state = state.copyWith(
        status: r == 'needs_permission' ? UpdateStatus.needsPermission : UpdateStatus.installing,
        message: r == 'needs_permission' ? 'Allow Laine to install updates once in Android settings, then return here.' : null,
      );
    } on PlatformException {
      state = state.copyWith(status: UpdateStatus.available, message: "Couldn't open the installer. Please try again.");
    } on MissingPluginException {
      state = state.copyWith(status: UpdateStatus.unavailable);
    }
  }
}
