/// Dart side of the Partner Mode relay. All networking happens in native PartnerRelay.kt; this
/// class only builds the RPC arguments (identifiers, hashes and ciphertext) and reads replies.
library;

import 'dart:convert';

import 'package:flutter/services.dart';

import 'partner_crypto.dart';

enum RelayError { notConfigured, offline, forbidden, blocked, failed }

class RelayException implements Exception {
  const RelayException(this.error, [this.detail]);
  final RelayError error;
  final String? detail;

  String get message => switch (error) {
        RelayError.notConfigured => 'Partner sync is not set up in this build yet.',
        RelayError.offline => "You're offline. Changes will sync when you're connected.",
        RelayError.forbidden => 'The relay refused this request.',
        RelayError.blocked => 'Blocked by Laine’s network allowlist.',
        RelayError.failed => 'Partner sync is not responding. Try again later.',
      };

  @override
  String toString() => message;
}

/// The latest room update the relay holds.
class RoomUpdate {
  const RoomUpdate(this.blob, this.updatedAt);
  final SealedBlob blob;
  final DateTime? updatedAt;
}

abstract interface class PartnerRelayApi {
  Future<bool> configured();
  Future<void> createPairing(String lookup, String sealedHandshake);

  /// The sealed handshake, or null if the code is wrong, used or expired.
  Future<String?> claimPairing(String lookup);
  Future<DateTime?> push(String roomId, String writeTokenHex, SealedBlob blob);

  /// Null when the room no longer exists (she disconnected).
  Future<RoomUpdate?> pull(String roomId);
  Future<bool> revoke(String roomId, String writeTokenHex);
}

class NativePartnerRelay implements PartnerRelayApi {
  const NativePartnerRelay();
  static const MethodChannel _ch = MethodChannel('com.laine.app/partner_relay');

  @override
  Future<bool> configured() async {
    try {
      return await _ch.invokeMethod<bool>('configured') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<Object?> _rpc(String fn, Map<String, Object?> args) async {
    try {
      final text = await _ch.invokeMethod<String>('rpc', {'fn': fn, 'body': jsonEncode(args)});
      if (text == null || text.trim().isEmpty) return null;
      return jsonDecode(text);
    } on PlatformException catch (e) {
      throw RelayException(
        switch (e.code) {
          'not_configured' => RelayError.notConfigured,
          'offline' => RelayError.offline,
          'forbidden' => RelayError.forbidden,
          'blocked' => RelayError.blocked,
          _ => RelayError.failed,
        },
        e.message,
      );
    } on MissingPluginException {
      throw const RelayException(RelayError.notConfigured);
    } on FormatException {
      throw const RelayException(RelayError.failed);
    }
  }

  @override
  Future<void> createPairing(String lookup, String sealedHandshake) =>
      _rpc('create_pairing', {'p_lookup': lookup, 'p_blob': sealedHandshake});

  @override
  Future<String?> claimPairing(String lookup) async {
    final r = await _rpc('claim_pairing', {'p_lookup': lookup});
    return r is String ? r : null;
  }

  @override
  Future<DateTime?> push(String roomId, String writeTokenHex, SealedBlob blob) async {
    final r = await _rpc('push_partner_blob', {
      'p_room': roomId,
      'p_token': writeTokenHex,
      'p_ciphertext': blob.ciphertext,
      'p_nonce': blob.nonce,
    });
    return r is String ? DateTime.tryParse(r) : null;
  }

  @override
  Future<RoomUpdate?> pull(String roomId) async {
    final r = await _rpc('pull_partner_blob', {'p_room': roomId});
    final row = r is List && r.isNotEmpty ? r.first : (r is Map ? r : null);
    if (row is! Map) return null;
    final ct = row['ciphertext'], nonce = row['nonce'];
    if (ct is! String || nonce is! String) return null;
    return RoomUpdate(SealedBlob(ct, nonce), DateTime.tryParse('${row['updated_at']}'));
  }

  @override
  Future<bool> revoke(String roomId, String writeTokenHex) async =>
      await _rpc('revoke_partner_room', {'p_room': roomId, 'p_token': writeTokenHex}) == true;
}

/// An in-memory relay with the same rules as supabase/partner_relay.sql. Used by tests and by
/// "Preview Partner View".
class MemoryPartnerRelay implements PartnerRelayApi {
  final Map<String, (String, DateTime)> pairings = {};
  final Map<String, (SealedBlob, String, DateTime, DateTime)> rooms = {};
  DateTime Function() now = DateTime.now;
  static const Duration roomLifetime = Duration(days: 30);

  @override
  Future<bool> configured() async => true;

  @override
  Future<void> createPairing(String lookup, String sealedHandshake) async {
    pairings.removeWhere((_, v) => v.$2.isBefore(now()));
    pairings.putIfAbsent(lookup, () => (sealedHandshake, now().add(pairingLifetime)));
  }

  @override
  Future<String?> claimPairing(String lookup) async {
    pairings.removeWhere((_, v) => v.$2.isBefore(now()));
    final hit = pairings.remove(lookup);
    return hit?.$1;
  }

  @override
  Future<DateTime?> push(String roomId, String writeTokenHex, SealedBlob blob) async {
    final t = now();
    rooms.removeWhere((_, v) => v.$4.isBefore(t));
    final hash = writeTokenHash(writeTokenHex);
    final existing = rooms[roomId];
    if (existing != null && existing.$2 != hash) throw const RelayException(RelayError.forbidden);
    rooms[roomId] = (blob, hash, t, t.add(roomLifetime));
    return t;
  }

  @override
  Future<RoomUpdate?> pull(String roomId) async {
    final t = now();
    final r = rooms[roomId];
    if (r == null || r.$4.isBefore(t)) return null;
    return RoomUpdate(r.$1, r.$3);
  }

  @override
  Future<bool> revoke(String roomId, String writeTokenHex) async {
    final r = rooms[roomId];
    if (r == null || r.$2 != writeTokenHash(writeTokenHex)) return false;
    rooms.remove(roomId);
    return true;
  }
}
