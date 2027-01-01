import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/vault_crypto.dart';
import '../../data/native_bridge.dart';
import '../../data/profile_service.dart';
import '../../data/vault_item.dart';
import '../../data/vault_store.dart';

class AppState extends ChangeNotifier {
  VaultStore? store;
  Uint8List? _vaultKey;
  List<VaultItem> items = [];
  bool loading = true;
  bool vaultExists = false;
  ThemeMode themeMode = ThemeMode.system;
  String colorThemeId = 'teal';
  String fontId = 'default';
  String profileName = '';
  String? profilePhotoPath;
  int autoLockMinutes = 1;
  bool biometricEnabled = false;
  Timer? _lockTimer;
  DateTime? _backgroundedAt;

  bool get unlocked => _vaultKey != null;
  Uint8List? get vaultKey => _vaultKey;

  List<VaultItem> get activeItems => items.where((i) => !i.isDeleted).toList();
  List<VaultItem> get trashedItems => items.where((i) => i.isDeleted).toList();

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    themeMode = switch (prefs.getString('theme')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    autoLockMinutes = prefs.getInt('auto_lock_minutes') ?? 1;
    colorThemeId = prefs.getString('color_theme') ?? 'teal';
    fontId = prefs.getString('font') ?? 'default';
    profileName = await ProfileService.name();
    profilePhotoPath = await ProfileService.photoPath();
    biometricEnabled = (await NativeBridge.loadBiometricBlob()) != null;
    vaultExists = await VaultStore.vaultExists();
    if (vaultExists) {
      store = await VaultStore.load();
    }
    loading = false;
    notifyListeners();
  }

  Future<String> createVault(String masterPassword) async {
    final (newStore, vaultKey, recoveryKey) =
        await VaultStore.create(masterPassword);
    store = newStore;
    _vaultKey = vaultKey;
    items = [];
    vaultExists = true;
    _armLockTimer();
    notifyListeners();
    return recoveryKey;
  }

  Future<void> unlockWithPassword(String masterPassword) async {
    final key = await store!.unlockWithPassword(masterPassword);
    await _afterUnlock(key);
  }

  Future<void> unlockWithRecovery(String recoveryKeyText) async {
    final key = await store!.unlockWithRecovery(recoveryKeyText);
    await _afterUnlock(key);
  }

  Future<bool> unlockWithBiometric() async {
    final blob = await NativeBridge.loadBiometricBlob();
    if (blob == null) return false;
    try {
      final key = await NativeBridge.biometricUnwrapKey(blob);
      if (key == null) return false;
      await _afterUnlock(key);
      return true;
    } on BiometricKeyInvalidated {
      // New fingerprint enrolled: key is dead, fall back to master password.
      await NativeBridge.saveBiometricBlob(null);
      biometricEnabled = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> _afterUnlock(Uint8List key) async {
    _vaultKey = key;
    items = await store!.decryptAll(key);
    _purgeOldTrash();
    _armLockTimer();
    notifyListeners();
  }

  void lock() {
    _lockTimer?.cancel();
    _vaultKey = null;
    items = [];
    notifyListeners();
  }

  void _armLockTimer() {
    _lockTimer?.cancel();
    if (autoLockMinutes <= 0) return;
    _lockTimer = Timer(Duration(minutes: autoLockMinutes), lock);
  }

  /// Call on user interaction to push the auto-lock deadline.
  void touch() {
    if (unlocked) _armLockTimer();
  }

  void onBackground() {
    _backgroundedAt = DateTime.now();
  }

  void onForeground() {
    if (!unlocked || _backgroundedAt == null) return;
    final away = DateTime.now().difference(_backgroundedAt!);
    if (autoLockMinutes == 0) {
      lock();
    } else if (away.inMinutes >= autoLockMinutes) {
      lock();
    }
    _backgroundedAt = null;
  }

  Future<void> _persist() async {
    await store!.saveAll(items, _vaultKey!);
    notifyListeners();
  }

  Future<void> addItem(VaultItem item) async {
    items.add(item);
    await _persist();
  }

  Future<void> updateItem(VaultItem item) async {
    final index = items.indexWhere((i) => i.id == item.id);
    if (index >= 0) items[index] = item;
    await _persist();
  }

  Future<void> trashItem(VaultItem item) async {
    item.deletedAt = DateTime.now().millisecondsSinceEpoch;
    item.updatedAt = item.deletedAt!;
    await _persist();
  }

  Future<void> restoreItem(VaultItem item) async {
    item.deletedAt = null;
    item.updatedAt = DateTime.now().millisecondsSinceEpoch;
    await _persist();
  }

  Future<void> deleteForever(VaultItem item) async {
    items.removeWhere((i) => i.id == item.id);
    await _persist();
  }

  void _purgeOldTrash() {
    final cutoff =
        DateTime.now().millisecondsSinceEpoch - 30 * 24 * 3600 * 1000;
    items.removeWhere((i) => i.isDeleted && (i.deletedAt ?? 0) < cutoff);
  }

  Future<bool> enableBiometric() async {
    if (_vaultKey == null) return false;
    final blob = await NativeBridge.biometricWrapKey(_vaultKey!);
    if (blob == null) return false;
    await NativeBridge.saveBiometricBlob(blob);
    biometricEnabled = true;
    notifyListeners();
    return true;
  }

  Future<void> disableBiometric() async {
    await NativeBridge.saveBiometricBlob(null);
    biometricEnabled = false;
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('theme', mode.name);
    notifyListeners();
  }

  Future<void> setColorTheme(String id) async {
    colorThemeId = id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('color_theme', id);
    notifyListeners();
  }

  Future<void> setFont(String id) async {
    fontId = id;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('font', id);
    notifyListeners();
  }

  Future<void> setProfileName(String name) async {
    profileName = name.trim();
    await ProfileService.setName(profileName);
    notifyListeners();
  }

  Future<void> setProfilePhoto(Uint8List pngBytes) async {
    profilePhotoPath = await ProfileService.savePhoto(pngBytes);
    notifyListeners();
  }

  Future<void> removeProfilePhoto() async {
    await ProfileService.removePhoto();
    profilePhotoPath = null;
    notifyListeners();
  }

  Future<void> setAutoLockMinutes(int minutes) async {
    autoLockMinutes = minutes;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('auto_lock_minutes', minutes);
    _armLockTimer();
    notifyListeners();
  }

  Future<void> changeMasterPassword(String newPassword) async {
    await store!.changeMasterPassword(_vaultKey!, newPassword);
  }

  Future<String> recoveryKeyText() async {
    final settings = await store!.readSettings(_vaultKey!);
    return settings['recoveryKey'] as String? ?? '';
  }

  // Health: weak / reused / old, all local.
  List<VaultItem> get weakItems => activeItems
      .where((i) =>
          i.password.isNotEmpty && passwordStrengthScore(i.password) <= 1)
      .toList();

  List<VaultItem> get reusedItems {
    final counts = <String, int>{};
    for (final item in activeItems) {
      if (item.password.isEmpty) continue;
      counts[item.password] = (counts[item.password] ?? 0) + 1;
    }
    return activeItems
        .where((i) => i.password.isNotEmpty && (counts[i.password] ?? 0) > 1)
        .toList();
  }

  List<VaultItem> get oldItems {
    final cutoff =
        DateTime.now().millisecondsSinceEpoch - 365 * 24 * 3600 * 1000;
    return activeItems
        .where((i) => i.password.isNotEmpty && i.updatedAt < cutoff)
        .toList();
  }
}
