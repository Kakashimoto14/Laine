// Exercises the real encrypted vault on the host (SQLite3MultipleCiphers via sqlite3 build hooks).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/database.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/data/vault_service.dart';
import 'package:laine/engine/models.dart';

void main() {
  late Directory dir;
  late MemoryKeyStore keys;
  late VaultService vault;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('laine_vault_test');
    keys = MemoryKeyStore();
    // Fewer PBKDF2 rounds keep the test fast; production uses pinIterations.
    vault = VaultService(keyStore: keys, directory: () async => dir, iterations: 1000);
  });

  tearDown(() async {
    await vault.lock();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('SQLite3MultipleCiphers is bundled and files are encrypted on disk', () async {
    final v = await vault.setUp(realPin: '2468', decoyPin: '0000');
    final cipher = await v.db.customSelect('PRAGMA cipher;').get();
    expect(cipher, isNotEmpty);
    await LaineRepository(v.db).setFlow(20800, FlowLevel.heavy);
    await vault.lock();

    final bytes = await (await vault.fileFor(VaultKind.real)).readAsBytes();
    expect(String.fromCharCodes(bytes.take(15)), isNot('SQLite format 3'));
    expect(String.fromCharCodes(bytes).contains('heavy'), isFalse);
  });

  test('Real and decoy PINs open physically separate vaults', () async {
    final real = await vault.setUp(realPin: '2468', decoyPin: '0000');
    expect(real.kind, VaultKind.real);
    await LaineRepository(real.db).setFlow(20800, FlowLevel.medium);
    await vault.lock();

    expect(await vault.unlock('1111'), isNull);

    final decoy = await vault.unlock('0000');
    expect(decoy!.kind, VaultKind.decoy);
    final decoySnap = await LaineRepository(decoy.db).load();
    expect(decoySnap.logs, isEmpty);
    expect(decoySnap.starts, isEmpty);
    await vault.lock();

    final again = await vault.unlock('2468');
    expect(again!.kind, VaultKind.real);
    final realSnap = await LaineRepository(again.db).load();
    expect(realSnap.starts, [20800]);

    expect((await vault.fileFor(VaultKind.real)).path, isNot((await vault.fileFor(VaultKind.decoy)).path));
    expect(keys.values['laine.real.wrapped_dek'], isNotNull);
    expect(keys.values['laine.decoy.wrapped_dek'], isNotNull);
    expect(keys.values['laine.real.wrapped_dek'], isNot(keys.values['laine.decoy.wrapped_dek']));
    expect(keys.values['laine.real.dbkey'], isNull, reason: 'no raw DB key stored at rest');
    expect(keys.values['laine.decoy.dbkey'], isNull, reason: 'no raw DB key stored at rest');
  });

  test('A database never opens with the wrong key', () async {
    await vault.setUp(realPin: '2468');
    await vault.lock();
    final file = await vault.fileFor(VaultKind.real);
    final wrong = openEncryptedDatabase(file, 'ab' * 32);
    await expectLater(wrong.customSelect('SELECT 1').get(), throwsA(anything));
    await wrong.close();
  });

  test('Delete everything removes both vaults and every secret', () async {
    await vault.setUp(realPin: '2468', decoyPin: '0000');
    await vault.wipe();
    expect(await (await vault.fileFor(VaultKind.real)).exists(), isFalse);
    expect(await (await vault.fileFor(VaultKind.decoy)).exists(), isFalse);
    expect(keys.values, isEmpty);
    expect(await vault.isSetUp(), isFalse);
    expect(await vault.unlock('2468'), isNull);
  });

  test('PIN rules', () async {
    await expectLater(vault.setUp(realPin: '12'), throwsA(isA<PinSetupError>()));
    await expectLater(vault.setUp(realPin: '1234', decoyPin: '1234'), throwsA(isA<PinSetupError>()));
  });
}
