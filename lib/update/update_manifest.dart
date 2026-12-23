/// In-app update rules, shared with the native AppUpdater (which enforces the same allowlist
/// at the network level). Pure Dart.
library;

import 'dart:convert';

const String updateManifestUrl = 'https://github.com/Kakashimoto14/Laine/releases/latest/download/update-manifest.json';
const String latestApkUrl = 'https://github.com/Kakashimoto14/Laine/releases/latest/download/Laine-arm64-v8a.apk';

/// The only hosts the updater may contact.
const Set<String> allowedUpdateHosts = {'github.com', 'objects.githubusercontent.com', 'release-assets.githubusercontent.com'};

/// HTTPS, default port, no credentials, allowlisted host. Download URLs must also stay inside
/// this repository's releases.
bool isAllowedUpdateUrl(String url, {bool requireRepo = false}) {
  final u = Uri.tryParse(url);
  if (u == null || u.scheme != 'https' || u.userInfo.isNotEmpty || (u.hasPort && u.port != 443)) return false;
  if (!allowedUpdateHosts.contains(u.host.toLowerCase())) return false;
  if (requireRepo && !(u.host == 'github.com' && u.path.startsWith('/Kakashimoto14/Laine/releases/'))) return false;
  return true;
}

final RegExp _sha256 = RegExp(r'^[0-9a-f]{64}$');

class UpdateManifest {
  const UpdateManifest({
    required this.versionName,
    required this.versionCode,
    required this.apkUrl,
    required this.sha256,
    required this.sizeBytes,
    required this.notes,
  });

  final String versionName;
  final int versionCode;
  final String apkUrl;
  final String sha256;
  final int sizeBytes;
  final String notes;

  /// Parses and validates a manifest. Throws [FormatException] for anything unexpected.
  static UpdateManifest parse(String json) {
    final Object? raw;
    try {
      raw = jsonDecode(json);
    } catch (_) {
      throw const FormatException('Manifest is not JSON');
    }
    if (raw is! Map) throw const FormatException('Manifest must be an object');
    final m = raw.cast<String, Object?>();
    String str(String k) {
      final v = m[k];
      if (v is! String || v.isEmpty) throw FormatException('Missing $k');
      return v;
    }

    int integer(String k) {
      final v = m[k];
      if (v is! int || v <= 0) throw FormatException('Missing $k');
      return v;
    }

    final sha = str('sha256').toLowerCase();
    if (!_sha256.hasMatch(sha)) throw const FormatException('Bad sha256');
    final url = str('apkUrl');
    if (!isAllowedUpdateUrl(url, requireRepo: true)) throw const FormatException('apkUrl not allowed');
    final notes = m['notes'];
    return UpdateManifest(
      versionName: str('versionName'),
      versionCode: integer('versionCode'),
      apkUrl: url,
      sha256: sha,
      sizeBytes: integer('sizeBytes'),
      notes: notes is String ? (notes.length > 400 ? '${notes.substring(0, 400)}…' : notes) : '',
    );
  }

  bool isNewerThan(int installedVersionCode) => versionCode > installedVersionCode;

  String get sizeLabel => formatMb(sizeBytes);

  /// The notes as separate lines (tool/release_notes.py joins them with " · ").
  List<String> get noteLines => [for (final n in notes.split(' · ')) if (n.trim().isNotEmpty) n.trim()];
}

/// Constant-time, case-insensitive comparison of two hex digests. A mismatch means the
/// download is rejected and deleted.
bool digestMatches(String actualHex, String expectedHex) {
  final a = actualHex.toLowerCase(), b = expectedHex.toLowerCase();
  if (a.length != b.length || !_sha256.hasMatch(a) || !_sha256.hasMatch(b)) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

String formatMb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';

/// At most one silent check every 12 hours.
bool autoCheckDue(DateTime? last, DateTime now) => last == null || now.difference(last) >= const Duration(hours: 12);

/// How long "Not now" hides one version. A newer version is announced straight away.
const Duration updateSnooze = Duration(days: 3);

/// Whether the announcement for [versionCode] is still snoozed. [saved] is "code:untilMillis".
bool isSnoozed(String? saved, int versionCode, DateTime now) {
  final parts = (saved ?? '').split(':');
  if (parts.length != 2) return false;
  final until = int.tryParse(parts[1]);
  return int.tryParse(parts[0]) == versionCode && until != null && now.millisecondsSinceEpoch < until;
}

/// One version in RELEASE_NOTES.md.
class ReleaseNotes {
  const ReleaseNotes(this.version, this.items);
  final String version;
  final List<String> items;
}

/// Reads the bundled RELEASE_NOTES.md, newest first, so "What's new" works offline.
List<ReleaseNotes> parseReleaseNotes(String text) {
  final out = <ReleaseNotes>[];
  final heading = RegExp(r'^##\s*v?(\d+\.\d+\.\d+)');
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    final h = heading.firstMatch(line);
    if (h != null) {
      out.add(ReleaseNotes(h.group(1)!, []));
    } else if (out.isNotEmpty && line.startsWith(RegExp(r'[-*] '))) {
      out.last.items.add(line.substring(2).trim());
    }
  }
  return out;
}
