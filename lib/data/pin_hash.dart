import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/gcm.dart';

/// Legacy PBKDF2 iterations for v0.7.1 PIN hashes (kept for migration and tests).
const int pinIterations = 100000;

/// PBKDF2 iterations for PIN-derived KEK wrapping of the 256-bit vault DEK (v0.7.2+).
/// Chosen for strong offline stretching while keeping unlock responsive on mid-range ARM64 phones.
const int pinDekIterations = 310000;

/// PBKDF2 with HMAC-SHA256 (RFC 8018). Verified against the standard test vectors in
/// `test/pin_hash_test.dart`.
Uint8List pbkdf2Sha256(List<int> password, List<int> salt, int iterations, int length) {
  final hmac = Hmac(sha256, password);
  final out = BytesBuilder(copy: false);
  var block = 1;
  while (out.length < length) {
    final s = Uint8List(salt.length + 4)..setAll(0, salt);
    s[salt.length] = (block >> 24) & 0xff;
    s[salt.length + 1] = (block >> 16) & 0xff;
    s[salt.length + 2] = (block >> 8) & 0xff;
    s[salt.length + 3] = block & 0xff;
    var u = hmac.convert(s).bytes;
    final t = Uint8List.fromList(u);
    for (var i = 1; i < iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < t.length; j++) {
        t[j] ^= u[j];
      }
    }
    out.add(t);
    block++;
  }
  return Uint8List.sublistView(out.takeBytes(), 0, length);
}

/// Overwrites sensitive byte buffers in place before releasing references.
void zeroBytes(Uint8List bytes) => bytes.fillRange(0, bytes.length, 0);

/// Hashes a PIN off the UI thread.
Future<Uint8List> hashPin(String pin, Uint8List salt, {int iterations = pinIterations}) {
  final password = Uint8List.fromList(pin.codeUnits);
  return Isolate.run(() {
    try {
      return pbkdf2Sha256(password, salt, iterations, 32);
    } finally {
      zeroBytes(password);
    }
  });
}

/// Wraps a 32-byte database encryption key ([dek]) under a key derived from [pin]
/// (PBKDF2-HMAC-SHA256 + AES-256-GCM). The JSON envelope binds version, KDF, iterations,
/// salt, nonce and [aad] into the GCM associated data so tampering fails authentication.
Future<String> wrapDek(Uint8List dek, String pin, String aad, {int iterations = pinDekIterations}) {
  if (dek.length != 32) throw ArgumentError('DEK must be 32 bytes.');
  final dekCopy = Uint8List.fromList(dek);
  final password = Uint8List.fromList(pin.codeUnits);
  final salt = randomBytes(16);
  final nonce = randomBytes(12);
  return Isolate.run(() {
    final kek = pbkdf2Sha256(password, salt, iterations, 32);
    try {
      final meta = jsonEncode({
        'v': 2,
        'kdf': 'pbkdf2-hmac-sha256',
        'iter': iterations,
        'salt': toHex(salt),
        'nonce': toHex(nonce),
      });
      final fullAad = Uint8List.fromList(utf8.encode('$aad|$meta'));
      final cipher = GCMBlockCipher(AESEngine())..init(true, AEADParameters(KeyParameter(kek), 128, nonce, fullAad));
      final ct = cipher.process(dekCopy);
      return jsonEncode({
        'v': 2,
        'kdf': 'pbkdf2-hmac-sha256',
        'iter': iterations,
        'salt': toHex(salt),
        'nonce': toHex(nonce),
        'ct': base64Encode(ct),
      });
    } finally {
      zeroBytes(kek);
      zeroBytes(password);
      zeroBytes(dekCopy);
    }
  });
}

/// Attempts to unwrap a 32-byte database encryption key from [blobJson] using [pin].
/// Returns null if the PIN is wrong or the blob is tampered/malformed.
Future<Uint8List?> unwrapDek(String blobJson, String pin, String aad) {
  final password = Uint8List.fromList(pin.codeUnits);
  return Isolate.run(() {
    try {
      final m = jsonDecode(blobJson) as Map<String, dynamic>;
      if (m['v'] != 2 || m['kdf'] != 'pbkdf2-hmac-sha256') return null;
      final iter = (m['iter'] as num?)?.toInt() ?? 0;
      if (iter < 1000 || iter > 2000000) return null;
      final saltHex = m['salt'] as String?;
      final nonceHex = m['nonce'] as String?;
      final ctB64 = m['ct'] as String?;
      if (saltHex == null || nonceHex == null || ctB64 == null) return null;
      final salt = fromHex(saltHex);
      final nonce = fromHex(nonceHex);
      final ct = base64Decode(ctB64);
      if (salt.length != 16 || nonce.length != 12 || ct.length != 48) return null;
      final meta = jsonEncode({
        'v': 2,
        'kdf': 'pbkdf2-hmac-sha256',
        'iter': iter,
        'salt': saltHex,
        'nonce': nonceHex,
      });
      final fullAad = Uint8List.fromList(utf8.encode('$aad|$meta'));
      final kek = pbkdf2Sha256(password, salt, iter, 32);
      try {
        final cipher = GCMBlockCipher(AESEngine())..init(false, AEADParameters(KeyParameter(kek), 128, nonce, fullAad));
        final dek = cipher.process(ct);
        return dek.length == 32 ? dek : null;
      } on InvalidCipherTextException {
        return null;
      } finally {
        zeroBytes(kek);
      }
    } catch (_) {
      return null;
    } finally {
      zeroBytes(password);
    }
  });
}

final Random _secure = Random.secure();

Uint8List randomBytes(int n) => Uint8List.fromList(List<int>.generate(n, (_) => _secure.nextInt(256)));

String toHex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List fromHex(String hex) {
  if (hex.length.isOdd) throw const FormatException('Hex string must have even length.');
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    final chunk = hex.substring(i * 2, i * 2 + 2);
    if (!RegExp(r'^[0-9a-fA-F]{2}$').hasMatch(chunk)) {
      throw FormatException('Invalid hex byte "$chunk".');
    }
    out[i] = int.parse(chunk, radix: 16);
  }
  return out;
}

/// Constant-time comparison, so a wrong PIN takes as long as a right one.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
