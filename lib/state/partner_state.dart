/// Partner Mode state, on both sides.
///  - Her side ([partnerOwnerProvider]): pairing, privacy scopes, Care Signals, live sync of an
///    encrypted payload built only from the real vault, and "Disconnect & wipe".
///  - Partner side ([partnerViewerProvider]): claiming a code, pulling and decrypting updates,
///    the care checklist and a discreet reminder. Works offline from the last synced state.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database.dart';
import '../data/vault_service.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/partner.dart';
import '../partner/partner_crypto.dart';
import '../partner/relay_client.dart';
import '../ui/native.dart' as native;
import 'session.dart';

final partnerRelayProvider = Provider<PartnerRelayApi>((ref) => const NativePartnerRelay());

/// Wall clock for sync timestamps (overridable in tests).
final partnerClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

// ---------------------------------------------------------------------------
// Her side
// ---------------------------------------------------------------------------

class PartnerOwnerState {
  const PartnerOwnerState({
    this.loaded = false,
    this.configured = false,
    this.linked = false,
    this.scopes = const PartnerScopes(),
    this.care,
    this.careDay,
    this.lastSyncAt,
    this.dirty = false,
    this.code,
    this.codeExpires,
    this.busy = false,
    this.message,
  });

  final bool loaded;

  /// The relay is set up in this build (secrets present at build time).
  final bool configured;
  final bool linked;
  final PartnerScopes scopes;
  final CareSignal? care;
  final int? careDay;
  final DateTime? lastSyncAt;

  /// An update is waiting for a connection.
  final bool dirty;

  /// The 6-digit code while it is valid.
  final String? code;
  final DateTime? codeExpires;
  final bool busy;
  final String? message;

  CareSignal? careFor(int today) => careDay == today ? care : null;

  PartnerOwnerState copyWith({
    bool? loaded,
    bool? configured,
    bool? linked,
    PartnerScopes? scopes,
    Object? care = _keep,
    Object? careDay = _keep,
    Object? lastSyncAt = _keep,
    bool? dirty,
    Object? code = _keep,
    Object? codeExpires = _keep,
    bool? busy,
    Object? message = _keep,
  }) =>
      PartnerOwnerState(
        loaded: loaded ?? this.loaded,
        configured: configured ?? this.configured,
        linked: linked ?? this.linked,
        scopes: scopes ?? this.scopes,
        care: identical(care, _keep) ? this.care : care as CareSignal?,
        careDay: identical(careDay, _keep) ? this.careDay : careDay as int?,
        lastSyncAt: identical(lastSyncAt, _keep) ? this.lastSyncAt : lastSyncAt as DateTime?,
        dirty: dirty ?? this.dirty,
        code: identical(code, _keep) ? this.code : code as String?,
        codeExpires: identical(codeExpires, _keep) ? this.codeExpires : codeExpires as DateTime?,
        busy: busy ?? this.busy,
        message: identical(message, _keep) ? this.message : message as String?,
      );
}

const Object _keep = Object();

/// "Synced just now", "Synced 5 min ago", "Waiting for connection".
String syncLabel(DateTime? at, bool dirty, DateTime now) {
  if (dirty) return 'Waiting for a connection';
  if (at == null) return 'Not synced yet';
  final m = now.difference(at).inMinutes;
  if (m < 1) return 'Synced just now';
  if (m < 60) return 'Synced $m min ago';
  final h = m ~/ 60;
  if (h < 24) return 'Synced $h h ago';
  return 'Synced ${fmtDay(dayOf(at))}';
}

final partnerOwnerProvider = NotifierProvider<PartnerOwnerNotifier, PartnerOwnerState>(PartnerOwnerNotifier.new);

class PartnerOwnerNotifier extends Notifier<PartnerOwnerState> {
  String? _lastPushed;
  bool _pushing = false;

  @override
  PartnerOwnerState build() {
    // Re-sync whenever the real vault's data changes (a log, a new prediction).
    ref.listen(todayModelProvider, (_, _) => unawaited(sync()));
    ref.listen(sessionProvider.select((s) => (s.phase, s.kind)), (_, next) {
      if (next.$1 == SessionPhase.unlocked && next.$2 == VaultKind.real) {
        unawaited(load());
      } else {
        _lastPushed = null;
        state = const PartnerOwnerState();
      }
    });
    Future.microtask(load);
    return const PartnerOwnerState();
  }

  PartnerRelayApi get _relay => ref.read(partnerRelayProvider);
  DateTime _now() => ref.read(partnerClockProvider)();

  void _set(PartnerOwnerState s) {
    if (ref.mounted) state = s;
  }

  Future<void> load() async {
    final repo = ref.read(sessionProvider.notifier).realRepository;
    final configured = await _relay.configured();
    if (repo == null) {
      _set(PartnerOwnerState(loaded: true, configured: configured));
      return;
    }
    final row = await repo.partnerLink();
    final room = await ref.read(appPrefsProvider).partnerRoom();
    if (row == null || room == null) {
      _set(PartnerOwnerState(loaded: true, configured: configured));
      return;
    }
    _set(PartnerOwnerState(
      loaded: true,
      configured: configured,
      linked: true,
      scopes: PartnerScopes.fromJson((jsonDecode(row.scopes) as Map).cast<String, Object?>()),
      care: careSignalFromName(row.careSignal),
      careDay: row.careDay,
      lastSyncAt: row.lastSyncAt == null ? null : DateTime.fromMillisecondsSinceEpoch(row.lastSyncAt!),
      dirty: row.dirty,
    ));
    await sync();
  }

  /// The payload that would be shared right now (also powers "Preview Partner View").
  Map<String, Object?>? currentPayload({PartnerScopes? scopes}) {
    final m = ref.read(todayModelProvider);
    if (m == null || ref.read(sessionProvider).kind != VaultKind.real) return null;
    final s = m.snapshot;
    return buildPartnerPayload(
      PartnerSource(
        mode: s.mode,
        today: m.today,
        prediction: m.prediction,
        starts: s.starts,
        isBleeding: s.isBleeding,
        todayLog: s.logs[m.today],
        lmpDay: s.lmpDay,
        careSignal: state.careFor(m.today),
      ),
      scopes ?? state.scopes,
      now: _now(),
    );
  }

  /// Creates the room (first time) and a fresh 6-digit code valid for 10 minutes.
  Future<void> startPairing() async {
    final repo = ref.read(sessionProvider.notifier).realRepository;
    if (repo == null || state.busy) return;
    if (ref.read(todayModelProvider)?.snapshot.mode == LifeMode.teen) return;
    if (!await _relay.configured()) {
      _set(state.copyWith(configured: false, message: const RelayException(RelayError.notConfigured).message));
      return;
    }
    _set(state.copyWith(busy: true, message: null));
    final prefs = ref.read(appPrefsProvider);
    try {
      final saved = await prefs.partnerRoom();
      final room = saved != null && saved['revokePending'] != true ? PartnerRoom.fromJson(saved) : PartnerRoom.generate();
      final code = newPairingCode();
      final sealed = await Isolate.run(() => sealHandshake(room, code));
      await _relay.createPairing(pairingLookup(code), sealed);
      await prefs.setPartnerRoom(room.toJson());
      if (!state.linked) {
        await repo.setPartnerLink(PartnerLinksCompanion.insert(
          roomId: room.roomId,
          linkedAt: _now().millisecondsSinceEpoch,
          scopes: Value(jsonEncode(state.scopes.toJson())),
        ));
      }
      _lastPushed = null;
      _set(state.copyWith(
        linked: true,
        configured: true,
        code: code,
        codeExpires: _now().add(pairingLifetime),
        busy: false,
        dirty: true,
      ));
      await sync(force: true);
    } on RelayException catch (e) {
      _set(state.copyWith(busy: false, message: e.message));
    }
  }

  /// Pushes the latest encrypted payload when something changed. Offline: marks it queued.
  Future<void> sync({bool force = false}) async {
    if (!state.linked || _pushing) return;
    final repo = ref.read(sessionProvider.notifier).realRepository;
    final roomJson = await ref.read(appPrefsProvider).partnerRoom();
    final payload = currentPayload();
    if (repo == null || roomJson == null || payload == null) return;
    final comparable = jsonEncode({...payload}..remove('at'));
    if (!force && !state.dirty && comparable == _lastPushed) return;
    final room = PartnerRoom.fromJson(roomJson);
    _pushing = true;
    try {
      final blob = sealRoom(payload, room);
      await _relay.push(room.roomId, room.writeTokenHex!, blob);
      final now = _now();
      _lastPushed = comparable;
      await repo.updatePartnerLink(PartnerLinksCompanion(lastSyncAt: Value(now.millisecondsSinceEpoch), dirty: const Value(false)));
      _set(state.copyWith(lastSyncAt: now, dirty: false, message: null));
    } on RelayException catch (e) {
      await repo.updatePartnerLink(const PartnerLinksCompanion(dirty: Value(true)));
      _set(state.copyWith(dirty: true, message: e.error == RelayError.offline ? null : e.message));
    } finally {
      _pushing = false;
    }
  }

  Future<void> setScopes(PartnerScopes scopes) async {
    final repo = ref.read(sessionProvider.notifier).realRepository;
    if (repo == null) return;
    _set(state.copyWith(scopes: scopes, dirty: true));
    if (state.linked) {
      await repo.updatePartnerLink(PartnerLinksCompanion(scopes: Value(jsonEncode(scopes.toJson())), dirty: const Value(true)));
      await sync(force: true);
    }
  }

  /// Sends (or clears, when tapped again) today's Care Signal.
  Future<void> setCare(CareSignal? signal) async {
    final repo = ref.read(sessionProvider.notifier).realRepository;
    if (repo == null || !state.linked) return;
    final today = ref.read(todayProvider);
    final next = state.careFor(today) == signal ? null : signal;
    _set(state.copyWith(care: next, careDay: next == null ? null : today, dirty: true));
    await repo.updatePartnerLink(PartnerLinksCompanion(
      careSignal: Value(next?.name),
      careDay: Value(next == null ? null : today),
      dirty: const Value(true),
    ));
    await sync(force: true);
  }

  /// Erases the server copy and every local partner key.
  Future<void> disconnect() async {
    final repo = ref.read(sessionProvider.notifier).realRepository;
    final prefs = ref.read(appPrefsProvider);
    final roomJson = await prefs.partnerRoom();
    var erased = true;
    if (roomJson != null) {
      final room = PartnerRoom.fromJson(roomJson);
      try {
        await _relay.revoke(room.roomId, room.writeTokenHex!);
        await prefs.setPartnerRoom(null);
      } on RelayException {
        // Keep only what is needed to erase the server copy later; the link itself is gone.
        erased = false;
        await prefs.setPartnerRoom({...room.toJson(), 'revokePending': true});
      }
    }
    await repo?.clearPartnerLink();
    _lastPushed = null;
    _set(PartnerOwnerState(
      loaded: true,
      configured: state.configured,
      message: erased ? 'Partner disconnected · shared data erased' : 'Disconnected. The shared copy will be erased when you are back online.',
    ));
  }

  /// Retries an erase that could not reach the relay earlier.
  Future<void> retryPendingRevoke() async {
    final prefs = ref.read(appPrefsProvider);
    final roomJson = await prefs.partnerRoom();
    if (roomJson == null || roomJson['revokePending'] != true) return;
    final room = PartnerRoom.fromJson(roomJson);
    try {
      await _relay.revoke(room.roomId, room.writeTokenHex!);
      await prefs.setPartnerRoom(null);
    } on RelayException {
      // Still offline.
    }
  }

  void clearMessage() => _set(state.copyWith(message: null));
}

// ---------------------------------------------------------------------------
// Partner side
// ---------------------------------------------------------------------------

class PartnerViewerState {
  const PartnerViewerState({
    this.loaded = false,
    this.linked = false,
    this.view,
    this.syncedAt,
    this.ended = false,
    this.busy = false,
    this.error,
    this.checked = const {},
    this.checkDay,
    this.remind = false,
    this.preview = false,
  });

  final bool loaded;
  final bool linked;
  final PartnerView? view;
  final DateTime? syncedAt;

  /// She disconnected (the room is gone).
  final bool ended;
  final bool busy;
  final String? error;

  /// Ticked care ideas, for [checkDay] only.
  final Set<int> checked;
  final int? checkDay;

  /// "Notify me 2 days before her period window starts".
  final bool remind;

  /// Showing her own phone's data locally ("Preview Partner View"); nothing is sent.
  final bool preview;

  PartnerViewerState copyWith({
    bool? loaded,
    bool? linked,
    Object? view = _keep,
    Object? syncedAt = _keep,
    bool? ended,
    bool? busy,
    Object? error = _keep,
    Set<int>? checked,
    Object? checkDay = _keep,
    bool? remind,
    bool? preview,
  }) =>
      PartnerViewerState(
        loaded: loaded ?? this.loaded,
        linked: linked ?? this.linked,
        view: identical(view, _keep) ? this.view : view as PartnerView?,
        syncedAt: identical(syncedAt, _keep) ? this.syncedAt : syncedAt as DateTime?,
        ended: ended ?? this.ended,
        busy: busy ?? this.busy,
        error: identical(error, _keep) ? this.error : error as String?,
        checked: checked ?? this.checked,
        checkDay: identical(checkDay, _keep) ? this.checkDay : checkDay as int?,
        remind: remind ?? this.remind,
        preview: preview ?? this.preview,
      );
}

final partnerViewerProvider = NotifierProvider<PartnerViewerNotifier, PartnerViewerState>(PartnerViewerNotifier.new);

class PartnerViewerNotifier extends Notifier<PartnerViewerState> {
  @override
  PartnerViewerState build() {
    Future.microtask(load);
    return const PartnerViewerState();
  }

  PartnerRelayApi get _relay => ref.read(partnerRelayProvider);
  DateTime _now() => ref.read(partnerClockProvider)();

  void _set(PartnerViewerState s) {
    if (ref.mounted) state = s;
  }

  Future<void> load() async {
    final j = await ref.read(appPrefsProvider).partnerViewer();
    if (j == null || j['roomId'] == null) {
      if (!state.preview) _set(state.copyWith(loaded: true, linked: false));
      return;
    }
    PartnerView? view;
    final payload = j['payload'];
    if (payload is Map) {
      try {
        view = PartnerView.fromPayload(payload.cast<String, Object?>());
      } catch (_) {}
    }
    final checked = j['checked'];
    _set(PartnerViewerState(
      loaded: true,
      linked: true,
      view: view,
      syncedAt: j['syncedAt'] is int ? DateTime.fromMillisecondsSinceEpoch(j['syncedAt']! as int) : null,
      ended: j['ended'] == true,
      checked: checked is List ? {for (final x in checked) if (x is int) x} : const {},
      checkDay: j['checkDay'] as int?,
      remind: j['remind'] == true,
    ));
  }

  Future<void> _save({PartnerRoom? room, Map<String, Object?>? payload}) async {
    final prefs = ref.read(appPrefsProvider);
    final old = await prefs.partnerViewer() ?? {};
    await prefs.setPartnerViewer({
      ...old,
      if (room != null) 'roomId': room.roomId,
      if (room != null) 'roomKey': room.roomKeyHex,
      if (payload != null) 'payload': payload,
      'syncedAt': state.syncedAt?.millisecondsSinceEpoch,
      'ended': state.ended,
      'checked': state.checked.toList(),
      'checkDay': state.checkDay,
      'remind': state.remind,
    });
  }

  /// Claims her 6-digit code. Returns an error message, or null on success.
  Future<String?> claim(String input) async {
    final code = normalizePairingCode(input);
    if (code == null) return 'Enter the 6-digit code from her phone.';
    if (!await _relay.configured()) return const RelayException(RelayError.notConfigured).message;
    _set(state.copyWith(busy: true, error: null));
    try {
      final blob = await _relay.claimPairing(pairingLookup(code));
      if (blob == null) {
        _set(state.copyWith(busy: false));
        return "That code didn't work. Codes last 10 minutes and work once, so ask her for a new one.";
      }
      final room = await Isolate.run(() => openHandshake(blob, code));
      _set(state.copyWith(linked: true, ended: false, preview: false, busy: false, loaded: true));
      await _save(room: room);
      await refresh();
      return null;
    } on RelayException catch (e) {
      _set(state.copyWith(busy: false));
      return e.message;
    } on PartnerCryptoException catch (e) {
      _set(state.copyWith(busy: false));
      return e.message;
    }
  }

  /// Pulls and decrypts the latest update. Offline: keeps the last synced state.
  Future<void> refresh() async {
    if (state.preview) return;
    final j = await ref.read(appPrefsProvider).partnerViewer();
    if (j == null || j['roomId'] == null) return;
    final room = PartnerRoom(roomId: j['roomId']! as String, roomKeyHex: j['roomKey']! as String);
    try {
      final update = await _relay.pull(room.roomId);
      if (update == null) {
        _set(state.copyWith(ended: true, error: null));
        await _save();
        return;
      }
      final payload = openRoom(update.blob, room);
      final view = PartnerView.fromPayload(payload);
      _set(state.copyWith(view: view, syncedAt: _now(), ended: false, error: null));
      await _save(payload: payload);
      await _scheduleReminder();
    } on RelayException catch (e) {
      _set(state.copyWith(error: e.error == RelayError.offline ? 'Offline · showing her last update' : e.message));
    } on PartnerCryptoException catch (e) {
      _set(state.copyWith(error: e.message));
    } on FormatException {
      _set(state.copyWith(error: 'Update Laine to see her latest update.'));
    }
  }

  /// Shows the partner dashboard from her own data, on her own phone. Nothing leaves it.
  void preview(Map<String, Object?> payload) {
    _set(PartnerViewerState(loaded: true, linked: true, preview: true, view: PartnerView.fromPayload(payload), syncedAt: _now()));
  }

  Future<void> toggleCheck(int index, int today) async {
    final base = state.checkDay == today ? state.checked : <int>{};
    final next = {...base};
    if (!next.remove(index)) next.add(index);
    _set(state.copyWith(checked: next, checkDay: today));
    if (!state.preview) await _save();
  }

  Future<void> setRemind(bool on) async {
    if (on && !await native.requestNotificationPermission()) return;
    _set(state.copyWith(remind: on));
    if (state.preview) return;
    await _save();
    await _scheduleReminder();
  }

  Future<void> _scheduleReminder() async {
    final next = state.view?.next;
    final items = <Map<String, Object?>>[];
    if (state.remind && next != null && !state.ended) {
      final d = dateOfDay(next.lo - 2);
      final at = DateTime(d.year, d.month, d.day, 9);
      if (at.isAfter(_now())) {
        items.add({
          'id': 4,
          'title': partnerReminderTitle,
          'body': partnerReminderBody,
          'daily': false,
          'atMillis': at.millisecondsSinceEpoch,
        });
      }
    }
    await native.schedulePartnerReminder(jsonEncode(items));
  }

  /// Leaves the partner view and wipes its keys and cached update.
  Future<void> disconnect() async {
    await ref.read(appPrefsProvider).setPartnerViewer(null);
    await native.schedulePartnerReminder('[]');
    _set(const PartnerViewerState(loaded: true));
  }

  void endPreview() => _set(const PartnerViewerState(loaded: true));
}
