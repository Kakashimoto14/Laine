import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'database.dart';
import 'pin_hash.dart';

/// Explicit secure-storage options:
/// - Android `resetOnError: false` prevents transient Keystore glitches from silently calling
///   `deleteAll()` and destroying the user's vault keys.
/// - iOS `KeychainAccessibility.unlocked_this_device` keeps secrets out of Finder/iTunes backups.
const FlutterSecureStorage defaultSecureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(resetOnError: false),
  iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
);

/// Thrown when the platform keystore fails to read a secret (never silently deletes keys).
class VaultKeyStoreError implements Exception {
  const VaultKeyStoreError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Minimal key-value store for secrets. Production uses the Android Keystore / iOS Keychain
/// through `flutter_secure_storage`; tests use [MemoryKeyStore].
abstract interface class KeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<void> deleteAll();
}

class SecureKeyStore implements KeyStore {
  SecureKeyStore([FlutterSecureStorage? storage]) : _s = storage ?? defaultSecureStorage;
  final FlutterSecureStorage _s;

  /// Exposed for verification tests.
  FlutterSecureStorage get storage => _s;

  @override
  Future<String?> read(String key) async {
    try {
      return await _s.read(key: key);
    } on Object catch (e) {
      throw VaultKeyStoreError('Could not read from device keystore ($e). Your data was not erased.');
    }
  }

  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _s.delete(key: key);

  @override
  Future<void> deleteAll() => _s.deleteAll();
}

class MemoryKeyStore implements KeyStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<void> deleteAll() async => values.clear();
}

/// Monotonic device uptime reading (survives wall-clock manipulation).
typedef UptimeReading = ({int uptimeMs, int bootCount});

/// Which vault a PIN opened.
enum VaultKind { real, decoy }

class OpenVault {
  const OpenVault(this.kind, this.db);
  final VaultKind kind;
  final LaineDatabase db;
}

/// Thrown by [VaultService.unlock] while wrong-PIN throttling is active.
class PinLockedOut implements Exception {
  const PinLockedOut(this.remaining);
  final Duration remaining;
  @override
  String toString() => 'Too many wrong PINs. Try again in ${remaining.inSeconds} s.';
}

/// Wait time after [fails] wrong PINs in a row: none for the first 4, then 30 s, 5 min, 15 min.
Duration pinLockoutFor(int fails) => fails < 5
    ? Duration.zero
    : fails < 10
        ? const Duration(seconds: 30)
        : fails < 15
            ? const Duration(minutes: 5)
            : const Duration(minutes: 15);

class PinSetupError implements Exception {
  const PinSetupError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Owns both encrypted vaults.
///
/// * The real PIN opens `laine_vault.db`; the optional decoy PIN opens a physically separate
///   `laine_decoy.db` with its own random 256-bit key. A decoy session never touches the real
///   file or its key, so real data is never decrypted or loaded into memory.
/// * Each 256-bit database encryption key (DEK) is wrapped with a PIN-derived KEK
///   (PBKDF2-HMAC-SHA256 + AES-256-GCM) before being saved to the platform keystore. Raw DB
///   keys are never stored unencrypted by the PIN.
/// * Legacy v0.7.1 vaults (salted hash + raw dbkey) migrate transparently to wrapped DEKs on
///   their first successful PIN unlock.
/// * Unlocking derives against both slots every time so timing does not reveal a decoy.
class VaultService {
  VaultService({
    KeyStore? keyStore,
    Future<Directory> Function()? directory,
    this.iterations = pinDekIterations,
    DateTime Function()? clock,
    Future<UptimeReading?> Function()? uptime,
  })  : _clock = clock ?? DateTime.now,
        _uptime = uptime,
        _keys = keyStore ?? SecureKeyStore(),
        _directory = directory ?? getApplicationSupportDirectory;

  final KeyStore _keys;
  final DateTime Function() _clock;
  final Future<UptimeReading?> Function()? _uptime;

  /// The same keystore holds app-level settings (see AppPrefs).
  KeyStore get keyStore => _keys;
  final Future<Directory> Function() _directory;
  final int iterations;

  static const String realFile = 'laine_vault.db';
  static const String decoyFile = 'laine_decoy.db';

  static String _k(VaultKind v, String field) => 'laine.${v.name}.$field';
  static String _aad(VaultKind v) => 'laine-dek-v2:${v.name}';
  static const String _pinLenKey = 'laine.pin.len';

  OpenVault? _open;
  String? _realDekHex;

  /// The currently unlocked vault, or null while locked.
  OpenVault? get current => _open;

  Future<bool> isSetUp() async =>
      await _keys.read(_k(VaultKind.real, 'wrapped_dek')) != null ||
      await _keys.read(_k(VaultKind.real, 'hash')) != null;

  Future<bool> hasDecoy() async =>
      await _keys.read(_k(VaultKind.decoy, 'wrapped_dek')) != null ||
      await _keys.read(_k(VaultKind.decoy, 'hash')) != null;

  /// Stored PIN digit count (4 or 6). Legacy v0.7.1 vaults default to 4; new setups default to 6.
  Future<int> pinLength() async {
    final stored = int.tryParse(await _keys.read(_pinLenKey) ?? '');
    if (stored == 4 || stored == 6) return stored!;
    final hasLegacy = await _keys.read(_k(VaultKind.real, 'hash')) != null;
    return hasLegacy ? 4 : 6;
  }

  static bool validPin(String pin) => RegExp(r'^\d{4,6}$').hasMatch(pin);

  /// First-time setup: the real PIN plus an optional decoy PIN. Creates both encrypted files.
  Future<OpenVault> setUp({required String realPin, String? decoyPin}) async {
    if (await isSetUp()) throw const PinSetupError('Laine is already set up on this phone.');
    if (!validPin(realPin)) throw const PinSetupError('Use 4 to 6 digits.');
    if (decoyPin != null) {
      if (!validPin(decoyPin)) throw const PinSetupError('Use 4 to 6 digits for the decoy PIN.');
      if (decoyPin == realPin) throw const PinSetupError('The decoy PIN must be different from your PIN.');
      if (decoyPin.length != realPin.length) {
        throw PinSetupError('Use ${realPin.length} digits for the decoy PIN so both PINs match.');
      }
    }
    final realDek = await _createSlot(VaultKind.real, realPin);
    await _keys.write(_pinLenKey, '${realPin.length}');
    if (decoyPin != null) {
      final decoyDek = await _createSlot(VaultKind.decoy, decoyPin);
      // Create and close the decoy file now so both files exist on disk from day one.
      final decoy = await _openDbWithKey(VaultKind.decoy, decoyDek);
      await decoy.customSelect('SELECT 1').get();
      await decoy.close();
    }
    return _activateWithKey(VaultKind.real, realDek);
  }

  /// Adds or replaces the decoy PIN later. Requires the real vault to be unlocked.
  Future<void> setDecoyPin(String decoyPin) async {
    if (_open?.kind != VaultKind.real) throw const PinSetupError('Unlock with your real PIN first.');
    if (!validPin(decoyPin)) throw const PinSetupError('Use 4 to 6 digits.');
    // The lock screen accepts one PIN length, so both PINs must have it or the decoy can never
    // be entered.
    final len = await pinLength();
    if (decoyPin.length != len) {
      throw PinSetupError('Use $len digits for the decoy PIN so both PINs match.');
    }
    if (await _unwrapSlot(VaultKind.real, decoyPin) != null) {
      throw const PinSetupError('The decoy PIN must be different from your PIN.');
    }
    await _deleteFile(decoyFile);
    await _clearLegacySlot(VaultKind.decoy);
    final decoyDek = await _createSlot(VaultKind.decoy, decoyPin);
    final decoy = await _openDbWithKey(VaultKind.decoy, decoyDek);
    await decoy.customSelect('SELECT 1').get();
    await decoy.close();
  }

  /// Removes the decoy PIN and deletes `laine_decoy.db`. Requires the real vault to be unlocked.
  Future<void> removeDecoyPin() async {
    if (_open?.kind != VaultKind.real) throw const PinSetupError('Unlock with your real PIN first.');
    await _deleteFile(decoyFile);
    await _keys.delete(_k(VaultKind.decoy, 'wrapped_dek'));
    await _clearLegacySlot(VaultKind.decoy);
  }

  /// Changes the real vault PIN by re-wrapping the existing DEK (no database re-encryption).
  /// Requires the real vault to be unlocked and the current PIN verified.
  Future<void> changeRealPin({required String currentPin, required String newPin}) async {
    if (_open?.kind != VaultKind.real) throw const PinSetupError('Unlock with your real PIN first.');
    if (!validPin(newPin)) throw const PinSetupError('Use 4 to 6 digits.');
    if (await hasDecoy() && newPin.length != await pinLength()) {
      throw PinSetupError(
          'Keep ${await pinLength()} digits while a decoy PIN is set, or remove the decoy first.');
    }
    final dekHex = await _unwrapSlot(VaultKind.real, currentPin);
    if (dekHex == null) throw const PinSetupError("Current PIN didn't match.");
    if (await _unwrapSlot(VaultKind.decoy, newPin) != null) {
      throw const PinSetupError('Your PIN must be different from your decoy PIN.');
    }
    final dekBytes = fromHex(dekHex);
    try {
      final wrapped = await wrapDek(dekBytes, newPin, _aad(VaultKind.real), iterations: iterations);
      // Verify round-trip before overwriting stored slot.
      final verify = await unwrapDek(wrapped, newPin, _aad(VaultKind.real));
      if (verify == null || !constantTimeEquals(verify, dekBytes)) {
        throw const PinSetupError('Could not verify the new PIN. Nothing was changed.');
      }
      zeroBytes(verify);
      await _keys.write(_k(VaultKind.real, 'wrapped_dek'), wrapped);
      await _clearLegacySlot(VaultKind.real);
      await _keys.write(_pinLenKey, '${newPin.length}');
      _realDekHex = dekHex;
    } finally {
      zeroBytes(dekBytes);
    }
  }

  static const _failsKey = 'pin.fails';
  static const _untilKey = 'pin.lockedUntil';
  static const _untilUptimeKey = 'pin.lockedUntilUptime';
  static const _bootCountKey = 'pin.bootCount';
  static const _waitMsKey = 'pin.waitMs';

  /// Time left before another PIN may be tried (zero when not throttled).
  ///
  /// Uses monotonic device uptime + boot counter when available so advancing the wall clock
  /// or rebooting the phone cannot bypass lockout. Falls back to wall clock on platforms/tests
  /// without a monotonic source.
  Future<Duration> lockoutRemaining() async {
    final fails = int.tryParse(await _keys.read(_failsKey) ?? '') ?? 0;
    final cap = pinLockoutFor(fails);
    if (cap == Duration.zero) return Duration.zero;

    final up = _uptime != null ? await _uptime() : null;
    final untilUp = int.tryParse(await _keys.read(_untilUptimeKey) ?? '');
    final storedBoot = int.tryParse(await _keys.read(_bootCountKey) ?? '');
    final waitMs = int.tryParse(await _keys.read(_waitMsKey) ?? '') ?? cap.inMilliseconds;

    if (up != null && untilUp != null && untilUp > 0) {
      // Reboot or monotonic reset: enforce a fresh cooldown from current uptime.
      if ((storedBoot != null && storedBoot != up.bootCount) || up.uptimeMs + waitMs < untilUp) {
        final nextUntil = up.uptimeMs + waitMs;
        await _keys.write(_untilUptimeKey, '$nextUntil');
        await _keys.write(_bootCountKey, '${up.bootCount}');
        final d = Duration(milliseconds: waitMs);
        return d > cap ? cap : d;
      }
      final left = Duration(milliseconds: untilUp - up.uptimeMs);
      if (left <= Duration.zero) return Duration.zero;
      return left > cap ? cap : left;
    }

    final until = int.tryParse(await _keys.read(_untilKey) ?? '');
    if (until == null || until == 0) return Duration.zero;
    final left = Duration(milliseconds: until - _clock().millisecondsSinceEpoch);
    if (left <= Duration.zero) return Duration.zero;
    return left > cap ? cap : left;
  }

  Future<void> _resetFails() async {
    await _keys.write(_failsKey, '0');
    await _keys.write(_untilKey, '0');
    await _keys.write(_untilUptimeKey, '0');
    await _keys.write(_waitMsKey, '0');
  }

  Future<void> _recordFailure() async {
    final fails = (int.tryParse(await _keys.read(_failsKey) ?? '') ?? 0) + 1;
    await _keys.write(_failsKey, '$fails');
    final wait = pinLockoutFor(fails);
    await _keys.write(_waitMsKey, '${wait.inMilliseconds}');
    await _keys.write(_untilKey, '${_clock().add(wait).millisecondsSinceEpoch}');
    final up = _uptime != null ? await _uptime() : null;
    if (up != null && wait > Duration.zero) {
      await _keys.write(_untilUptimeKey, '${up.uptimeMs + wait.inMilliseconds}');
      await _keys.write(_bootCountKey, '${up.bootCount}');
    } else {
      await _keys.write(_untilUptimeKey, '0');
    }
  }

  /// Returns the vault this PIN opens, or null for a wrong PIN. Throws [PinLockedOut] while
  /// throttled. Both slots count toward the same limit, so throttling never reveals a decoy.
  Future<OpenVault?> unlock(String pin) async {
    final wait = await lockoutRemaining();
    if (wait > Duration.zero) throw PinLockedOut(wait);
    // Always evaluate both slots so timing never leaks whether a decoy PIN exists.
    final realDek = await _unwrapSlot(VaultKind.real, pin);
    final decoyDek = await _unwrapSlot(VaultKind.decoy, pin);
    if (realDek == null && decoyDek == null) {
      await _recordFailure();
      return null;
    }
    await _resetFails();
    await lock();
    return realDek != null
        ? _activateWithKey(VaultKind.real, realDek)
        : _activateWithKey(VaultKind.decoy, decoyDek!);
  }

  /// The real vault's database key, held in memory ONLY while the real vault is open
  /// (for biometric enrollment). Never readable from the decoy vault or while locked.
  Future<String?> realDbKeyWhileOpen() async => _open?.kind == VaultKind.real ? _realDekHex : null;

  /// Opens the real vault with a key unwrapped by a successful hardware biometric check.
  /// Enforces active PIN lockout and verifies the key directly against SQLite3MultipleCiphers.
  Future<OpenVault?> unlockWithRealKey(String keyHex) async {
    final wait = await lockoutRemaining();
    if (wait > Duration.zero) throw PinLockedOut(wait);
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(keyHex)) return null;
    final file = await fileFor(VaultKind.real);
    if (!await file.exists()) return null;
    LaineDatabase? db;
    try {
      db = openEncryptedDatabase(file, keyHex);
      await db.customSelect('SELECT 1').get();
    } on Object {
      await db?.close();
      return null;
    }
    await _resetFails();
    await lock();
    _realDekHex = keyHex;
    return _open = OpenVault(VaultKind.real, db);
  }

  /// Closes the open database and drops the in-memory DEK. Called when the app goes to background.
  Future<void> lock() async {
    final o = _open;
    _open = null;
    _realDekHex = null;
    await o?.db.close();
  }

  /// Decoy-only wipe: deletes ONLY `laine_decoy.db` (plus WAL/SHM/journal) and locks.
  /// Never touches the real vault, real keys, biometrics, or Partner Mode room.
  Future<void> wipeDecoyOnly() async {
    await lock();
    await _deleteFile(decoyFile);
  }

  /// "Delete everything" (real vault): closes and deletes both databases (with WAL/SHM/journal)
  /// and clears every key from secure storage. Irreversible.
  Future<void> wipe() async {
    await lock();
    for (final f in [realFile, decoyFile]) {
      await _deleteFile(f);
    }
    await _keys.deleteAll();
  }

  Future<File> fileFor(VaultKind v) async =>
      File(p.join((await _directory()).path, v == VaultKind.real ? realFile : decoyFile));

  // -------------------------------------------------------------------------

  Future<String> _createSlot(VaultKind v, String pin) async {
    final dek = randomBytes(32);
    final dekHex = toHex(dek);
    try {
      final wrapped = await wrapDek(dek, pin, _aad(v), iterations: iterations);
      await _keys.write(_k(v, 'wrapped_dek'), wrapped);
      await _clearLegacySlot(v);
      return dekHex;
    } finally {
      zeroBytes(dek);
    }
  }

  Future<void> _clearLegacySlot(VaultKind v) async {
    await _keys.delete(_k(v, 'salt'));
    await _keys.delete(_k(v, 'hash'));
    await _keys.delete(_k(v, 'dbkey'));
  }

  /// Unwraps the slot's 256-bit DEK if [pin] matches, or returns null.
  /// Transparently migrates legacy v0.7.1 slots (salt + hash + raw dbkey) on match.
  Future<String?> _unwrapSlot(VaultKind v, String pin) async {
    final wrapped = await _keys.read(_k(v, 'wrapped_dek'));
    if (wrapped != null) {
      final dek = await unwrapDek(wrapped, pin, _aad(v));
      if (dek == null) return null;
      final hex = toHex(dek);
      zeroBytes(dek);
      return hex;
    }

    // Legacy v0.7.1 slot migration path (salted PBKDF2 hash + raw dbkey).
    final saltHex = await _keys.read(_k(v, 'salt'));
    final hashHex = await _keys.read(_k(v, 'hash'));
    final legacyKey = await _keys.read(_k(v, 'dbkey'));
    if (saltHex != null && hashHex != null && legacyKey != null) {
      // Legacy hashes were created with pinIterations (or test iterations).
      final got = await hashPin(pin, fromHex(saltHex), iterations: iterations == pinDekIterations ? pinIterations : iterations);
      final matched = constantTimeEquals(got, fromHex(hashHex));
      zeroBytes(got);
      if (!matched) return null;
      // Migrate in-place to PIN-wrapped DEK, verify round-trip, then erase raw dbkey.
      final dekBytes = fromHex(legacyKey);
      try {
        final migrated = await wrapDek(dekBytes, pin, _aad(v), iterations: iterations);
        final verify = await unwrapDek(migrated, pin, _aad(v));
        if (verify != null && constantTimeEquals(verify, dekBytes)) {
          zeroBytes(verify);
          await _keys.write(_k(v, 'wrapped_dek'), migrated);
          if (v == VaultKind.real && await _keys.read(_pinLenKey) == null) {
            await _keys.write(_pinLenKey, '${pin.length}');
          }
          await _clearLegacySlot(v);
        }
      } finally {
        zeroBytes(dekBytes);
      }
      return legacyKey;
    }

    // Empty slot (no decoy): perform equivalent KDF work so timing never leaks decoy presence.
    final dummy = await hashPin(pin, randomBytes(16), iterations: iterations);
    zeroBytes(dummy);
    return null;
  }

  Future<LaineDatabase> _openDbWithKey(VaultKind v, String keyHex) async {
    final file = await fileFor(v);
    await file.parent.create(recursive: true);
    return openEncryptedDatabase(file, keyHex);
  }

  Future<OpenVault> _activateWithKey(VaultKind v, String keyHex) async {
    final db = await _openDbWithKey(v, keyHex);
    // Forces the open, the cipher check and key verification now rather than on first use.
    await db.customSelect('SELECT 1').get();
    _realDekHex = v == VaultKind.real ? keyHex : null;
    return _open = OpenVault(v, db);
  }

  Future<void> _deleteFile(String name) async {
    final dir = await _directory();
    for (final suffix in ['', '-wal', '-shm', '-journal']) {
      final f = File(p.join(dir.path, '$name$suffix'));
      if (await f.exists()) await f.delete();
    }
  }
}
