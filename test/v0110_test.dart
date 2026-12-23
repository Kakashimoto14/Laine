// v0.11.0: the updater's states (continue, retry, ready, put off, stale), "What's new", and the
// cycle ribbon.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/app_prefs.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/state/session.dart';
import 'package:laine/state/update_state.dart';
import 'package:laine/ui/update_card.dart';
import 'package:laine/update/update_manifest.dart';

import 'support.dart';

String _manifest(int code, {String name = '9.9.9'}) => jsonEncode({
      'versionName': name,
      'versionCode': code,
      'apkUrl': latestApkUrl,
      'sha256': 'a' * 64,
      'sizeBytes': 1000,
      'notes': 'First · Second',
    });

/// Stands in for AppUpdater.kt.
class _Native {
  int installed = 100;
  String manifest = _manifest(200);
  bool ready = false;
  int received = 0;
  String? downloadError, checkError;
  String installResult = 'started';
  final calls = <String>[];

  void attach() {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    m.setMockMethodCallHandler(const MethodChannel('com.laine.app/native'), (c) async {
      if (c.method == 'appInfo') return {'versionName': '1.0.0', 'versionCode': installed};
      return null;
    });
    m.setMockMethodCallHandler(const MethodChannel('com.laine.app/update_progress'), (_) async => null);
    m.setMockMethodCallHandler(const MethodChannel('com.laine.app/updater'), (c) async {
      calls.add(c.method);
      switch (c.method) {
        case 'check':
          if (checkError != null) throw PlatformException(code: checkError!);
          return manifest;
        case 'prepared':
          return {'ready': ready, 'received': received};
        case 'download':
          final e = downloadError;
          downloadError = null;
          if (e != null) throw PlatformException(code: e);
          ready = true;
          return 'ready';
        case 'install':
          return installResult;
      }
      return null;
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Update rules', () {
    test('"Not now" hides one version for three days, and never a newer one', () {
      final now = DateTime(2026, 12, 23);
      final saved = '200:${now.add(updateSnooze).millisecondsSinceEpoch}';
      expect(isSnoozed(saved, 200, now.add(const Duration(days: 2))), isTrue);
      expect(isSnoozed(saved, 200, now.add(const Duration(days: 4))), isFalse);
      expect(isSnoozed(saved, 201, now), isFalse);
      for (final bad in [null, '', '200', 'x:y', '200:']) {
        expect(isSnoozed(bad, 200, now), isFalse);
      }
    });

    test('the bundled notes parse, newest first, and start with this version', () {
      final notes = parseReleaseNotes(File('RELEASE_NOTES.md').readAsStringSync());
      final version = RegExp(r'^version:\s*(\d+\.\d+\.\d+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
      expect(notes.first.version, version);
      expect(notes.every((n) => n.items.isNotEmpty), isTrue);
    });

    test('"last checked" reads naturally', () {
      final now = DateTime(2026, 12, 23, 20);
      expect(lastCheckedLabel(null, now), 'Not checked yet');
      expect(lastCheckedLabel(DateTime(2026, 12, 23, 0, 5), now), 'Last checked today, 12:05 AM');
      expect(lastCheckedLabel(DateTime(2026, 12, 22, 23), now), 'Last checked yesterday, 11:00 PM');
      expect(lastCheckedLabel(DateTime(2026, 12, 3), now), contains('Dec 3'));
    });
  });

  group('Update flow', () {
    late _Native native;
    late MemoryKeyStore keys;

    ProviderContainer start() {
      final c = ProviderContainer(overrides: [
        appPrefsProvider.overrideWithValue(AppPrefs(keys)),
        sessionProvider.overrideWith(() => FakeSession(unlocked(regularSnapshot()))),
      ]);
      addTearDown(c.dispose);
      c.listen(updateProvider, (_, _) {});
      return c;
    }

    setUp(() {
      native = _Native()..attach();
      keys = MemoryKeyStore();
    });

    test('download, verify, install; coming back without installing leaves a working Install button', () async {
      final c = start();
      final n = c.read(updateProvider.notifier);
      await n.check();
      expect(c.read(updateProvider).status, UpdateStatus.available);
      await n.download();
      expect(native.calls, ['check', 'prepared', 'download', 'install']);
      expect(c.read(updateProvider).status, UpdateStatus.ready);
      await n.install();
      expect(native.calls.where((x) => x == 'download'), hasLength(1), reason: 'nothing downloads twice');
    });

    test('a found and downloaded update is still offered after a restart, with no network call', () async {
      final a = start();
      await a.read(updateProvider.notifier).check();
      native
        ..ready = true
        ..calls.clear();
      final b = start();
      b.read(updateProvider);
      await pumpEventQueue();
      expect(b.read(updateProvider).status, UpdateStatus.ready);
      expect(native.calls, ['prepared']);
    });

    test('a dropped connection keeps the part that arrived and offers to continue', () async {
      native
        ..received = 400
        ..downloadError = 'offline';
      final c = start();
      final n = c.read(updateProvider.notifier);
      await n.check();
      await n.download();
      final u = c.read(updateProvider);
      expect(u.status, UpdateStatus.available);
      expect(u.received, 400);
      expect(u.progress, closeTo(0.4, 0.001));
      expect(u.message, contains('is kept'));
    });

    test('damaged or foreign files start over and say so', () async {
      for (final code in ['checksum', 'not_laine', 'blocked']) {
        native
          ..received = 400
          ..downloadError = code;
        final c = start();
        final n = c.read(updateProvider.notifier);
        await n.check();
        await n.download();
        expect(c.read(updateProvider).received, 0, reason: code);
        expect(c.read(updateProvider).message, contains('deleted'), reason: code);
      }
    });

    test('a release that changed meanwhile is read again instead of failing for good', () async {
      final c = start();
      final n = c.read(updateProvider.notifier);
      await n.check();
      native
        ..downloadError = 'stale'
        ..manifest = _manifest(300, name: '10.0.0');
      await n.download();
      expect(c.read(updateProvider).manifest!.versionCode, 300);
      expect(c.read(updateProvider).message, contains('newer update'));
    });

    test('"Not now" survives a restart; a newer version shows straight away', () async {
      final a = start();
      await a.read(updateProvider.notifier).check();
      await a.read(updateProvider.notifier).dismiss();
      final b = start();
      b.read(updateProvider);
      await pumpEventQueue();
      expect(b.read(updateProvider).dismissed, isTrue);
      native.manifest = _manifest(300);
      await b.read(updateProvider.notifier).check();
      expect(b.read(updateProvider).dismissed, isFalse);
    });

    test('a failed check never hides an update that was already found', () async {
      final c = start();
      final n = c.read(updateProvider.notifier);
      await n.check();
      native.checkError = 'offline';
      await n.check();
      expect(c.read(updateProvider).status, UpdateStatus.available);
      expect(c.read(updateProvider).message, offlineMessage);
    });

    test('"What\'s new" shows once after an update, and never on a first install', () async {
      final fresh = start();
      fresh.read(updateProvider);
      await pumpEventQueue();
      expect(fresh.read(updateProvider).whatsNew, isFalse);

      await AppPrefs(keys).setSeenVersion('0.9.9');
      final updated = start();
      updated.read(updateProvider);
      await pumpEventQueue();
      expect(updated.read(updateProvider).whatsNew, isTrue);
      await updated.read(updateProvider.notifier).seenWhatsNew();
      final again = start();
      again.read(updateProvider);
      await pumpEventQueue();
      expect(again.read(updateProvider).whatsNew, isFalse);
    });
  });
}
