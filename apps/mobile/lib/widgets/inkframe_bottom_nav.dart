import 'dart:math' as math;

// Keep compatibility with Flutter SDKs before Material was split out.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../theme.dart';

class InkFrameBottomNavItem {
  final IconData icon;
  final String label;

  const InkFrameBottomNavItem({
    required this.icon,
    required this.label,
  });
}

/// Four-up icon+label bar with a sliding selected pill.
class InkFrameBottomNav extends StatefulWidget {
  static const Duration switchDuration = Duration(milliseconds: 240);
  static const Key indicatorKey =
      ValueKey<String>('inkframe-bottom-nav-indicator');

  static const List<InkFrameBottomNavItem> defaultItems = [
    InkFrameBottomNavItem(icon: Icons.home_outlined, label: '首页'),
    InkFrameBottomNavItem(icon: Icons.grid_view, label: '作品'),
    InkFrameBottomNavItem(icon: Icons.bluetooth, label: '设备'),
    InkFrameBottomNavItem(icon: Icons.person_outline, label: '我的'),
  ];

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<InkFrameBottomNavItem> items;

  const InkFrameBottomNav({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.items = defaultItems,
  });

  static Key itemKey(int index) =>
      ValueKey<String>('inkframe-bottom-nav-item-$index');

  @override
  State<InkFrameBottomNav> createState() => _InkFrameBottomNavState();
}

class _InkFrameBottomNavState extends State<InkFrameBottomNav>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late double _fromIndex;
  late double _toIndex;

  @override
  void initState() {
    super.initState();
    _fromIndex = widget.selectedIndex.toDouble();
    _toIndex = widget.selectedIndex.toDouble();
    _controller = AnimationController(
      vsync: this,
      duration: InkFrameBottomNav.switchDuration,
      value: 1,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotionPreference();
  }

  @override
  void didUpdateWidget(covariant InkFrameBottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _fromIndex = _animatedIndex;
      _toIndex = widget.selectedIndex.toDouble();
      _syncMotionPreference();
      if (_controller.duration == Duration.zero) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  void _syncMotionPreference() {
    final reduce = MediaQuery.disableAnimationsOf(context);
    _controller.duration =
        reduce ? Duration.zero : InkFrameBottomNav.switchDuration;
    if (reduce) {
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _animatedIndex {
    final t = Curves.easeInOutCubic.transform(_controller.value);
    return _fromIndex + (_toIndex - _fromIndex) * t;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textScale = MediaQuery.textScalerOf(context).scale(12) / 12;
    final barHeight = 64.0 + (textScale - 1).clamp(0.0, 1.6) * 22.0;
    final idleColor = isDark ? const Color(0xFF9AA0B5) : AppTheme.muted;
    final barColor = isDark ? const Color(0xFF161822) : Colors.white;
    final pillColor =
        isDark ? const Color(0xFF2A3348) : const Color(0xCCE7F0FF);
    final borderColor =
        isDark ? const Color(0xFF2A2E3D) : const Color(0xFFEEF0F6);

    return Material(
      color: barColor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: borderColor)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: barHeight,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final count = widget.items.length;
                final itemWidth = constraints.maxWidth / count;
                final pillWidth =
                    math.min(itemWidth - 10, 78.0 * textScale.clamp(1.0, 1.5));
                final pillHeight = barHeight - 10;
                return AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final index = _animatedIndex;
                    final pillLeft =
                        index * itemWidth + (itemWidth - pillWidth) / 2;
                    return Stack(
                      children: [
                        Positioned(
                          left: pillLeft,
                          top: (barHeight - pillHeight) / 2,
                          width: pillWidth,
                          height: pillHeight,
                          child: DecoratedBox(
                            key: InkFrameBottomNav.indicatorKey,
                            decoration: BoxDecoration(
                              color: pillColor,
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < count; i++)
                              Expanded(
                                child: _InkFrameBottomNavButton(
                                  itemKey: InkFrameBottomNav.itemKey(i),
                                  item: widget.items[i],
                                  selected: i == widget.selectedIndex,
                                  selectedColor: AppTheme.blue,
                                  idleColor: idleColor,
                                  onTap: () => widget.onSelected(i),
                                ),
                              ),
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
}

class _InkFrameBottomNavButton extends StatelessWidget {
  final Key itemKey;
  final InkFrameBottomNavItem item;
  final bool selected;
  final Color selectedColor;
  final Color idleColor;
  final VoidCallback onTap;

  const _InkFrameBottomNavButton({
    required this.itemKey,
    required this.item,
    required this.selected,
    required this.selectedColor,
    required this.idleColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected ? selectedColor : idleColor;
    return Semantics(
      key: itemKey,
      button: true,
      selected: selected,
      label: item.label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(item.icon, size: 22, color: color),
                  const SizedBox(height: 3),
                  Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.1,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
