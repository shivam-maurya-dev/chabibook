import 'dart:convert';
import 'dart:io';

import 'package:chabibook/core/vault_crypto.dart';
import 'package:chabibook/data/vault_item.dart';
import 'package:chabibook/data/vault_store.dart';
import 'package:chabibook/presentation/screens/vault_screens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const fastParams = KdfParams(memoryKb: 1024, iterations: 1, parallelism: 1);

  group('blob encryption', () {
    test('round-trip with AAD', () async {
      final key = secureRandomBytes(32);
      final blob = await encryptBlob(
        utf8.encode('my secret password'),
        key,
        aad: aadFor('vault-1', 'item-1'),
      );
      final clear = await decryptBlob(
        blob,
        key,
        aad: aadFor('vault-1', 'item-1'),
      );
      expect(utf8.decode(clear), 'my secret password');
    });

    test('wrong key fails', () async {
      final blob = await encryptBlob(
        utf8.encode('secret'),
        secureRandomBytes(32),
        aad: aadFor('v', 'i'),
      );
      expect(
        () => decryptBlob(blob, secureRandomBytes(32), aad: aadFor('v', 'i')),
        throwsA(anything),
      );
    });

    test('wrong AAD fails (ciphertext cannot move between items)', () async {
      final key = secureRandomBytes(32);
      final blob = await encryptBlob(
        utf8.encode('secret'),
        key,
        aad: aadFor('vault-1', 'item-1'),
      );
      expect(
        () => decryptBlob(blob, key, aad: aadFor('vault-1', 'item-2')),
        throwsA(anything),
      );
    });

    test('tampered blob fails', () async {
      final key = secureRandomBytes(32);
      final blob = await encryptBlob(
        utf8.encode('secret'),
        key,
        aad: aadFor('v', 'i'),
      );
      final raw = base64Decode(blob);
      raw[20] ^= 0xff;
      expect(
        () => decryptBlob(base64Encode(raw), key, aad: aadFor('v', 'i')),
        throwsA(anything),
      );
    });
  });

  group('key wrapping', () {
    test('master password wraps and unwraps vault key', () async {
      final salt = secureRandomBytes(32);
      final vaultKey = secureRandomBytes(32);
      final kek = await deriveKek('correct horse battery', salt, fastParams);
      final wrapped = await encryptBlob(
        vaultKey,
        kek,
        aad: utf8.encode('wrap-password|vault-1'),
      );
      final kek2 = await deriveKek('correct horse battery', salt, fastParams);
      final unwrapped = await decryptBlob(
        wrapped,
        kek2,
        aad: utf8.encode('wrap-password|vault-1'),
      );
      expect(unwrapped, vaultKey);
    });

    test('wrong master password cannot unwrap', () async {
      final salt = secureRandomBytes(32);
      final kek = await deriveKek('right password', salt, fastParams);
      final wrapped = await encryptBlob(
        secureRandomBytes(32),
        kek,
        aad: utf8.encode('wrap-password|vault-1'),
      );
      final wrongKek = await deriveKek('wrong password', salt, fastParams);
      expect(
        () => decryptBlob(
          wrapped,
          wrongKek,
          aad: utf8.encode('wrap-password|vault-1'),
        ),
        throwsA(anything),
      );
    });
  });

  group('recovery key', () {
    test('encode/decode round-trip', () {
      final bytes = secureRandomBytes(16);
      final text = encodeRecoveryKey(bytes);
      expect(text.split('-').length, greaterThan(4));
      expect(decodeRecoveryKey(text), bytes);
      expect(decodeRecoveryKey(text.toLowerCase().replaceAll('-', ' ')), bytes);
    });

    test('bad recovery key rejected', () {
      expect(decodeRecoveryKey('hello'), isNull);
      expect(decodeRecoveryKey(''), isNull);
    });
  });

  group('generator and strength', () {
    test('generated password has length and classes', () {
      final password = generatePassword(length: 20);
      expect(password.length, 20);
      expect(passwordStrengthScore(password), greaterThanOrEqualTo(3));
    });

    test('passphrase format', () {
      final phrase = generatePassphrase(words: 4);
      expect(phrase.split('-').length, 5);
    });

    test('common passwords score zero', () {
      expect(passwordStrengthScore('password123'), 0);
      expect(passwordStrengthScore('123456'), 0);
      expect(passwordStrengthScore('india@123'), 0);
    });

    test('long mixed password scores high', () {
      expect(passwordStrengthScore('Tr7!mango-Cloud-92'), greaterThanOrEqualTo(3));
    });
  });

  group('TOTP', () {
    test('RFC 6238 known vector', () async {
      // Secret "12345678901234567890" base32, time 59s -> 94287082 (8 digits)
      final code = await totpCode(
        'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ',
        digits: 8,
        at: DateTime.fromMillisecondsSinceEpoch(59000, isUtc: true),
      );
      expect(code, '94287082');
    });

    test('bad secret returns null', () async {
      expect(await totpCode('!!!'), isNull);
    });
  });

  group('Chrome CSV import', () {
    test('parses quoted fields', () {
      const csv = 'name,url,username,password,note\n'
          'Gmail,https://mail.google.com,me@example.com,"p@ss,word",main\n'
          'Bank,https://bank.example,12345,secret,\n';
      final items = parseChromeCsv(csv);
      expect(items.length, 2);
      expect(items.first.title, 'Gmail');
      expect(items.first.password, 'p@ss,word');
      expect(items.last.username, '12345');
    });
  });

  group('vault store end-to-end', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('chabibook_test');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tempDir.path,
      );
      SharedPreferences.setMockInitialValues({});
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
    });

    test('create, save item, reload, unlock, decrypt', () async {
      final (store, vaultKey, recoveryKey) =
          await VaultStore.create('my master phrase 42');
      final now = DateTime.now().millisecondsSinceEpoch;
      final item = VaultItem(
        id: newId(),
        type: ItemType.login,
        title: 'Gmail',
        username: 'me@example.com',
        password: 'super-secret',
        createdAt: now,
        updatedAt: now,
      );
      await store.saveAll([item], vaultKey);

      // Vault file must not contain plaintext secrets.
      final raw = await File('${tempDir.path}/chabibook_vault.json')
          .readAsString();
      expect(raw.contains('super-secret'), isFalse);
      expect(raw.contains('Gmail'), isFalse);
      expect(raw.contains('me@example.com'), isFalse);

      final loaded = await VaultStore.load();
      final key2 = await loaded.unlockWithPassword('my master phrase 42');
      final items = await loaded.decryptAll(key2);
      expect(items.single.title, 'Gmail');
      expect(items.single.password, 'super-secret');

      // Wrong password fails.
      expect(
        () => loaded.unlockWithPassword('wrong password'),
        throwsA(anything),
      );

      // Recovery key unlocks the same vault key.
      final key3 = await loaded.unlockWithRecovery(recoveryKey);
      expect(key3, key2);
    });

    test('encrypted backup export and restore', () async {
      final (store, vaultKey, _) =
          await VaultStore.create('master phrase one');
      final now = DateTime.now().millisecondsSinceEpoch;
      await store.saveAll([
        VaultItem(
          id: newId(),
          type: ItemType.note,
          title: 'Locker code',
          password: '4821',
          createdAt: now,
          updatedAt: now,
        ),
      ], vaultKey);

      final backup = await store.exportEncryptedBackup('backup password 9');
      expect(backup.contains('4821'), isFalse);
      expect(backup.contains('Locker'), isFalse);

      // Wipe vault, restore from backup.
      await File('${tempDir.path}/chabibook_vault.json').delete();
      await VaultStore.importEncryptedBackup(backup, 'backup password 9');
      final restored = await VaultStore.load();
      final key = await restored.unlockWithPassword('master phrase one');
      final items = await restored.decryptAll(key);
      expect(items.single.title, 'Locker code');

      // Wrong backup password fails.
      expect(
        () => VaultStore.importEncryptedBackup(backup, 'wrong password'),
        throwsA(anything),
      );
    });
  });
}
