/// Zero-knowledge crypto for Partner Mode. The relay only ever stores:
///  - a pairing: HMAC-SHA256 of the 128-bit invite secret (lookup) and a handshake sealed with
///    an HKDF-SHA256 key derived from that secret, deleted on claim or after 10 minutes;
///  - a room: a random UUID, one AES-256-GCM ciphertext and nonce (carrying a monotonic sequence
///    number inside the authenticated payload), and SHA-256 of the write token.
/// Cycle dates, symptoms, moods and names never leave the phone in plaintext.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

import '../backup/backup_codec.dart' show aesGcm;
import '../data/pin_hash.dart';

/// 128-bit invite secret encoded as 26 Crockford Base32 characters.
const int pairingSecretBytes = 16;
const int pairingCodeLength = 26;
const Duration pairingLifetime = Duration(minutes: 10);

const String _crockford = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

class PartnerCryptoException implements Exception {
  const PartnerCryptoException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Encodes 16 bytes (128 bits) to 26 Crockford Base32 characters.
String _encodeCrockford128(Uint8List bytes) {
  if (bytes.length != pairingSecretBytes) {
    throw ArgumentError('Expected $pairingSecretBytes bytes');
  }
  final out = StringBuffer();
  var buffer = 0;
  var bits = 0;
  for (final b in bytes) {
    buffer = (buffer << 8) | b;
    bits += 8;
    while (bits >= 5) {
      bits -= 5;
      out.write(_crockford[(buffer >> bits) & 0x1f]);
    }
  }
  if (bits > 0) {
    out.write(_crockford[(buffer << (5 - bits)) & 0x1f]);
  }
  return out.toString();
}

/// Decodes a canonical 26-char Crockford Base32 string back to 16 bytes (128 bits).
Uint8List? _decodeCrockford128(String canonical) {
  if (canonical.length != pairingCodeLength) return null;
  final out = Uint8List(pairingSecretBytes);
  var outIdx = 0;
  var buffer = 0;
  var bits = 0;
  for (var i = 0; i < canonical.length; i++) {
    final v = _crockford.indexOf(canonical[i]);
    if (v < 0) return null;
    buffer = (buffer << 5) | v;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      if (outIdx < pairingSecretBytes) {
        out[outIdx++] = (buffer >> bits) & 0xff;
      }
    }
  }
  // 26 * 5 = 130 bits; trailing 2 padding bits must be zero.
  if (outIdx != pairingSecretBytes || (buffer & ((1 << bits) - 1)) != 0) return null;
  return out;
}

/// A fresh, uniformly random 128-bit pairing secret as 26 Crockford Base32 characters.
String newPairingCode([Random? random]) {
  final Uint8List b;
  if (random == null) {
    b = randomBytes(pairingSecretBytes);
  } else {
    b = Uint8List.fromList([for (var i = 0; i < pairingSecretBytes; i++) random.nextInt(256)]);
  }
  try {
    return _encodeCrockford128(b);
  } finally {
    zeroBytes(b);
  }
}

/// Formats a 26-char invite code as `XXXX-XXXX-XXXX-XXXX-XXXX-XXXX-XX`.
String formatPairingCode(String code) {
  final c = normalizePairingCode(code) ?? code;
  if (c.length != pairingCodeLength) return code;
  final parts = <String>[];
  for (var i = 0; i < c.length; i += 4) {
    parts.add(c.substring(i, min(i + 4, c.length)));
  }
  return parts.join('-');
}

/// Normalizes a pasted/typed Crockford Base32 invite code, or returns null if invalid.
/// Tolerates spaces, hyphens, lowercase, and lookalikes (I/L → 1, O → 0).
String? normalizePairingCode(String input) {
  final cleaned = input
      .toUpperCase()
      .replaceAll(RegExp(r'[\s\-_]'), '')
      .replaceAll('I', '1')
      .replaceAll('L', '1')
      .replaceAll('O', '0');
  if (cleaned.length != pairingCodeLength) return null;
  final decoded = _decodeCrockford128(cleaned);
  if (decoded == null) return null;
  zeroBytes(decoded);
  return cleaned;
}

Uint8List _secretBytesOrThrow(String code) {
  final canonical = normalizePairingCode(code);
  if (canonical == null) throw const PartnerCryptoException('That invite code is not valid.');
  final bytes = _decodeCrockford128(canonical);
  if (bytes == null) throw const PartnerCryptoException('That invite code is not valid.');
  return bytes;
}

/// Keyed HMAC-SHA256 lookup token for the relay. The invite secret itself is never sent.
String pairingLookup(String code) {
  final secret = _secretBytesOrThrow(code);
  try {
    final mac = crypto.Hmac(crypto.sha256, secret).convert(utf8.encode('laine-pair-lookup-v2'));
    return mac.toString();
  } finally {
    zeroBytes(secret);
  }
}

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

/// HKDF-SHA256 (RFC 5869) single-block expand to 32 bytes.
Uint8List _hkdfSha256(Uint8List ikm, Uint8List salt, String info) {
  final prk = Uint8List.fromList(crypto.Hmac(crypto.sha256, salt).convert(ikm).bytes);
  try {
    final infoBytes = utf8.encode(info);
    final input = Uint8List(infoBytes.length + 1)
      ..setRange(0, infoBytes.length, infoBytes)
      ..[infoBytes.length] = 0x01;
    return Uint8List.fromList(crypto.Hmac(crypto.sha256, prk).convert(input).bytes);
  } finally {
    zeroBytes(prk);
  }
}

/// Seals the handshake (room id and room key) under the 128-bit invite secret.
/// Binds the full envelope header into AES-256-GCM AAD so header tampering fails authentication.
String sealHandshake(PartnerRoom room, String code) {
  final secret = _secretBytesOrThrow(code);
  final salt = randomBytes(16);
  final nonce = randomBytes(12);
  final key = _hkdfSha256(secret, salt, 'laine-pair-key-v2');
  final meta = <String, Object?>{
    'v': 2,
    'kdf': 'hkdf-sha256',
    'salt': toHex(salt),
    'nonce': toHex(nonce),
  };
  final aad = _aad(jsonEncode(meta));
  final body = Uint8List.fromList(utf8.encode(jsonEncode({'v': 2, 'roomId': room.roomId, 'roomKey': room.roomKeyHex})));
  try {
    final ct = aesGcm(true, key, nonce, aad, body);
    return base64Encode(utf8.encode(jsonEncode({...meta, 'ct': base64Encode(ct)})));
  } finally {
    zeroBytes(secret);
    zeroBytes(key);
    zeroBytes(body);
  }
}

/// Opens a v2 handshake with the 128-bit invite code. Throws [PartnerCryptoException] on a
/// wrong code, header tamper, or damaged blob.
PartnerRoom openHandshake(String blob, String code) {
  final secret = _secretBytesOrThrow(code);
  Uint8List? key;
  Uint8List? pt;
  try {
    final m = jsonDecode(utf8.decode(base64Decode(blob))) as Map<String, dynamic>;
    final v = m['v'];
    if (v is! int || v < 2) {
      throw const PartnerCryptoException('This invite is from an older version of Laine. Ask her to update and share a new code.');
    }
    if (v > 2) {
      throw const PartnerCryptoException('This invite is from a newer version of Laine. Please update first.');
    }
    if (m['kdf'] != 'hkdf-sha256') throw const PartnerCryptoException('This invite is damaged.');
    final saltHex = m['salt'] as String;
    final nonceHex = m['nonce'] as String;
    final salt = fromHex(saltHex);
    final nonce = fromHex(nonceHex);
    final ct = base64Decode(m['ct'] as String);
    if (salt.length != 16 || nonce.length != 12 || ct.length < 16) {
      throw const PartnerCryptoException('This invite is damaged.');
    }
    final aad = _aad(jsonEncode({
      'v': 2,
      'kdf': 'hkdf-sha256',
      'salt': saltHex,
      'nonce': nonceHex,
    }));
    key = _hkdfSha256(secret, salt, 'laine-pair-key-v2');
    pt = aesGcm(false, key, nonce, aad, ct);
    final j = jsonDecode(utf8.decode(pt)) as Map<String, dynamic>;
    final room = PartnerRoom(roomId: j['roomId'] as String, roomKeyHex: j['roomKey'] as String);
    if (fromHex(room.roomKeyHex).length != 32) throw const PartnerCryptoException('This invite is damaged.');
    return room;
  } on PartnerCryptoException {
    rethrow;
  } catch (_) {
    throw const PartnerCryptoException('That invite code did not match. Check it and try again.');
  } finally {
    zeroBytes(secret);
    if (key != null) zeroBytes(key);
    if (pt != null) zeroBytes(pt);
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
/// so a blob cannot be replayed into a different room. When [seq] is given, it is embedded in
/// the GCM-authenticated payload so the partner can detect server rollback attacks.
SealedBlob sealRoom(Map<String, Object?> payload, PartnerRoom room, {int? seq}) {
  final nonce = randomBytes(12);
  final key = fromHex(room.roomKeyHex);
  final data = seq == null ? payload : <String, Object?>{...payload, 'seq': seq};
  final plain = Uint8List.fromList(utf8.encode(jsonEncode(data)));
  try {
    final ct = aesGcm(true, key, nonce, _aad('laine-room-v1:${room.roomId}'), plain);
    return SealedBlob(base64Encode(ct), base64Encode(nonce));
  } finally {
    zeroBytes(key);
    zeroBytes(plain);
  }
}

/// Decrypts a room update. Throws [PartnerCryptoException] on a wrong key or any change.
Map<String, Object?> openRoom(SealedBlob blob, PartnerRoom room) {
  final key = fromHex(room.roomKeyHex);
  Uint8List? pt;
  try {
    final nonce = base64Decode(blob.nonce);
    final ct = base64Decode(blob.ciphertext);
    if (nonce.length != 12 || ct.length < 16) {
      throw const PartnerCryptoException('This update could not be opened. Ask her to share again.');
    }
    pt = aesGcm(false, key, nonce, _aad('laine-room-v1:${room.roomId}'), ct);
    return (jsonDecode(utf8.decode(pt)) as Map).cast<String, Object?>();
  } on PartnerCryptoException {
    rethrow;
  } catch (_) {
    throw const PartnerCryptoException('This update could not be opened. Ask her to share again.');
  } finally {
    zeroBytes(key);
    if (pt != null) zeroBytes(pt);
  }
}
