import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/vault_crypto.dart';
import '../../data/native_bridge.dart';
import '../state/app_state.dart';

class StrengthMeter extends StatelessWidget {
  const StrengthMeter({super.key, required this.password});

  final String password;

  @override
  Widget build(BuildContext context) {
    final score = passwordStrengthScore(password);
    final colors = [
      Colors.red,
      Colors.orange,
      Colors.amber,
      Colors.lightGreen,
      Colors.green,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: List.generate(5, (i) {
            return Expanded(
              child: Container(
                height: 6,
                margin: EdgeInsets.only(right: i == 4 ? 0 : 4),
                decoration: BoxDecoration(
                  color: password.isEmpty
                      ? Theme.of(context).colorScheme.surfaceContainerHighest
                      : (i <= score
                          ? colors[score]
                          : Theme.of(context)
                              .colorScheme
                              .surfaceContainerHighest),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 4),
        Text(
          password.isEmpty ? '' : strengthLabel(score),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.onChanged,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String label;
  final ValueChanged<String>? onChanged;
  final bool autofocus;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: !_visible,
      autofocus: widget.autofocus,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.visiblePassword,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        labelText: widget.label,
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _visible = !_visible),
        ),
      ),
    );
  }
}

/// First launch: set master password, show recovery key, biometric opt-in.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.state});

  final AppState state;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  int _step = 0;
  bool _busy = false;
  String _recoveryKey = '';
  bool _recoverySaved = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final recovery = await widget.state.createVault(_password.text);
      setState(() {
        _recoveryKey = recovery;
        _step = 1;
      });
    } catch (e) {
      setState(() => _error = 'Could not create vault. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: _step == 0 ? _buildPasswordStep() : _buildRecoveryStep(),
        ),
      ),
    );
  }

  Widget _buildPasswordStep() {
    final score = passwordStrengthScore(_password.text);
    final canContinue = _password.text.length >= 8 &&
        score >= 2 &&
        _password.text == _confirm.text &&
        !_busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 32),
        Image.asset('assets/icon.png', width: 84, height: 84),
        const SizedBox(height: 16),
        Text('Welcome to ChabiBook',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        const Text(
          'Your passwords stay encrypted on this phone. No account, '
          'no server, no internet permission.',
        ),
        const SizedBox(height: 24),
        const Text(
          'Create a master password. This one password unlocks everything, '
          'so make it long and memorable — a phrase works best.',
        ),
        const SizedBox(height: 16),
        PasswordField(
          controller: _password,
          label: 'Master password',
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        StrengthMeter(password: _password.text),
        const SizedBox(height: 12),
        PasswordField(
          controller: _confirm,
          label: 'Confirm master password',
          onChanged: (_) => setState(() {}),
        ),
        if (_password.text.isNotEmpty && _password.text.length < 8)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Use at least 8 characters.'),
          ),
        if (_confirm.text.isNotEmpty && _password.text != _confirm.text)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Passwords do not match.'),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: canContinue ? _create : null,
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Create my vault'),
        ),
        const SizedBox(height: 12),
        const Text(
          'Important: if you forget the master password and lose the '
          'recovery key shown next, nobody can open your vault — not even us. '
          'That is what makes it safe.',
        ),
      ],
    );
  }

  Widget _buildRecoveryStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 32),
        Text('Your recovery key',
            style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        const Text(
          'Write this on paper and keep it somewhere safe at home. '
          'It can open your vault if you forget the master password. '
          'Anyone who has it can open your vault, so never share it or '
          'store it in photos/cloud.',
        ),
        const SizedBox(height: 24),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: SelectableText(
              _recoveryKey,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            await NativeBridge.copySensitive(_recoveryKey);
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                    content: Text('Copied. It will clear itself soon.')),
              );
            }
          },
          icon: const Icon(Icons.copy),
          label: const Text('Copy recovery key'),
        ),
        CheckboxListTile(
          value: _recoverySaved,
          onChanged: (v) => setState(() => _recoverySaved = v ?? false),
          title: const Text('I have written down my recovery key'),
          contentPadding: EdgeInsets.zero,
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _recoverySaved
              ? () => Navigator.of(context).pop()
              : null,
          child: const Text('Open my vault'),
        ),
      ],
    );
  }
}

/// Unlock with master password / biometric / recovery key.
class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, required this.state});

  final AppState state;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;
  int _failedAttempts = 0;
  DateTime? _lockedUntil;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometric());
  }

  @override
  void dispose() {
    _password.dispose();
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _tryBiometric() async {
    if (!widget.state.biometricEnabled) return;
    final ok = await widget.state.unlockWithBiometric();
    if (!ok && mounted) {
      setState(() => _error = 'Use your master password.');
    }
  }

  int get _waitSeconds {
    if (_lockedUntil == null) return 0;
    final remaining = _lockedUntil!.difference(DateTime.now()).inSeconds;
    return remaining > 0 ? remaining : 0;
  }

  Future<void> _unlock() async {
    if (_waitSeconds > 0) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.state.unlockWithPassword(_password.text);
      _password.clear();
    } catch (_) {
      _failedAttempts++;
      // Growing delay after repeated failures.
      if (_failedAttempts >= 3) {
        final delay = Duration(seconds: 5 * (1 << (_failedAttempts - 3)));
        _lockedUntil = DateTime.now().add(delay);
        _ticker?.cancel();
        _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
          if (mounted) setState(() {});
          if (_waitSeconds == 0) _ticker?.cancel();
        });
      }
      if (mounted) {
        setState(() => _error = 'Wrong master password. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _recoveryUnlock() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Unlock with recovery key'),
        content: TextField(
          controller: controller,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'Recovery key',
            hintText: 'XXXX-XXXX-XXXX-...',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Unlock'),
          ),
        ],
      ),
    );
    if (result == null || result.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.state.unlockWithRecovery(result.trim());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'That recovery key did not work.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _waitSeconds > 0;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 48),
              Image.asset('assets/icon.png', width: 84, height: 84),
              const SizedBox(height: 16),
              Text('ChabiBook locked',
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 24),
              PasswordField(
                controller: _password,
                label: 'Master password',
                autofocus: !widget.state.biometricEnabled,
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: (_busy || waiting) ? null : _unlock,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(waiting
                        ? 'Wait $_waitSeconds seconds'
                        : 'Unlock'),
              ),
              if (widget.state.biometricEnabled) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _tryBiometric,
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('Unlock with fingerprint'),
                ),
              ],
              const SizedBox(height: 12),
              TextButton(
                onPressed: _busy ? null : _recoveryUnlock,
                child: const Text('Forgot master password? Use recovery key'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
