import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Staggered fade + rise entrance for list cards (KharchaBook Appear).
class Appear extends StatelessWidget {
  const Appear({super.key, this.index = 0, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final capped = index > 10 ? 10 : index;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + capped * 60),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateX((1 - t) * 0.3)
            ..translateByDouble(0, 24 * (1 - t), 0, 1),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

class SwipeAction {
  const SwipeAction({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;
}

/// Partial swipe (KharchaBook pattern): dragging the card LEFT
/// reveals [actions] on the right while the card stays visible —
/// never a full dismiss. Dragging back right (or tapping the open
/// card) closes it. Actions flip in one by one with a stagger.
class SwipeActionRow extends StatefulWidget {
  const SwipeActionRow({
    super.key,
    required this.child,
    required this.actions,
  });

  final Widget child;
  final List<SwipeAction> actions;

  @override
  State<SwipeActionRow> createState() => _SwipeActionRowState();
}

class _SwipeActionRowState extends State<SwipeActionRow>
    with SingleTickerProviderStateMixin {
  static const _actionWidth = 68.0;
  double get _openWidth => widget.actions.length * _actionWidth + 12;

  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  bool get _open => _controller.value > 0.5;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _settle(bool open) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = open ? 1 : 0;
    } else if (open) {
      _controller.animateTo(1, curve: Curves.easeOutBack);
    } else {
      _controller.animateTo(0, curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final offset = -_openWidth * _controller.value;
        return Stack(
          children: [
            if (_controller.value > 0)
              Positioned.fill(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    for (var i = 0; i < widget.actions.length; i++)
                      _actionButton(widget.actions[i], i),
                    const SizedBox(width: 12),
                  ],
                ),
              ),
            Transform.translate(
              offset: Offset(offset, 0),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (details) {
                  final delta = -details.delta.dx / _openWidth;
                  _controller.value =
                      (_controller.value + delta).clamp(0.0, 1.0);
                },
                onHorizontalDragEnd: (details) {
                  final velocity = details.primaryVelocity ?? 0;
                  if (velocity < -250) {
                    HapticFeedback.selectionClick();
                    _settle(true);
                  } else if (velocity > 250) {
                    _settle(false);
                  } else {
                    _settle(_open);
                  }
                },
                onTap: _open ? () => _settle(false) : null,
                child: AbsorbPointer(
                  absorbing: _open,
                  child: widget.child,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _actionButton(SwipeAction action, int index) {
    final local = ((_controller.value - index * 0.18) / 0.6).clamp(0.0, 1.0);
    return SizedBox(
      width: _actionWidth,
      child: Center(
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.002)
            ..rotateY((1 - local) * 1.2)
            ..scaleByDouble(0.6 + 0.4 * local, 0.6 + 0.4 * local, 1, 1),
          child: Opacity(
            opacity: local,
            child: Material(
              color: action.background,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () {
                  _settle(false);
                  action.onTap();
                },
                child: SizedBox(
                  width: 60,
                  height: 60,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(action.icon, color: action.foreground, size: 22),
                      const SizedBox(height: 2),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            action.label,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              color: action.foreground,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
