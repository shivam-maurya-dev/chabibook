import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Liquid Glass bottom tab bar (KharchaBook pattern): a floating
/// frosted-glass pill, content scrolls underneath, and the selected
/// tab sits in a translucent bubble that slides with an elastic
/// overshoot and stretches while travelling. Labels scale down
/// instead of hiding on small screens / large font sizes.
class LiquidGlassTab {
  const LiquidGlassTab({required this.icon, required this.label});
  final IconData icon;
  final String label;
}

const double kLiquidGlassBarHeight = 68;

/// Bottom space scrollable content needs so its last item is never
/// hidden behind the floating bar.
const double kLiquidGlassBarClearance = kLiquidGlassBarHeight + 44;

class LiquidGlassTabBar extends StatefulWidget {
  const LiquidGlassTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.tabs,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<LiquidGlassTab> tabs;

  @override
  State<LiquidGlassTabBar> createState() => _LiquidGlassTabBarState();
}

class _LiquidGlassTabBarState extends State<LiquidGlassTabBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  double _from = 0;
  double _to = 0;
  int? _pressedIndex;

  @override
  void initState() {
    super.initState();
    _from = _to = widget.selectedIndex.toDouble();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 620),
      value: 1,
    );
  }

  @override
  void didUpdateWidget(LiquidGlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != oldWidget.selectedIndex) {
      _from = _bubblePosition;
      _to = widget.selectedIndex.toDouble();
      if (MediaQuery.disableAnimationsOf(context)) {
        _from = _to;
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _bubblePosition {
    final t = Curves.elasticOut.transform(_controller.value);
    return _from + (_to - _from) * t;
  }

  double get _stretch {
    if (_controller.value >= 1) return 0;
    final distance = (_to - _from).abs();
    final peak = math.min(0.42, 0.16 + 0.13 * distance);
    return math.sin(math.pi * _controller.value) * peak;
  }

  void _tap(int index) {
    if (index != widget.selectedIndex) HapticFeedback.selectionClick();
    widget.onSelected(index);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 12 + bottomInset),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            height: kLiquidGlassBarHeight,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.7),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.14),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final tabWidth = constraints.maxWidth / widget.tabs.length;
                return AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final bubbleW = tabWidth - 10;
                    final stretch = _stretch;
                    return Stack(
                      children: [
                        Positioned(
                          left: _bubblePosition * tabWidth + 5,
                          top: 7,
                          width: bubbleW,
                          height: kLiquidGlassBarHeight - 14,
                          child: Transform.scale(
                            scaleX: 1 + stretch,
                            scaleY: 1 - stretch * 0.45,
                            child: Container(
                              decoration: BoxDecoration(
                                color: scheme.primaryContainer
                                    .withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: scheme.primary.withValues(alpha: 0.25),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < widget.tabs.length; i++)
                              Expanded(child: _tab(context, i)),
                          ],
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(BuildContext context, int index) {
    final scheme = Theme.of(context).colorScheme;
    final selected = index == widget.selectedIndex;
    final tab = widget.tabs[index];
    final color =
        selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant;
    return Semantics(
      button: true,
      selected: selected,
      label: tab.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressedIndex = index),
        onTapCancel: () => setState(() => _pressedIndex = null),
        onTapUp: (_) => setState(() => _pressedIndex = null),
        onTap: () => _tap(index),
        child: AnimatedScale(
          scale: _pressedIndex == index ? 0.9 : 1,
          duration: const Duration(milliseconds: 140),
          child: SizedBox(
            height: kLiquidGlassBarHeight,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(tab.icon, size: 23, color: color),
                const SizedBox(height: 3),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tab.label,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight:
                            selected ? FontWeight.w700 : FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
