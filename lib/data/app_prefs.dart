import 'dart:convert';

import 'vault_service.dart';

/// Small app-level settings that must be readable before a vault is unlocked (biometric
/// unlock, disguise branding, update checks). Kept in the platform keystore with the vault
/// keys, and erased by "Delete everything". Never holds health data.
class AppPrefs {
  const AppPrefs(this._keys);
  final KeyStore _keys;

  static const _bio = 'laine.app.bio';
  static const _bioIv = 'laine.app.bio.iv';
  static const _bioCt = 'laine.app.bio.ct';
  static const _bioAlias = 'laine.app.bio.alias';
  static const _disguise = 'laine.app.disguise';
  static const _blockScreenshots = 'laine.app.block_screenshots';
  static const _autoUpdate = 'laine.app.autoupdate';
  static const _lastCheck = 'laine.app.lastcheck';
  static const _manifest = 'laine.app.update.manifest';
  static const _snooze = 'laine.app.update.snooze';
  static const _seenVersion = 'laine.app.seen_version';

  Future<String?> _read(String k) async {
    try {
      return await _keys.read(k);
    } catch (_) {
      return null; // Keystore unavailable (tests, desktop): use defaults.
    }
  }

  Future<void> _write(String k, String v) async {
    try {
      await _keys.write(k, v);
    } catch (_) {
      // Ignore: the setting simply won't persist on this platform.
    }
  }

  Future<bool> biometricEnabled() async => await _read(_bio) == '1';

  Future<(String, String, String?)?> biometricBlob() async {
    final iv = await _read(_bioIv), ct = await _read(_bioCt), alias = await _read(_bioAlias);
    if (iv == null || iv.isEmpty || ct == null || ct.isEmpty) return null;
    return (iv, ct, alias == null || alias.isEmpty ? null : alias);
  }

  Future<void> setBiometric(String? iv, String? ct, {String? alias}) async {
    await _write(_bio, iv != null && ct != null ? '1' : '0');
    await _write(_bioIv, iv ?? '');
    await _write(_bioCt, ct ?? '');
    await _write(_bioAlias, alias ?? '');
  }

  Future<bool> disguised() async => await _read(_disguise) == '1';
  Future<void> setDisguised(bool on) => _write(_disguise, on ? '1' : '0');

  Future<bool> blockScreenshots() async => await _read(_blockScreenshots) == '1';
  Future<void> setBlockScreenshots(bool on) => _write(_blockScreenshots, on ? '1' : '0');

  /// Default on: a silent check at most every 12 hours. Sends no health data.
  Future<bool> autoUpdate() async => await _read(_autoUpdate) != '0';
  Future<void> setAutoUpdate(bool on) => _write(_autoUpdate, on ? '1' : '0');

  Future<DateTime?> lastUpdateCheck() async {
    final v = int.tryParse(await _read(_lastCheck) ?? '');
    return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v);
  }

  Future<void> setLastUpdateCheck(DateTime t) => _write(_lastCheck, '${t.millisecondsSinceEpoch}');

  /// The last update manifest, so a found update is still offered after Laine restarts.
  Future<String?> updateManifest() => _read(_manifest);
  Future<void> setUpdateManifest(String json) => _write(_manifest, json);

  /// "Not now": which version, and until when ("code:millis").
  Future<String?> updateSnoozed() => _read(_snooze);
  Future<void> setUpdateSnoozed(int versionCode, DateTime until) => _write(_snooze, '$versionCode:${until.millisecondsSinceEpoch}');

  /// The version whose "What's new" was last shown or skipped.
  Future<String?> seenVersion() => _read(_seenVersion);
  Future<void> setSeenVersion(String name) => _write(_seenVersion, name);

  // ---- Partner Mode --------------------------------------------------------------------
  // Her room secrets (room id, 256-bit room key, write token) and the partner view's state live
  // here, in Keystore-backed storage, never in the database or a backup.

  static const _partnerRoom = 'laine.partner.room';
  static const _partnerViewer = 'laine.partner.viewer';
  static const _partnerOnly = 'laine.partner.only';
  static const _partnerLastSeq = 'laine.partner.last_seq';

  Future<Map<String, Object?>?> _json(String k) async {
    final v = await _read(k);
    if (v == null || v.isEmpty) return null;
    try {
      return (jsonDecode(v) as Map).cast<String, Object?>();
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Object?>?> partnerRoom() => _json(_partnerRoom);
  Future<void> setPartnerRoom(Map<String, Object?>? room) => _write(_partnerRoom, room == null ? '' : jsonEncode(room));

  Future<Map<String, Object?>?> partnerViewer() => _json(_partnerViewer);
  Future<void> setPartnerViewer(Map<String, Object?>? v) => _write(_partnerViewer, v == null ? '' : jsonEncode(v));

  /// Monotonic anti-rollback sequence number last accepted by the partner viewer.
  Future<int> partnerLastSeq() async => int.tryParse(await _read(_partnerLastSeq) ?? '') ?? 0;
  Future<void> setPartnerLastSeq(int seq) => _write(_partnerLastSeq, '$seq');

  /// Chosen "I'm a partner" at first run: after PIN setup, the phone opens to the partner view.
  Future<bool> partnerOnly() async => await _read(_partnerOnly) == '1';
  Future<void> setPartnerOnly(bool on) => _write(_partnerOnly, on ? '1' : '0');
}
