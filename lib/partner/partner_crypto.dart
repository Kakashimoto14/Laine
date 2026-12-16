/// Zero-knowledge crypto for Partner Mode. The relay only ever stores:
///  - a pairing: SHA-256 of the 6-digit code (lookup) and a handshake sealed with a key derived
///    from the code (PBKDF2-HMAC-SHA256), deleted on claim, after 10 minutes, or after 5 failed
///    claims;
///  - a room: a random UUID, one AES-256-GCM ciphertext and nonce, and SHA-256 of the write token.
/// Cycle dates, symptoms, moods and names never leave the phone in plaintext.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../backup/backup_codec.dart' show aesGcm;
import '../data/pin_hash.dart';

const int pairingCodeLength = 6;
const Duration pairingLifetime = Duration(minutes: 10);
const int pairingKdfIterations = 150000;

class PartnerCryptoException implements Exception {
  const PartnerCryptoException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A fresh, uniformly random 6-digit pairing code ("482915").
String newPairingCode([Random? random]) {
  final r = random ?? Random.secure();
  return List.generate(pairingCodeLength, (_) => r.nextInt(10)).join();
}

/// "482 915" for display.
String formatPairingCode(String code) => code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code;

/// Digits only, or null if it is not a 6-digit code.
String? normalizePairingCode(String input) {
  final d = input.replaceAll(RegExp(r'\D'), '');
  return d.length == pairingCodeLength ? d : null;
}

/// What the relay looks a pairing up by. The code itself is never sent.
String pairingLookup(String code) => crypto.sha256.convert(utf8.encode('laine-pair-lookup-v1:$code')).toString();

/// SHA-256 of the write token, the only form of it the relay stores.
String writeTokenHash(String tokenHex) => crypto.sha256.convert(fromHex(tokenHex)).toString();

/// A random RFC 4122 v4 UUID.
String newRoomId([Random? random]) {
  final Uint8List b;
  if (random == null) {
    b = randomBytes(16);
  } else {
    b = Uint8List.fromList([for (var i = 0; i < 16; i++) random.nextInt(256)]);
  }
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = toHex(b);
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// The room secrets on her phone. Only [roomId] and [roomKeyHex] go to the partner;
/// the write token stays with her, so only she can update or erase the room.
class PartnerRoom {
  const PartnerRoom({required this.roomId, required this.roomKeyHex, this.writeTokenHex});
  final String roomId;
  final String roomKeyHex;
  final String? writeTokenHex;

  static PartnerRoom generate() =>
      PartnerRoom(roomId: newRoomId(), roomKeyHex: toHex(randomBytes(32)), writeTokenHex: toHex(randomBytes(32)));

  Map<String, Object?> toJson() => {'roomId': roomId, 'roomKey': roomKeyHex, if (writeTokenHex != null) 'writeToken': writeTokenHex};

  static PartnerRoom fromJson(Map<String, Object?> j) =>
      PartnerRoom(roomId: j['roomId']! as String, roomKeyHex: j['roomKey']! as String, writeTokenHex: j['writeToken'] as String?);
}

Uint8List _aad(String label) => Uint8List.fromList(utf8.encode(label));

/// Seals the handshake (room id and room key) under the 6-digit code. Returns a base64 blob.
String sealHandshake(PartnerRoom room, String code, {int iterations = pairingKdfIterations}) {
  final salt = randomBytes(16);
  final nonce = randomBytes(12);
  final key = pbkdf2Sha256(utf8.encode(code), salt, iterations, 32);
  final body = utf8.encode(jsonEncode({'v': 1, 'roomId': room.roomId, 'roomKey': room.roomKeyHex}));
  final ct = aesGcm(true, key, nonce, _aad('laine-pair-v1'), Uint8List.fromList(body));
  return base64Encode(utf8.encode(jsonEncode({
    'v': 1,
    'kdf': 'pbkdf2-hmac-sha256',
    'iter': iterations,
    'salt': toHex(salt),
    'nonce': toHex(nonce),
    'ct': base64Encode(ct),
  })));
}

/// Opens a handshake with the code the partner typed. Throws [PartnerCryptoException] on a
/// wrong code or a changed blob.
PartnerRoom openHandshake(String blob, String code) {
  try {
    final m = jsonDecode(utf8.decode(base64Decode(blob))) as Map<String, dynamic>;
    if (m['v'] != 1) throw const PartnerCryptoException('This invite is from a newer version of Laine.');
    final iter = m['iter'] as int;
    if (iter < 10000 || iter > 5000000) throw const PartnerCryptoException('This invite is damaged.');
    final key = pbkdf2Sha256(utf8.encode(code), fromHex(m['salt'] as String), iter, 32);
    final pt = aesGcm(false, key, fromHex(m['nonce'] as String), _aad('laine-pair-v1'), base64Decode(m['ct'] as String));
    final j = jsonDecode(utf8.decode(pt)) as Map<String, dynamic>;
    final room = PartnerRoom(roomId: j['roomId'] as String, roomKeyHex: j['roomKey'] as String);
    if (fromHex(room.roomKeyHex).length != 32) throw const PartnerCryptoException('This invite is damaged.');
    return room;
  } on PartnerCryptoException {
    rethrow;
  } catch (_) {
    throw const PartnerCryptoException('That code did not match. Check it and try again.');
  }
}

/// One encrypted room update: what the relay stores.
class SealedBlob {
  const SealedBlob(this.ciphertext, this.nonce);

  /// base64 of ciphertext || 16-byte GCM tag.
  final String ciphertext;

  /// base64 of the 12-byte nonce.
  final String nonce;
}

/// Encrypts the partner payload with the room key. The room id is bound as associated data,
/// so a blob cannot be replayed into a different room.
SealedBlob sealRoom(Map<String, Object?> payload, PartnerRoom room) {
  final nonce = randomBytes(12);
  final ct = aesGcm(true, fromHex(room.roomKeyHex), nonce, _aad('laine-room-v1:${room.roomId}'),
      Uint8List.fromList(utf8.encode(jsonEncode(payload))));
  return SealedBlob(base64Encode(ct), base64Encode(nonce));
}

/// Decrypts a room update. Throws [PartnerCryptoException] on a wrong key or any change.
Map<String, Object?> openRoom(SealedBlob blob, PartnerRoom room) {
  try {
    final pt = aesGcm(false, fromHex(room.roomKeyHex), base64Decode(blob.nonce), _aad('laine-room-v1:${room.roomId}'),
        base64Decode(blob.ciphertext));
    return (jsonDecode(utf8.decode(pt)) as Map).cast<String, Object?>();
  } catch (_) {
    throw const PartnerCryptoException('This update could not be opened. Ask her to share again.');
  }
}
