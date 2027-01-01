import 'dart:async';

import 'package:flutter/material.dart';

/// Kind of toast message. Each kind has its own icon and accent colour.
enum ToastType { success, error, warning, info }

class _ToastData {
  _ToastData({
    required this.id,
    required this.message,
    required this.type,
    required this.duration,
    required this.theme,
    required this.disableAnimations,
    this.actionLabel,
    this.onAction,
  });

  final int id;
  final String message;
  final ToastType type;
  final Duration duration;
  final ThemeData theme;
  final bool disableAnimations;
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// Animated toast that slides in from the top-right corner, shows a
/// progress bar, auto-dismisses and can be swiped away. Toasts queue
/// (at most three on screen) instead of replacing each other, and an
/// optional action such as Undo is supported. This replaces every
/// bottom SnackBar in the app. (KharchaBook pattern.)
class AppToast {
  AppToast._();

  static const int _maxVisible = 3;
  static int _nextId = 0;
  static OverlayEntry? _entry;
  static final GlobalKey<_ToastHostState> _hostKey =
      GlobalKey<_ToastHostState>();
  static final List<_ToastData> _visible = [];
  static final List<_ToastData> _queue = [];

  static void show(
    BuildContext context,
    String message, {
    ToastType type = ToastType.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
  }) {
    if (!context.mounted) return;
    final data = _ToastData(
      id: _nextId++,
      message: message,
      type: type,
      duration: duration ??
          (actionLabel != null
              ? const Duration(seconds: 5)
              : const Duration(seconds: 3)),
      theme: Theme.of(context),
      disableAnimations: MediaQuery.disableAnimationsOf(context),
      actionLabel: actionLabel,
      onAction: onAction,
    );
    if (_visible.length < _maxVisible) {
      _visible.add(data);
    } else {
      _queue.add(data);
    }
    _ensureEntry(context);
    _hostKey.currentState?.refresh();
  }

  static void success(BuildContext context, String message,
          {String? actionLabel, VoidCallback? onAction, Duration? duration}) =>
      show(context, message,
          type: ToastType.success,
          actionLabel: actionLabel,
          onAction: onAction,
          duration: duration);

  static void error(BuildContext context, String message,
          {String? actionLabel, VoidCallback? onAction, Duration? duration}) =>
      show(context, message,
          type: ToastType.error,
          actionLabel: actionLabel,
          onAction: onAction,
          duration: duration);

  static void warning(BuildContext context, String message,
          {String? actionLabel, VoidCallback? onAction, Duration? duration}) =>
      show(context, message,
          type: ToastType.warning,
          actionLabel: actionLabel,
          onAction: onAction,
          duration: duration);

  static void info(BuildContext context, String message,
          {String? actionLabel, VoidCallback? onAction, Duration? duration}) =>
      show(context, message,
          type: ToastType.info,
          actionLabel: actionLabel,
          onAction: onAction,
          duration: duration);

  /// Removes every visible and queued toast immediately.
  static void dismissAll() {
    _visible.clear();
    _queue.clear();
    _entry?.remove();
    _entry = null;
  }

  static void _ensureEntry(BuildContext context) {
    if (_entry != null) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    _entry = OverlayEntry(builder: (_) => _ToastHost(key: _hostKey));
    overlay.insert(_entry!);
  }

  static void _remove(_ToastData data) {
    _visible.remove(data);
    while (_visible.length < _maxVisible && _queue.isNotEmpty) {
      _visible.add(_queue.removeAt(0));
    }
    if (_visible.isEmpty && _queue.isEmpty) {
      _entry?.remove();
      _entry = null;
    } else {
      _hostKey.currentState?.refresh();
    }
  }
}

class _ToastHost extends StatefulWidget {
  const _ToastHost({super.key});

  @override
  State<_ToastHost> createState() => _ToastHostState();
}

class _ToastHostState extends State<_ToastHost> {
  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final width = media.size.width;
    return Positioned(
      top: media.padding.top + 10,
      right: 12,
      width: width < 420 ? width - 24 : 360,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final data in AppToast._visible)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ToastCard(
                key: ValueKey(data.id),
                data: data,
                onDone: () => AppToast._remove(data),
              ),
            ),
        ],
      ),
    );
  }
}

class _ToastCard extends StatefulWidget {
  const _ToastCard({super.key, required this.data, required this.onDone});

  final _ToastData data;
  final VoidCallback onDone;

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _timer;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.data.duration,
    )..forward();
    _timer = Timer(widget.data.duration, _dismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _dismiss() {
    if (_leaving) return;
    _leaving = true;
    widget.onDone();
  }

  (IconData, Color) get _style {
    final scheme = widget.data.theme.colorScheme;
    return switch (widget.data.type) {
      ToastType.success => (Icons.check_circle, Colors.green.shade600),
      ToastType.error => (Icons.error, scheme.error),
      ToastType.warning => (Icons.warning_amber, Colors.orange.shade700),
      ToastType.info => (Icons.info, scheme.primary),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.data.theme;
    final scheme = theme.colorScheme;
    final (icon, accent) = _style;
    final card = Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(16),
      color: scheme.surfaceContainerHigh,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.data.message,
                      softWrap: true,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (widget.data.actionLabel != null)
                    TextButton(
                      onPressed: () {
                        widget.data.onAction?.call();
                        _dismiss();
                      },
                      child: Text(widget.data.actionLabel!),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Dismiss',
                    onPressed: _dismiss,
                  ),
                ],
              ),
            ),
            AnimatedBuilder(
              animation: _controller,
              builder: (_, __) => LinearProgressIndicator(
                value: 1 - _controller.value,
                minHeight: 3,
                color: accent,
                backgroundColor: accent.withValues(alpha: 0.18),
              ),
            ),
          ],
        ),
      ),
    );
    final dismissible = Dismissible(
      key: ValueKey('toast-${widget.data.id}'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => _dismiss(),
      child: card,
    );
    if (widget.data.disableAnimations) return dismissible;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutBack,
      builder: (_, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(60 * (1 - t), -12 * (1 - t)),
          child: child,
        ),
      ),
      child: dismissible,
    );
  }
}
