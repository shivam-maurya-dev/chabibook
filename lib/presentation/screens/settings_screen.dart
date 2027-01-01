import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/vault_crypto.dart';
import '../../data/native_bridge.dart';
import '../../data/vault_store.dart';
import '../state/app_state.dart';
import '../widgets/app_toast.dart';
import '../widgets/common.dart';
import '../widgets/liquid_glass_tab_bar.dart';
import '../widgets/profile_avatar.dart';
import 'photo_crop_screen.dart';
import 'auth_screens.dart';
import 'vault_screens.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.state, this.onMenu});

  final AppState state;
  final VoidCallback? onMenu;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool? _autofillEnabled;
  bool? _biometricAvailable;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final autofill = await NativeBridge.isAutofillEnabled();
    final biometric = await NativeBridge.biometricAvailable();
    if (mounted) {
      setState(() {
        _autofillEnabled = autofill;
        _biometricAvailable = biometric;
      });
    }
  }

  void _toast(String message) {
    if (mounted) AppToast.info(context, message);
  }

  void _toastError(String message) {
    if (mounted) AppToast.error(context, message);
  }

  Future<void> _editProfileName() async {
    final controller = TextEditingController(text: widget.state.profileName);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your name', softWrap: true),
        content: SingleChildScrollView(
          child: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name shown on the home screen',
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', softWrap: true),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Save', softWrap: true),
          ),
        ],
      ),
    );
    if (result != null) {
      await widget.state.setProfileName(result);
      _toast('Profile name saved.');
    }
  }

  Future<void> _pickProfilePhoto() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    final bytes = file.bytes ??
        (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) {
      _toastError('Could not read that image.');
      return;
    }
    if (!mounted) return;
    final cropped = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) => PhotoCropScreen(imageBytes: bytes),
      ),
    );
    if (cropped != null) {
      await widget.state.setProfilePhoto(cropped);
      _toast('Profile photo saved.');
    }
  }

  Future<String?> _askPassword(String title, String label) async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title, softWrap: true),
        content: SingleChildScrollView(
          child: PasswordField(controller: controller, label: label),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
  }

  Future<bool> _verifyMaster() async {
    final password =
        await _askPassword('Confirm master password', 'Master password');
    if (password == null) return false;
    try {
      await widget.state.store!.unlockWithPassword(password);
      return true;
    } catch (_) {
      _toastError('Wrong master password.');
      return false;
    }
  }

  Future<void> _changeMasterPassword() async {
    if (!await _verifyMaster()) return;
    if (!mounted) return;
    final controller = TextEditingController();
    final confirm = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('New master password', softWrap: true),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                PasswordField(
                  controller: controller,
                  label: 'New master password',
                  onChanged: (_) => setLocal(() {}),
                ),
                const SizedBox(height: 8),
                StrengthMeter(password: controller.text),
                const SizedBox(height: 8),
                PasswordField(
                  controller: confirm,
                  label: 'Confirm',
                  onChanged: (_) => setLocal(() {}),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: controller.text.length >= 8 &&
                      passwordStrengthScore(controller.text) >= 2 &&
                      controller.text == confirm.text
                  ? () => Navigator.pop(context, controller.text)
                  : null,
              child: const Text('Change'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    await widget.state.changeMasterPassword(result);
    _toast('Master password changed.');
  }

  Future<void> _showRecoveryKey() async {
    if (!await _verifyMaster()) return;
    final key = await widget.state.recoveryKeyText();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Your recovery key', softWrap: true),
        content: SingleChildScrollView(
          child: RecoveryKeyText(text: key),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportBackup() async {
    if (!await _verifyMaster()) return;
    if (!mounted) return;
    final backupPassword = await _askPassword(
      'Backup password',
      'Password for the backup file',
    );
    if (backupPassword == null || backupPassword.length < 8) {
      _toastError('Backup password needs at least 8 characters.');
      return;
    }
    final content =
        await widget.state.store!.exportEncryptedBackup(backupPassword);
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Save encrypted backup',
      fileName: 'chabibook-backup.json',
      bytes: Uint8List.fromList(utf8.encode(content)),
    );
    _toast(path == null ? 'Backup cancelled.' : 'Encrypted backup saved.');
  }

  Future<void> _importBackup() async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.any);
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    final bytes = file.bytes ??
        (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) {
      _toastError('Could not read that file.');
      return;
    }
    if (!mounted) return;
    final backupPassword =
        await _askPassword('Backup password', 'Password of the backup file');
    if (backupPassword == null) return;
    try {
      await VaultStore.importEncryptedBackup(
        utf8.decode(bytes),
        backupPassword,
      );
      _toast('Backup restored. Unlock with its master password.');
      widget.state.lock();
      await widget.state.init();
    } catch (_) {
      _toastError('Restore failed. Wrong password or damaged file.');
    }
  }

  Future<void> _importChromeCsv() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    final bytes = file.bytes ??
        (file.path != null ? await File(file.path!).readAsBytes() : null);
    if (bytes == null) {
      _toastError('Could not read that file.');
      return;
    }
    final imported = parseChromeCsv(utf8.decode(bytes));
    if (imported.isEmpty) {
      _toastError('No passwords found in that CSV.');
      return;
    }
    for (final item in imported) {
      widget.state.items.add(item);
    }
    await widget.state.updateItem(imported.first);
    _toast('${imported.length} passwords imported from Chrome CSV.');
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final scheme = Theme.of(context).colorScheme;
    final name = state.profileName.trim();
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.menu),
          tooltip: 'Menu',
          onPressed: widget.onMenu,
        ),
        title: const Text('Settings'),
        actions: [
          IconButton(
            icon: const Icon(Icons.lock),
            tooltip: 'Lock now',
            onPressed: state.lock,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: kLiquidGlassBarClearance),
        children: [
          const SectionHeader(title: 'Profile', icon: Icons.person),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                ListTile(
                  leading: ProfileAvatar(
                    name: name,
                    photoPath: state.profilePhotoPath,
                    radius: 26,
                  ),
                  title: Text(
                    name.isEmpty ? 'Add your name' : name,
                    softWrap: true,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Shown on the home screen and sidebar. '
                    'Only on this phone.',
                    softWrap: true,
                  ),
                  trailing: const Icon(Icons.edit),
                  onTap: _editProfileName,
                ),
                ListTile(
                  leading: const Icon(Icons.photo_camera),
                  title: const Text('Profile photo', softWrap: true),
                  subtitle: const Text(
                    'Pick a photo and crop it to a circle',
                    softWrap: true,
                  ),
                  onTap: _pickProfilePhoto,
                ),
                if (state.profilePhotoPath != null)
                  ListTile(
                    leading: const Icon(Icons.no_photography),
                    title: const Text('Remove photo', softWrap: true),
                    onTap: () async {
                      await state.removeProfilePhoto();
                      _toast('Profile photo removed.');
                    },
                  ),
              ],
            ),
          ),
          const SectionHeader(title: 'Security', icon: Icons.shield),
          SwitchListTile(
            title: const Text('Fingerprint unlock', softWrap: true),
            subtitle: Text(
              _biometricAvailable == false
                  ? 'No fingerprint set up on this phone'
                  : 'Unlock with fingerprint instead of typing',
              softWrap: true,
            ),
            value: state.biometricEnabled,
            onChanged: _biometricAvailable == false
                ? null
                : (v) async {
                    if (v) {
                      final ok = await state.enableBiometric();
                      if (ok) {
                        _toast('Fingerprint unlock on.');
                      } else {
                        _toastError('Could not turn it on.');
                      }
                    } else {
                      await state.disableBiometric();
                    }
                    setState(() {});
                  },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Auto-lock',
                    softWrap: true,
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(
                  state.autoLockMinutes == 0
                      ? 'Locks immediately when the app goes to background'
                      : 'Locks after ${state.autoLockMinutes} minute(s) '
                          'without use',
                  softWrap: true,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (minutes, label) in const [
                      (0, 'Immediately'),
                      (1, '1 minute'),
                      (5, '5 minutes'),
                      (15, '15 minutes'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: state.autoLockMinutes == minutes,
                        onSelected: (_) async {
                          await state.setAutoLockMinutes(minutes);
                          setState(() {});
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.key),
            title: const Text('Change master password', softWrap: true),
            onTap: _changeMasterPassword,
          ),
          ListTile(
            leading: const Icon(Icons.emergency),
            title: const Text('Show recovery key', softWrap: true),
            subtitle: const Text('Needs master password', softWrap: true),
            onTap: _showRecoveryKey,
          ),
          const SectionHeader(title: 'Autofill', icon: Icons.auto_fix_high),
          ListTile(
            leading: const Icon(Icons.auto_fix_high),
            title: Text(
              _autofillEnabled == true ? 'Autofill is on' : 'Turn on autofill',
              softWrap: true,
            ),
            subtitle: const Text(
              'ChabiBook can fill passwords in other apps and websites. '
              'Banking apps block autofill for your safety — copy from '
              'here instead. In Chrome, also choose "Autofill using '
              'another service" in Chrome settings.',
              softWrap: true,
            ),
            trailing: _autofillEnabled == true
                ? const Icon(Icons.check_circle, color: Colors.green)
                : const Icon(Icons.chevron_right),
            onTap: () async {
              await NativeBridge.openAutofillSettings();
              await Future<void>.delayed(const Duration(seconds: 1));
              await _refresh();
            },
          ),
          const SectionHeader(title: 'Backup & import', icon: Icons.backup),
          ListTile(
            leading: const Icon(Icons.backup),
            title: const Text('Export encrypted backup', softWrap: true),
            subtitle:
                const Text('Save a locked copy of your vault', softWrap: true),
            onTap: _exportBackup,
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('Restore encrypted backup', softWrap: true),
            subtitle: const Text('Replaces the current vault', softWrap: true),
            onTap: _importBackup,
          ),
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: const Text('Import from Chrome (CSV)', softWrap: true),
            subtitle: const Text('Chrome > Passwords > Export', softWrap: true),
            onTap: _importChromeCsv,
          ),
          const SectionHeader(title: 'Look', icon: Icons.palette),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Theme',
                    softWrap: true,
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (mode, label, icon) in const [
                      (ThemeMode.system, 'Phone setting', Icons.phone_android),
                      (ThemeMode.light, 'Light', Icons.light_mode),
                      (ThemeMode.dark, 'Dark', Icons.dark_mode),
                    ])
                      ChoiceChip(
                        avatar: Icon(icon, size: 17),
                        label: Text(label),
                        selected: state.themeMode == mode,
                        onSelected: (_) async {
                          await state.setThemeMode(mode);
                          setState(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('Colour theme',
                    softWrap: true,
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final theme in chabiColorThemes)
                      InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () async {
                          await state.setColorTheme(theme.id);
                          setState(() {});
                        },
                        child: SizedBox(
                          width: 76,
                          child: Column(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: theme.seed,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: state.colorThemeId == theme.id
                                        ? scheme.onSurface
                                        : scheme.outlineVariant,
                                    width:
                                        state.colorThemeId == theme.id ? 3 : 1,
                                  ),
                                ),
                                child: state.colorThemeId == theme.id
                                    ? const Icon(Icons.check,
                                        color: Colors.white)
                                    : null,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                theme.label,
                                textAlign: TextAlign.center,
                                softWrap: true,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('Font',
                    softWrap: true,
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final font in chabiFonts)
                      ChoiceChip(
                        label: Text(
                          font.label,
                          style: TextStyle(fontFamily: font.family),
                        ),
                        selected: state.fontId == font.id,
                        onSelected: (_) async {
                          await state.setFont(font.id);
                          setState(() {});
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Trash', softWrap: true),
            subtitle: Text(
              '${state.trashedItems.length} deleted item(s)',
              softWrap: true,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TrashScreen(state: state),
              ),
            ),
          ),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('About ChabiBook', softWrap: true),
            subtitle: Text(
              'Version 1.1.1. Offline password manager. '
              'No account, no server, no internet permission. '
              'Your vault is encrypted with Argon2id + AES-256-GCM '
              'and never leaves this phone unless you export a backup.',
              softWrap: true,
            ),
          ),
        ],
      ),
    );
  }
}
