import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/pin_hash.dart';

void main() {
  // PBKDF2-HMAC-SHA256 test vectors (RFC 7914 §11 / widely published), password "password", salt "salt", 32 bytes.
  final pw = utf8.encode('password');
  final salt = utf8.encode('salt');

  test('PBKDF2-SHA256, 1 iteration', () {
    expect(toHex(pbkdf2Sha256(pw, salt, 1, 32)), '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b');
  });

  test('PBKDF2-SHA256, 2 iterations', () {
    expect(toHex(pbkdf2Sha256(pw, salt, 2, 32)), 'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43');
  });

  test('PBKDF2-SHA256, 4096 iterations', () {
    expect(toHex(pbkdf2Sha256(pw, salt, 4096, 32)), 'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a');
  });

  test('Output longer than one block', () {
    expect(pbkdf2Sha256(pw, salt, 1, 40), hasLength(40));
    expect(toHex(pbkdf2Sha256(pw, salt, 1, 40)).substring(0, 64), toHex(pbkdf2Sha256(pw, salt, 1, 32)));
  });

  test('Hex round trip and constant-time comparison', () {
    final b = randomBytes(32);
    expect(fromHex(toHex(b)), b);
    expect(constantTimeEquals(b, fromHex(toHex(b))), isTrue);
    expect(constantTimeEquals(b, randomBytes(32)), isFalse);
    expect(constantTimeEquals(b, b.sublist(0, 31)), isFalse);
  });
}
