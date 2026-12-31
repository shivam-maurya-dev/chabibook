import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/vault_crypto.dart';
import 'vault_item.dart';

/// Encrypted vault file. Plaintext header holds only format version, vault
/// id, KDF params + salt and wrapped vault keys. Every item is ciphertext.
class VaultStore {
  VaultStore._(this.file);

  final File file;

  String vaultId = '';
  KdfParams kdfParams = const KdfParams();
  Uint8List salt = Uint8List(0);
  String wrappedByPassword = '';
  String wrappedByRecovery = '';
  List<Map<String, dynamic>> _itemBlobs = [];

  static Future<File> vaultFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/chabibook_vault.json');
  }

  static Future<bool> vaultExists() async => (await vaultFile()).exists();

  /// Create a brand-new vault. Returns (store, vaultKey, recoveryKeyText).
  static Future<(VaultStore, Uint8List, String)> create(
    String masterPassword,
  ) async {
    final file = await vaultFile();
    final store = VaultStore._(file);
    store.vaultId = newId();
    store.salt = secureRandomBytes(32);
    final vaultKey = secureRandomBytes(32);

    final kek = await deriveKek(masterPassword, store.salt, store.kdfParams);
    store.wrappedByPassword = await encryptBlob(
      vaultKey,
      kek,
      aad: utf8.encode('wrap-password|${store.vaultId}'),
    );

    final recoveryBytes = secureRandomBytes(16);
    final recoveryKeyText = encodeRecoveryKey(recoveryBytes);
    final recoveryWrapKey = await hkdfKey(
      recoveryBytes,
      'chabibook-recovery-wrap',
      store.salt,
    );
    store.wrappedByRecovery = await encryptBlob(
      vaultKey,
      recoveryWrapKey,
      aad: utf8.encode('wrap-recovery|${store.vaultId}'),
    );

    // Keep the recovery key readable later (Settings, after master
    // password) by storing it encrypted under the vault key itself.
    await store._saveSettingsBlob(vaultKey, {'recoveryKey': recoveryKeyText});
    await store._persist();
    await store._rememberPath();
    return (store, vaultKey, recoveryKeyText);
  }

  static Future<VaultStore> load() async {
    final file = await vaultFile();
    final store = VaultStore._(file);
    final json =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    store.vaultId = json['vaultId'] as String;
    store.kdfParams =
        KdfParams.fromJson(json['kdf'] as Map<String, dynamic>? ?? {});
    store.salt = base64Decode(json['salt'] as String);
    store.wrappedByPassword = json['wrappedByPassword'] as String;
    store.wrappedByRecovery = json['wrappedByRecovery'] as String? ?? '';
    store._itemBlobs = (json['items'] as List<dynamic>? ?? [])
        .map((e) => e as Map<String, dynamic>)
        .toList();
    store._settingsBlob = json['settingsBlob'] as String? ?? '';
    await store._rememberPath();
    return store;
  }

  String _settingsBlob = '';

  Future<void> _rememberPath() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('vault_path', file.path);
  }

  Future<void> _saveSettingsBlob(
    Uint8List vaultKey,
    Map<String, dynamic> settings,
  ) async {
    _settingsBlob = await encryptBlob(
      utf8.encode(jsonEncode(settings)),
      vaultKey,
      aad: utf8.encode('settings|$vaultId'),
    );
  }

  Future<Map<String, dynamic>> readSettings(Uint8List vaultKey) async {
    if (_settingsBlob.isEmpty) return {};
    try {
      final clear = await decryptBlob(
        _settingsBlob,
        vaultKey,
        aad: utf8.encode('settings|$vaultId'),
      );
      return jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Throws on wrong master password (AEAD unwrap failure).
  Future<Uint8List> unlockWithPassword(String masterPassword) async {
    final kek = await deriveKek(masterPassword, salt, kdfParams);
    return decryptBlob(
      wrappedByPassword,
      kek,
      aad: utf8.encode('wrap-password|$vaultId'),
    );
  }

  Future<Uint8List> unlockWithRecovery(String recoveryKeyText) async {
    final recoveryBytes = decodeRecoveryKey(recoveryKeyText);
    if (recoveryBytes == null) {
      throw const FormatException('Recovery key format is wrong');
    }
    final wrapKey =
        await hkdfKey(recoveryBytes, 'chabibook-recovery-wrap', salt);
    return decryptBlob(
      wrappedByRecovery,
      wrapKey,
      aad: utf8.encode('wrap-recovery|$vaultId'),
    );
  }

  Future<void> changeMasterPassword(
    Uint8List vaultKey,
    String newMasterPassword,
  ) async {
    salt = secureRandomBytes(32);
    final kek = await deriveKek(newMasterPassword, salt, kdfParams);
    wrappedByPassword = await encryptBlob(
      vaultKey,
      kek,
      aad: utf8.encode('wrap-password|$vaultId'),
    );
    // Recovery wrap uses the salt too, so re-wrap it with the stored
    // recovery key text.
    final settings = await readSettings(vaultKey);
    final recoveryText = settings['recoveryKey'] as String? ?? '';
    final recoveryBytes = decodeRecoveryKey(recoveryText);
    if (recoveryBytes != null) {
      final wrapKey =
          await hkdfKey(recoveryBytes, 'chabibook-recovery-wrap', salt);
      wrappedByRecovery = await encryptBlob(
        vaultKey,
        wrapKey,
        aad: utf8.encode('wrap-recovery|$vaultId'),
      );
    }
    await _persist();
  }

  Future<List<VaultItem>> decryptAll(Uint8List vaultKey) async {
    final items = <VaultItem>[];
    for (final entry in _itemBlobs) {
      final id = entry['id'] as String;
      final clear = await decryptBlob(
        entry['blob'] as String,
        vaultKey,
        aad: aadFor(vaultId, id),
      );
      items.add(
        VaultItem.fromJson(jsonDecode(utf8.decode(clear)) as Map<String, dynamic>),
      );
    }
    return items;
  }

  Future<void> saveAll(List<VaultItem> items, Uint8List vaultKey) async {
    _itemBlobs = [];
    for (final item in items) {
      final blob = await encryptBlob(
        utf8.encode(jsonEncode(item.toJson())),
        vaultKey,
        aad: aadFor(vaultId, item.id),
      );
      _itemBlobs.add({
        'id': item.id,
        'updatedAt': item.updatedAt,
        'deletedAt': item.deletedAt,
        'blob': blob,
      });
    }
    await _persist();
  }

  Future<void> _persist() async {
    final json = {
      'version': 1,
      'vaultId': vaultId,
      'kdf': kdfParams.toJson(),
      'salt': base64Encode(salt),
      'wrappedByPassword': wrappedByPassword,
      'wrappedByRecovery': wrappedByRecovery,
      'settingsBlob': _settingsBlob,
      'items': _itemBlobs,
    };
    // Atomic write: temp file + rename, so a crash mid-write cannot
    // corrupt the only copy of the vault.
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(json), flush: true);
    await tmp.rename(file.path);
  }

  // -------------------------------------------------------------------------
  // Encrypted backup: whole vault JSON re-encrypted under a backup password.
  // -------------------------------------------------------------------------

  Future<String> exportEncryptedBackup(String backupPassword) async {
    final vaultJson = await file.readAsString();
    final backupSalt = secureRandomBytes(32);
    final kek = await deriveKek(backupPassword, backupSalt, kdfParams);
    final blob = await encryptBlob(
      utf8.encode(vaultJson),
      kek,
      aad: utf8.encode('chabibook-backup|1'),
    );
    return jsonEncode({
      'format': 'chabibook-backup',
      'version': 1,
      'kdf': kdfParams.toJson(),
      'salt': base64Encode(backupSalt),
      'blob': blob,
    });
  }

  /// Restore a backup file's contents over the current vault.
  /// Throws on wrong backup password / bad format.
  static Future<void> importEncryptedBackup(
    String backupContent,
    String backupPassword,
  ) async {
    final json = jsonDecode(backupContent) as Map<String, dynamic>;
    if (json['format'] != 'chabibook-backup') {
      throw const FormatException('Not a ChabiBook backup file');
    }
    final params =
        KdfParams.fromJson(json['kdf'] as Map<String, dynamic>? ?? {});
    final salt = base64Decode(json['salt'] as String);
    final kek = await deriveKek(backupPassword, salt, params);
    final clear = await decryptBlob(
      json['blob'] as String,
      kek,
      aad: utf8.encode('chabibook-backup|1'),
    );
    final vaultJson = utf8.decode(clear);
    // Validate before overwriting anything.
    final parsed = jsonDecode(vaultJson) as Map<String, dynamic>;
    if (parsed['vaultId'] == null || parsed['wrappedByPassword'] == null) {
      throw const FormatException('Backup file is damaged');
    }
    final file = await vaultFile();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(vaultJson, flush: true);
    await tmp.rename(file.path);
  }
}
