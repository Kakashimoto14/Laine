import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'database.dart';
import 'pin_hash.dart';

/// Minimal key-value store for secrets. Production uses the Android Keystore / iOS Keychain
/// through `flutter_secure_storage`; tests use [MemoryKeyStore].
abstract interface class KeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> deleteAll();
}

class SecureKeyStore implements KeyStore {
  SecureKeyStore([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;

  @override
  Future<String?> read(String key) => _s.read(key: key);

  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);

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
  Future<void> deleteAll() async => values.clear();
}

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
/// A 4-digit PIN has only 10,000 values, so without this it could be guessed by hand.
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
///   `laine_decoy.db` with its own random key. A decoy session never touches the real file or
///   its key, so real data is never decrypted or loaded into memory.
/// * Each database key is a random 256-bit value kept in the platform keystore. PINs are stored
///   only as salted PBKDF2-HMAC-SHA256 hashes.
/// * Unlocking hashes the entered PIN against both slots every time, with constant-time
///   comparison, so timing does not reveal whether a decoy exists.
class VaultService {
  VaultService({KeyStore? keyStore, Future<Directory> Function()? directory, this.iterations = pinIterations, DateTime Function()? clock})
      : _clock = clock ?? DateTime.now,
        _keys = keyStore ?? SecureKeyStore(),
        _directory = directory ?? getApplicationSupportDirectory;

  final KeyStore _keys;
  final DateTime Function() _clock;

  /// The same keystore holds app-level settings (see AppPrefs).
  KeyStore get keyStore => _keys;
  final Future<Directory> Function() _directory;
  final int iterations;

  static const String realFile = 'laine_vault.db';
  static const String decoyFile = 'laine_decoy.db';

  static String _k(VaultKind v, String field) => 'laine.${v.name}.$field';

  OpenVault? _open;

  /// The currently unlocked vault, or null while locked.
  OpenVault? get current => _open;

  Future<bool> isSetUp() async => await _keys.read(_k(VaultKind.real, 'hash')) != null;

  Future<bool> hasDecoy() async => await _keys.read(_k(VaultKind.decoy, 'hash')) != null;

  static bool validPin(String pin) => RegExp(r'^\d{4,6}$').hasMatch(pin);

  /// First-time setup: the real PIN plus an optional decoy PIN. Creates both encrypted files.
  Future<OpenVault> setUp({required String realPin, String? decoyPin}) async {
    if (await isSetUp()) throw const PinSetupError('Laine is already set up on this phone.');
    if (!validPin(realPin)) throw const PinSetupError('Use 4 to 6 digits.');
    if (decoyPin != null) {
      if (!validPin(decoyPin)) throw const PinSetupError('Use 4 to 6 digits for the decoy PIN.');
      if (decoyPin == realPin) throw const PinSetupError('The decoy PIN must be different from your PIN.');
    }
    await _createSlot(VaultKind.real, realPin);
    if (decoyPin != null) {
      await _createSlot(VaultKind.decoy, decoyPin);
      // Create and close the decoy file now so both files exist on disk from day one.
      final decoy = await _openDb(VaultKind.decoy);
      await decoy.customSelect('SELECT 1').get();
      await decoy.close();
    }
    return _activate(VaultKind.real);
  }

  /// Adds or replaces the decoy PIN later. Requires the real vault to be unlocked.
  Future<void> setDecoyPin(String decoyPin) async {
    if (_open?.kind != VaultKind.real) throw const PinSetupError('Unlock with your real PIN first.');
    if (!validPin(decoyPin)) throw const PinSetupError('Use 4 to 6 digits.');
    if (await _matches(VaultKind.real, decoyPin)) {
      throw const PinSetupError('The decoy PIN must be different from your PIN.');
    }
    await _deleteFile(decoyFile);
    await _createSlot(VaultKind.decoy, decoyPin);
  }

  static const _failsKey = 'pin.fails';
  static const _untilKey = 'pin.lockedUntil';

  /// Time left before another PIN may be tried (zero when not throttled). Stored in the
  /// keystore so closing the app does not reset it, and capped so a clock change cannot
  /// lock her out for longer than the current step.
  Future<Duration> lockoutRemaining() async {
    final fails = int.tryParse(await _keys.read(_failsKey) ?? '') ?? 0;
    final until = int.tryParse(await _keys.read(_untilKey) ?? '');
    if (until == null) return Duration.zero;
    final left = Duration(milliseconds: until - _clock().millisecondsSinceEpoch);
    if (left <= Duration.zero) return Duration.zero;
    final cap = pinLockoutFor(fails);
    return left > cap ? cap : left;
  }

  Future<void> _resetFails() async {
    await _keys.write(_failsKey, '0');
    await _keys.write(_untilKey, '0');
  }

  /// Returns the vault this PIN opens, or null for a wrong PIN. Throws [PinLockedOut] while
  /// throttled. Both slots count toward the same limit, so throttling never reveals a decoy.
  Future<OpenVault?> unlock(String pin) async {
    final wait = await lockoutRemaining();
    if (wait > Duration.zero) throw PinLockedOut(wait);
    final real = await _matches(VaultKind.real, pin);
    final decoy = await _matches(VaultKind.decoy, pin);
    if (!real && !decoy) {
      final fails = (int.tryParse(await _keys.read(_failsKey) ?? '') ?? 0) + 1;
      await _keys.write(_failsKey, '$fails');
      final lock = pinLockoutFor(fails);
      await _keys.write(_untilKey, '${_clock().add(lock).millisecondsSinceEpoch}');
      return null;
    }
    await _resetFails();
    await lock();
    return _activate(real ? VaultKind.real : VaultKind.decoy);
  }

  /// The real vault's database key, only while the real vault is open (for biometric enrolment).
  Future<String?> realDbKeyWhileOpen() async =>
      _open?.kind == VaultKind.real ? _keys.read(_k(VaultKind.real, 'dbkey')) : null;

  /// Opens the real vault with a key unwrapped by a successful biometric check. The key must
  /// match the stored real-vault key exactly; it can never open the decoy.
  Future<OpenVault?> unlockWithRealKey(String keyHex) async {
    final stored = await _keys.read(_k(VaultKind.real, 'dbkey'));
    if (stored == null || !constantTimeEquals(keyHex.codeUnits, stored.codeUnits)) return null;
    await _resetFails();
    await lock();
    return _activate(VaultKind.real);
  }

  /// Closes the open database. Called when the app goes to the background.
  Future<void> lock() async {
    final o = _open;
    _open = null;
    await o?.db.close();
  }

  /// "Delete everything": closes and deletes both databases (with WAL/SHM/journal files)
  /// and clears every key and PIN hash from secure storage. Irreversible.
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

  Future<void> _createSlot(VaultKind v, String pin) async {
    final salt = randomBytes(16);
    final hash = await hashPin(pin, salt, iterations: iterations);
    await _keys.write(_k(v, 'salt'), toHex(salt));
    await _keys.write(_k(v, 'hash'), toHex(hash));
    await _keys.write(_k(v, 'dbkey'), toHex(randomBytes(32)));
  }

  Future<bool> _matches(VaultKind v, String pin) async {
    final saltHex = await _keys.read(_k(v, 'salt'));
    final hashHex = await _keys.read(_k(v, 'hash'));
    // Hash against a throwaway salt when a slot is empty so both paths cost the same.
    final salt = saltHex != null ? fromHex(saltHex) : randomBytes(16);
    final got = await hashPin(pin, salt, iterations: iterations);
    if (hashHex == null) return false;
    return constantTimeEquals(got, fromHex(hashHex));
  }

  Future<LaineDatabase> _openDb(VaultKind v) async {
    final key = await _keys.read(_k(v, 'dbkey'));
    if (key == null) throw StateError('Missing database key for ${v.name} vault.');
    final file = await fileFor(v);
    await file.parent.create(recursive: true);
    return openEncryptedDatabase(file, key);
  }

  Future<OpenVault> _activate(VaultKind v) async {
    final db = await _openDb(v);
    // Forces the open, the cipher check and key verification now rather than on first use.
    await db.customSelect('SELECT 1').get();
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
