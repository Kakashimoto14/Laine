import 'dart:typed_data';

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
