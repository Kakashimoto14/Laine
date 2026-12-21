import 'package:flutter/services.dart';

/// The one small Android channel Laine uses (see MainActivity.kt). No plugins, no network.
const MethodChannel _native = MethodChannel('com.laine.app/native');

/// Opens the dialer with [number] filled in. Needs no permission and never places the call.
Future<void> dial(String number) async {
  try {
    await _native.invokeMethod<void>('dial', number.replaceAll(' ', ''));
  } on PlatformException {
    // No dialer on this device; the number stays visible on screen.
  } on MissingPluginException {
    // Not on Android (tests, desktop).
  }
}

enum ShareOutcome { done, unavailable, failed }

/// Opens Android's share sheet for a PDF through a FileProvider (print, Files, messages …).
Future<ShareOutcome> sharePdf(Uint8List bytes, String fileName) async {
  try {
    await _native.invokeMethod<void>('sharePdf', {'bytes': bytes, 'name': fileName});
    return ShareOutcome.done;
  } on MissingPluginException {
    return ShareOutcome.unavailable;
  } on PlatformException {
    return ShareOutcome.failed;
  }
}

/// Opens the system "Save to" screen (Storage Access Framework). Returns false if cancelled.
Future<bool?> savePdf(Uint8List bytes, String fileName) async {
  try {
    return await _native.invokeMethod<bool>('savePdf', {'bytes': bytes, 'name': fileName});
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

class InstalledPermissions {
  const InstalledPermissions(this.permissions, this.debuggable);
  final List<String> permissions;

  /// Debug builds add the internet permission for Flutter's developer tools.
  final bool debuggable;

  bool get internet => permissions.contains('android.permission.INTERNET');
}

/// Asks Android which permissions this installed app actually holds in its manifest.
Future<InstalledPermissions?> installedPermissions() async {
  try {
    final m = await _native.invokeMapMethod<String, Object?>('permissions');
    if (m == null) return null;
    return InstalledPermissions(
      ((m['permissions'] as List<Object?>?) ?? const []).whereType<String>().toList(),
      m['debuggable'] == true,
    );
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

// ---- Backup files (Storage Access Framework) -------------------------------

/// Opens the system "Save to" screen for any file. Returns false if cancelled, null if unavailable.
Future<bool?> saveFile(Uint8List bytes, String fileName, String mime) async {
  try {
    return await _native.invokeMethod<bool>('saveFile', {'bytes': bytes, 'name': fileName, 'mime': mime});
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// Opens the system file picker and returns the chosen file's bytes (null if cancelled).
Future<Uint8List?> openFile() async {
  try {
    return await _native.invokeMethod<Uint8List>('openFile');
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

// ---- Version, disguise, reminders, biometrics ------------------------------

class AppVersion {
  const AppVersion(this.name, this.code);
  final String name;
  final int code;
  String get label => 'v$name · Build $code';
}

Future<AppVersion?> appVersion() async {
  try {
    final m = await _native.invokeMapMethod<String, Object?>('appInfo');
    if (m == null) return null;
    return AppVersion('${m['versionName']}', (m['versionCode'] as num).toInt());
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// Swaps the launcher entry between "Laine" and "Notes".
Future<void> setLauncherDisguise(bool on) async {
  try {
    await _native.invokeMethod<void>('setDisguise', on);
  } on MissingPluginException {
    // Not on Android.
  } on PlatformException {
    // Ignore; the in-app branding still switches.
  }
}

/// Asks for notification permission on Android 13+ (true when allowed).
Future<bool> requestNotificationPermission() async {
  try {
    return await _native.invokeMethod<bool>('requestNotifications') ?? false;
  } on MissingPluginException {
    return true;
  } on PlatformException {
    return false;
  }
}

/// Replaces every scheduled reminder with [items] (see engine/reminders.dart).
Future<void> scheduleReminders(String itemsJson) async {
  try {
    await _native.invokeMethod<void>('scheduleReminders', itemsJson);
  } on MissingPluginException {
    // Not on Android.
  } on PlatformException {
    // Ignore; reminders are best-effort.
  }
}

Future<bool> biometricAvailable() async {
  try {
    return await _native.invokeMethod<bool>('bioAvailable') ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

/// Wraps the real vault key behind a biometric check. Returns (iv, ciphertext, alias) or null if cancelled.
Future<(String, String, String?)?> biometricEnroll(String keyHex) async {
  try {
    final m = await _native.invokeMapMethod<String, Object?>('bioEnroll', keyHex);
    if (m == null) return null;
    return (m['iv'] as String, m['ct'] as String, m['alias'] as String?);
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

enum BioUnlockError { cancelled, invalidated, lockout, unavailable, failed }

/// Unwraps the real vault key after a biometric check.
Future<(String?, BioUnlockError?)> biometricUnlock(String iv, String ct, {String? alias}) async {
  try {
    final key = await _native.invokeMethod<String>('bioUnlock', {'iv': iv, 'ct': ct, 'alias': ?alias});
    return key == null ? (null, BioUnlockError.cancelled) : (key, null);
  } on MissingPluginException {
    return (null, BioUnlockError.failed);
  } on PlatformException catch (e) {
    final err = switch (e.code) {
      'invalidated' => BioUnlockError.invalidated,
      'lockout' => BioUnlockError.lockout,
      'unavailable' => BioUnlockError.unavailable,
      _ => BioUnlockError.failed,
    };
    return (null, err);
  }
}

Future<void> biometricClear() async {
  try {
    await _native.invokeMethod<void>('bioClear');
  } on MissingPluginException {
    // Not on Android.
  } on PlatformException {
    // Nothing to clear.
  }
}

/// Monotonic uptime and boot count (used to make PIN lockout immune to wall-clock jumps).
Future<({int uptimeMs, int bootCount})?> uptimeInfo() async {
  try {
    final m = await _native.invokeMapMethod<String, Object?>('uptimeInfo');
    if (m == null) return null;
    return (uptimeMs: (m['uptimeMs'] as num).toInt(), bootCount: (m['bootCount'] as num).toInt());
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  }
}

/// Toggles FLAG_SECURE on Android (always active on Android 12 and below).
Future<void> setScreenSecure(bool on) async {
  try {
    await _native.invokeMethod<void>('setScreenSecure', on);
  } on MissingPluginException {
    // Not on Android.
  } on PlatformException {
    // Ignore.
  }
}

/// The partner view's discreet reminder (id 4), stored apart from the vault's reminders.
Future<void> schedulePartnerReminder(String itemsJson) async {
  try {
    await _native.invokeMethod<void>('schedulePartnerReminder', itemsJson);
  } catch (_) {
    // Not on Android: nothing to schedule.
  }
}

/// Opens the Android share sheet with a plain-text message. Returns false if unavailable.
Future<bool> shareText(String text) async {
  try {
    return await _native.invokeMethod<bool>('shareText', text) ?? false;
  } catch (_) {
    return false;
  }
}

/// Copies health text so the keyboard's clipboard history and the Android 13+ clipboard
/// preview treat it as sensitive (ClipDescription.EXTRA_IS_SENSITIVE). Falls back to the
/// ordinary clipboard off Android.
Future<void> copySensitive(String text) async {
  try {
    await _native.invokeMethod<void>('copySensitive', text);
  } on MissingPluginException {
    await Clipboard.setData(ClipboardData(text: text));
  } on PlatformException {
    await Clipboard.setData(ClipboardData(text: text));
  }
}

/// Deletes report PDFs left in the app cache for sharing (used by "Delete everything").
Future<void> clearExports() async {
  try {
    await _native.invokeMethod<void>('clearExports');
  } on MissingPluginException {
    // Not on Android.
  } on PlatformException {
    // Nothing to delete.
  }
}

/// Wipes cached reports, cached update APKs, all scheduled reminders/prefs (including Partner),
/// posted notifications, and clipboard on "Delete everything".
Future<void> clearAllLocalArtifacts() async {
  try {
    await _native.invokeMethod<void>('clearAllLocalArtifacts');
  } on MissingPluginException {
    // Not on Android.
  } on PlatformException {
    // Best-effort cleanup.
  }
}
