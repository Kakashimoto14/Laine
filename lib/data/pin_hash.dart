import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// PBKDF2 iterations for PIN hashes. A 4–6 digit PIN has little entropy, so the real protection
/// is the hardware-backed keystore; the work factor slows offline guessing if a hash ever leaks.
const int pinIterations = 100000;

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

/// Hashes a PIN off the UI thread.
Future<Uint8List> hashPin(String pin, Uint8List salt, {int iterations = pinIterations}) {
  final password = Uint8List.fromList(pin.codeUnits);
  return Isolate.run(() => pbkdf2Sha256(password, salt, iterations, 32));
}

final Random _secure = Random.secure();

Uint8List randomBytes(int n) => Uint8List.fromList(List<int>.generate(n, (_) => _secure.nextInt(256)));

String toHex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List fromHex(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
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
