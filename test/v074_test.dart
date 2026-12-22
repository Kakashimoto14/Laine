// v0.7.4 hotfix: "today" stays current, and the real and decoy PINs always share one length.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/state/session.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Today stays current', () {
    late Directory dir;

    setUp(() async => dir = await Directory.systemTemp.createTemp('laine_v074_day'));
    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    ProviderContainer make() {
      final vault = VaultService(keyStore: MemoryKeyStore(), directory: () async => dir, iterations: 1000);
      final c = ProviderContainer(overrides: [vaultServiceProvider.overrideWithValue(vault)]);
      addTearDown(c.dispose);
      return c;
    }

    test('todayProvider follows the day clock when it refreshes', () {
      final c = make();
      final clock = c.read(dayClockProvider.notifier);
      final start = c.read(todayProvider);
      clock.now = () => start + 1;
      clock.refresh();
      expect(c.read(todayProvider), start + 1);
      // Refreshing on the same day changes nothing.
      clock.refresh();
      expect(c.read(todayProvider), start + 1);
    });

    test('a selection on the old today moves to the new today; any other selection stays', () async {
      final c = make();
      c.read(sessionProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final clock = c.read(dayClockProvider.notifier);
      final start = c.read(todayProvider);
      final session = c.read(sessionProvider.notifier);

      session.select(start);
      clock.now = () => start + 1;
      clock.refresh();
      expect(c.read(sessionProvider).selected, start + 1);

      session.select(start - 5);
      clock.now = () => start + 2;
      clock.refresh();
      expect(c.read(sessionProvider).selected, start - 5);
    });

    test('coming back to the app re-reads the clock', () async {
      final c = make();
      c.read(sessionProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final start = c.read(todayProvider);
      final clock = c.read(dayClockProvider.notifier);
      clock.now = () => start + 1;
      c.read(sessionProvider.notifier).onAppShown();
      expect(c.read(todayProvider), start + 1);
    });
  });

  group('Real and decoy PINs share one length', () {
    late Directory dir;
    late VaultService vault;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('laine_v074');
      vault = VaultService(keyStore: MemoryKeyStore(), directory: () async => dir, iterations: 1000);
    });

    tearDown(() async {
      await vault.lock();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('a decoy PIN of a different length is refused', () async {
      await vault.setUp(realPin: '135790');
      await expectLater(vault.setDecoyPin('2468'), throwsA(isA<PinSetupError>()));
      expect(await vault.hasDecoy(), isFalse);
      await vault.setDecoyPin('246810');
      expect(await vault.hasDecoy(), isTrue);
    });

    test('the PIN length cannot change while a decoy exists, and both PINs keep working', () async {
      await vault.setUp(realPin: '2468', decoyPin: '1357');
      await expectLater(vault.changeRealPin(currentPin: '2468', newPin: '864200'), throwsA(isA<PinSetupError>()));
      expect(await vault.pinLength(), 4);

      // Same length is fine.
      await vault.changeRealPin(currentPin: '2468', newPin: '9753');
      await vault.lock();
      expect((await vault.unlock('9753'))?.kind, VaultKind.real);
      await vault.lock();
      expect((await vault.unlock('1357'))?.kind, VaultKind.decoy);
    });

    test('without a decoy the length can still change', () async {
      await vault.setUp(realPin: '2468');
      await vault.changeRealPin(currentPin: '2468', newPin: '864200');
      expect(await vault.pinLength(), 6);
    });
  });

  test('fields inside an outlined box draw no second border or fill', () {
    for (final dusk in [false, true]) {
      final theme = LaineTheme.of(dusk: dusk).inputDecorationTheme;
      final d = bareInput(hintText: 'x', hintColor: const Color(0xFF000000)).applyDefaults(theme);
      expect(d.enabledBorder, InputBorder.none);
      expect(d.focusedBorder, InputBorder.none);
      expect(d.border, InputBorder.none);
      expect(d.filled, isFalse);
    }
  });
}
