/// Encrypted ".laine" backups protected by a 12-word recovery phrase. Pure Dart, offline.
///
/// File layout (all integers big-endian):
///   magic "LAINEBK1" (8 bytes) | header length (4 bytes) | header JSON (UTF-8) | ciphertext+tag
/// The header records the format version, KDF (PBKDF2-HMAC-SHA256, 210,000 iterations by
/// default), salt, cipher (AES-256-GCM) and nonce. The magic, length and header are bound to the
/// ciphertext as AEAD associated data, so any change to the file makes decryption fail.
library;

import 'dart:convert';
import 'dart:io' show ZLibDecoder, gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/gcm.dart';

import '../data/pin_hash.dart' show pbkdf2Sha256, toHex, fromHex, zeroBytes;

const String backupMagic = 'LAINEBK1';
const int backupFormatVersion = 1;
const int backupKdfIterations = 210000;
const int maxBackupKdfIterations = 1000000;
const int maxBackupPlainBytes = 25 * 1024 * 1024;
const String backupWordlistAsset = 'assets/backup/bip39_english.txt';

enum BackupFailure { invalidPhrase, notABackup, unsupportedVersion, wrongPhraseOrDamaged, unreadable }

class BackupException implements Exception {
  const BackupException(this.failure);
  final BackupFailure failure;

  String get message => switch (failure) {
        BackupFailure.invalidPhrase => 'Those words are not a valid recovery phrase. Check each word and their order.',
        BackupFailure.notABackup => 'That file is not a Laine backup.',
        BackupFailure.unsupportedVersion => 'This backup was made by a newer version of Laine. Update the app first.',
        BackupFailure.wrongPhraseOrDamaged =>
          "That phrase doesn't open this backup, or the file was changed. Nothing on this phone was touched.",
        BackupFailure.unreadable => 'The backup could not be read. Nothing on this phone was touched.',
      };

  @override
  String toString() => message;
}

List<String> parseWordlist(String text) =>
    text.split('\n').map((w) => w.trim()).where((w) => w.isNotEmpty).toList(growable: false);

/// Splits user input into lowercase words (any spacing, commas or line breaks).
List<String> normalizePhrase(String input) =>
    input.toLowerCase().split(RegExp(r'[\s,]+')).where((w) => w.isNotEmpty).toList();

/// 12 words: 128 bits of secure randomness plus a 4-bit SHA-256 checksum (BIP-39 style).
List<String> generatePhrase(List<String> wordlist, {Random? random}) {
  assert(wordlist.length == 2048);
  final rng = random ?? Random.secure();
  final entropy = Uint8List.fromList(List<int>.generate(16, (_) => rng.nextInt(256)));
  return phraseFromEntropy(entropy, wordlist);
}

List<String> phraseFromEntropy(Uint8List entropy, List<String> wordlist) {
  final check = sha256.convert(entropy).bytes[0] >> 4;
  var bits = BigInt.zero;
  for (final b in entropy) {
    bits = (bits << 8) | BigInt.from(b);
  }
  bits = (bits << 4) | BigInt.from(check);
  final words = <String>[];
  for (var i = 11; i >= 0; i--) {
    words.add(wordlist[((bits >> (11 * i)) & BigInt.from(0x7FF)).toInt()]);
  }
  return words;
}

/// Returns true when [phrase] is 12 known words with a valid checksum.
bool isValidPhrase(List<String> phrase, List<String> wordlist) {
  if (phrase.length != 12) return false;
  final index = {for (var i = 0; i < wordlist.length; i++) wordlist[i]: i};
  var bits = BigInt.zero;
  for (final w in phrase) {
    final i = index[w];
    if (i == null) return false;
    bits = (bits << 11) | BigInt.from(i);
  }
  final check = (bits & BigInt.from(0xF)).toInt();
  final ent = bits >> 4;
  final entropy = Uint8List(16);
  for (var i = 0; i < 16; i++) {
    entropy[15 - i] = ((ent >> (8 * i)) & BigInt.from(0xFF)).toInt();
  }
  return sha256.convert(entropy).bytes[0] >> 4 == check;
}

Uint8List _key(List<String> phrase, Uint8List salt, int iterations) =>
    pbkdf2Sha256(utf8.encode(phrase.join(' ')), salt, iterations, 32);

/// AES-256-GCM with a 128-bit tag appended to the ciphertext (pointycastle).
Uint8List aesGcm(bool encrypt, Uint8List key, Uint8List nonce, Uint8List aad, Uint8List data) {
  final c = GCMBlockCipher(AESEngine())..init(encrypt, AEADParameters(KeyParameter(key), 128, nonce, aad));
  return c.process(data);
}

Uint8List _random(int n) {
  final r = Random.secure();
  return Uint8List.fromList(List<int>.generate(n, (_) => r.nextInt(256)));
}

/// Encrypts [snapshot] under [phrase]. Run it off the UI thread (the KDF is deliberately slow).
Uint8List encryptBackup(
  Map<String, Object?> snapshot,
  List<String> phrase, {
  int iterations = backupKdfIterations,
  DateTime? created,
}) {
  final salt = _random(16);
  final nonce = _random(12);
  final header = utf8.encode(jsonEncode({
    'format': 'laine-backup',
    'version': backupFormatVersion,
    'kdf': 'pbkdf2-hmac-sha256',
    'iterations': iterations,
    'salt': toHex(salt),
    'cipher': 'aes-256-gcm',
    'nonce': toHex(nonce),
    'created': (created ?? DateTime.now().toUtc()).toIso8601String().substring(0, 10),
  }));
  final prefix = BytesBuilder()
    ..add(ascii.encode(backupMagic))
    ..add((ByteData(4)..setUint32(0, header.length)).buffer.asUint8List())
    ..add(header);
  final aad = prefix.toBytes();
  final plain = Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(snapshot))));
  final key = _key(phrase, salt, iterations);
  try {
    final sealed = aesGcm(true, key, nonce, aad, plain);
    return (BytesBuilder()
          ..add(aad)
          ..add(sealed))
        .toBytes();
  } finally {
    zeroBytes(key);
    zeroBytes(plain);
  }
}

Uint8List _gunzipBounded(Uint8List compressed, int maxBytes) {
  final out = BytesBuilder(copy: false);
  final decoder = ZLibDecoder(gzip: true);
  // Decode in chunks via startChunkedConversion so a crafted gzip bomb aborts immediately.
  var total = 0;
  final converter = decoder.startChunkedConversion(
    ChunkedConversionSink<List<int>>.withCallback((chunks) {
      for (final c in chunks) {
        total += c.length;
        if (total > maxBytes) throw const BackupException(BackupFailure.unreadable);
        out.add(c);
      }
    }),
  );
  // Feed small 16 KB slices so inflation checks happen progressively.
  const step = 16 * 1024;
  for (var offset = 0; offset < compressed.length; offset += step) {
    final end = offset + step > compressed.length ? compressed.length : offset + step;
    converter.add(Uint8List.sublistView(compressed, offset, end));
    if (total > maxBytes) throw const BackupException(BackupFailure.unreadable);
  }
  converter.close();
  return out.takeBytes();
}

/// Decrypts a backup. Throws [BackupException]; never returns partial data.
Map<String, Object?> decryptBackup(Uint8List file, List<String> phrase) {
  if (file.length < 12 || ascii.decode(file.sublist(0, 8), allowInvalid: true) != backupMagic) {
    throw const BackupException(BackupFailure.notABackup);
  }
  final headerLen = ByteData.sublistView(file, 8, 12).getUint32(0);
  if (headerLen <= 0 || headerLen > 4096 || 12 + headerLen + 16 > file.length) {
    throw const BackupException(BackupFailure.notABackup);
  }
  final Map<String, dynamic> header;
  try {
    header = jsonDecode(utf8.decode(file.sublist(12, 12 + headerLen))) as Map<String, dynamic>;
  } catch (_) {
    throw const BackupException(BackupFailure.notABackup);
  }
  if (header['format'] != 'laine-backup') throw const BackupException(BackupFailure.notABackup);
  final version = (header['version'] as num?)?.toInt();
  if (version == null || version < 1) throw const BackupException(BackupFailure.notABackup);
  if (version > backupFormatVersion) {
    throw const BackupException(BackupFailure.unsupportedVersion);
  }
  if (header['kdf'] != 'pbkdf2-hmac-sha256' || header['cipher'] != 'aes-256-gcm') {
    throw const BackupException(BackupFailure.unsupportedVersion);
  }
  final int iterations;
  final Uint8List salt;
  final Uint8List nonce;
  try {
    iterations = (header['iterations'] as num).toInt();
    salt = fromHex(header['salt'] as String);
    nonce = fromHex(header['nonce'] as String);
  } catch (_) {
    throw const BackupException(BackupFailure.notABackup);
  }
  if (iterations < 1000 || iterations > maxBackupKdfIterations || salt.length != 16 || nonce.length != 12) {
    throw const BackupException(BackupFailure.notABackup);
  }
  final aad = Uint8List.fromList(Uint8List.sublistView(file, 0, 12 + headerLen));
  final sealed = Uint8List.fromList(Uint8List.sublistView(file, 12 + headerLen));
  final key = _key(phrase, salt, iterations);
  final Uint8List plain;
  try {
    plain = aesGcm(false, key, nonce, aad, sealed);
  } on InvalidCipherTextException {
    throw const BackupException(BackupFailure.wrongPhraseOrDamaged);
  } on ArgumentError {
    throw const BackupException(BackupFailure.wrongPhraseOrDamaged);
  } finally {
    zeroBytes(key);
  }
  try {
    final inflated = _gunzipBounded(plain, maxBackupPlainBytes);
    final m = jsonDecode(utf8.decode(inflated)) as Map<String, dynamic>;
    return m.cast<String, Object?>();
  } on BackupException {
    rethrow;
  } catch (_) {
    throw const BackupException(BackupFailure.unreadable);
  } finally {
    zeroBytes(plain);
  }
}

/// Reads the header of a backup without the phrase (for showing its date).
Map<String, Object?>? backupHeader(Uint8List file) {
  try {
    if (ascii.decode(file.sublist(0, 8), allowInvalid: true) != backupMagic) return null;
    final len = ByteData.sublistView(file, 8, 12).getUint32(0);
    if (len <= 0 || len > 4096 || 12 + len > file.length) return null;
    return (jsonDecode(utf8.decode(file.sublist(12, 12 + len))) as Map<String, dynamic>).cast<String, Object?>();
  } catch (_) {
    return null;
  }
}
