import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/vault_crypto.dart';
import '../../data/native_bridge.dart';
import '../state/app_state.dart';
import '../widgets/app_toast.dart';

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

/// Animated lock header for the unlock / onboarding screens:
/// a shield badge that gently pulses, with domino-style tiles
/// underneath that flip up one by one as the master password is
/// typed, and a shake when an attempt fails.
class LockHeader extends StatefulWidget {
  const LockHeader({
    super.key,
    required this.typedLength,
    required this.shakeCount,
    this.unlockedIcon = false,
  });

  final int typedLength;
  final int shakeCount;
  final bool unlockedIcon;

  @override
  State<LockHeader> createState() => _LockHeaderState();
}

class _LockHeaderState extends State<LockHeader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tiles = math.min(widget.typedLength, 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TweenAnimationBuilder<double>(
          key: ValueKey(widget.shakeCount),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 450),
          builder: (context, t, child) {
            final shake = widget.shakeCount == 0
                ? 0.0
                : math.sin(t * math.pi * 4) * 10 * (1 - t);
            return Transform.translate(offset: Offset(shake, 0), child: child);
          },
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, child) {
              final glow = MediaQuery.disableAnimationsOf(context)
                  ? 0.25
                  : 0.15 + 0.2 * _pulse.value;
              return Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [scheme.primary, scheme.tertiary],
                  ),
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: glow),
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: child,
              );
            },
            child: Icon(
              widget.unlockedIcon ? Icons.lock_open : Icons.shield,
              size: 48,
              color: scheme.onPrimary,
            ),
          ),
        ),
        const SizedBox(height: 18),
        // Domino tiles: one flips up per typed character (max 12).
        SizedBox(
          height: 26,
          child: Row(
            children: [
              for (var i = 0; i < 12; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    width: 14,
                    height: i < tiles ? 24 : 10,
                    decoration: BoxDecoration(
                      color: i < tiles
                          ? scheme.primary
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Recovery key text that always wraps fully — never clipped —
/// on small screens and large font sizes.
class RecoveryKeyText extends StatelessWidget {
  const RecoveryKeyText({super.key, required this.text, this.fontSize = 20});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return SelectableText(
      text,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.2,
        height: 1.45,
        fontFamily: 'monospace',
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
        LockHeader(typedLength: _password.text.length, shakeCount: 0),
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
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: canContinue ? _create : null,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Create my vault', softWrap: true),
          ),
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
            child: RecoveryKeyText(text: _recoveryKey, fontSize: 21),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            await NativeBridge.copySensitive(_recoveryKey);
            if (mounted) {
              AppToast.success(context, 'Copied. It will clear itself soon.');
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
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed:
                _recoverySaved ? () => Navigator.of(context).pop() : null,
            child: const Text('Open my vault', softWrap: true),
          ),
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
  int _shakeCount = 0;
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
        setState(() {
          _error = 'Wrong master password. Try again.';
          _shakeCount++;
        });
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
        title: const Text('Unlock with recovery key', softWrap: true),
        content: SingleChildScrollView(
          child: TextField(
            controller: controller,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Recovery key',
              hintText: 'XXXX-XXXX-XXXX-...',
            ),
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
              LockHeader(
                typedLength: _password.text.length,
                shakeCount: _shakeCount,
              ),
              const SizedBox(height: 16),
              Text('ChabiBook locked',
                  softWrap: true,
                  style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 8),
              const Text(
                'Enter your master password to open your vault.',
                softWrap: true,
              ),
              const SizedBox(height: 24),
              PasswordField(
                controller: _password,
                label: 'Master password',
                autofocus: !widget.state.biometricEnabled,
                onChanged: (_) => setState(() {}),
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
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: (_busy || waiting) ? null : _unlock,
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          waiting ? 'Wait $_waitSeconds seconds' : 'Unlock',
                          softWrap: true,
                        ),
                ),
              ),
              if (widget.state.biometricEnabled) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _tryBiometric,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Unlock with fingerprint',
                        softWrap: true, textAlign: TextAlign.center),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : _recoveryUnlock,
                  child: const Text(
                    'Forgot master password? Use recovery key',
                    softWrap: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
