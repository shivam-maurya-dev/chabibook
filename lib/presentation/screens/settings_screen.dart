import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/vault_crypto.dart';
import '../../data/native_bridge.dart';
import '../../data/vault_store.dart';
import '../state/app_state.dart';
import 'auth_screens.dart';
import 'vault_screens.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.state});

  final AppState state;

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
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<String?> _askPassword(String title, String label) async {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: PasswordField(controller: controller, label: label),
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
      _toast('Wrong master password.');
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
          title: const Text('New master password'),
          content: Column(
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
        title: const Text('Your recovery key'),
        content: SelectableText(
          key,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            fontFamily: 'monospace',
          ),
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
      _toast('Backup password needs at least 8 characters.');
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
      _toast('Could not read that file.');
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
      _toast('Restore failed. Wrong password or damaged file.');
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
      _toast('Could not read that file.');
      return;
    }
    final imported = parseChromeCsv(utf8.decode(bytes));
    if (imported.isEmpty) {
      _toast('No passwords found in that CSV.');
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
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          const ListTile(
            title: Text('Security',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          SwitchListTile(
            title: const Text('Fingerprint unlock'),
            subtitle: Text(_biometricAvailable == false
                ? 'No fingerprint set up on this phone'
                : 'Unlock with fingerprint instead of typing'),
            value: state.biometricEnabled,
            onChanged: _biometricAvailable == false
                ? null
                : (v) async {
                    if (v) {
                      final ok = await state.enableBiometric();
                      _toast(ok
                          ? 'Fingerprint unlock on.'
                          : 'Could not turn it on.');
                    } else {
                      await state.disableBiometric();
                    }
                    setState(() {});
                  },
          ),
          ListTile(
            title: const Text('Auto-lock'),
            subtitle: Text(state.autoLockMinutes == 0
                ? 'Immediately when app goes to background'
                : 'After ${state.autoLockMinutes} minute(s)'),
            trailing: DropdownButton<int>(
              value: state.autoLockMinutes,
              items: const [
                DropdownMenuItem(value: 0, child: Text('Immediately')),
                DropdownMenuItem(value: 1, child: Text('1 minute')),
                DropdownMenuItem(value: 5, child: Text('5 minutes')),
                DropdownMenuItem(value: 15, child: Text('15 minutes')),
              ],
              onChanged: (v) async {
                if (v != null) await state.setAutoLockMinutes(v);
                setState(() {});
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.key),
            title: const Text('Change master password'),
            onTap: _changeMasterPassword,
          ),
          ListTile(
            leading: const Icon(Icons.emergency),
            title: const Text('Show recovery key'),
            subtitle: const Text('Needs master password'),
            onTap: _showRecoveryKey,
          ),
          const Divider(),
          const ListTile(
            title: Text('Autofill',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ListTile(
            leading: const Icon(Icons.auto_fix_high),
            title: Text(_autofillEnabled == true
                ? 'Autofill is on'
                : 'Turn on autofill'),
            subtitle: const Text(
              'ChabiBook can fill passwords in other apps and websites. '
              'Banking apps block autofill for your safety — copy from '
              'here instead. In Chrome, also choose "Autofill using '
              'another service" in Chrome settings.',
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
          const Divider(),
          const ListTile(
            title: Text('Backup & import',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ListTile(
            leading: const Icon(Icons.backup),
            title: const Text('Export encrypted backup'),
            subtitle: const Text('Save a locked copy of your vault'),
            onTap: _exportBackup,
          ),
          ListTile(
            leading: const Icon(Icons.restore),
            title: const Text('Restore encrypted backup'),
            subtitle: const Text('Replaces the current vault'),
            onTap: _importBackup,
          ),
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: const Text('Import from Chrome (CSV)'),
            subtitle: const Text('Chrome > Passwords > Export'),
            onTap: _importChromeCsv,
          ),
          const Divider(),
          const ListTile(
            title: Text('Look', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          ListTile(
            title: const Text('Theme'),
            trailing: DropdownButton<ThemeMode>(
              value: state.themeMode,
              items: const [
                DropdownMenuItem(
                    value: ThemeMode.system, child: Text('Phone setting')),
                DropdownMenuItem(value: ThemeMode.light, child: Text('Light')),
                DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark')),
              ],
              onChanged: (v) async {
                if (v != null) await state.setThemeMode(v);
                setState(() {});
              },
            ),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Trash'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => TrashScreen(state: state),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About ChabiBook'),
            subtitle: const Text(
              'Version 1.0.0. Offline password manager. '
              'No account, no server, no internet permission. '
              'Your vault is encrypted with Argon2id + AES-256-GCM '
              'and never leaves this phone unless you export a backup.',
            ),
          ),
        ],
      ),
    );
  }
}
