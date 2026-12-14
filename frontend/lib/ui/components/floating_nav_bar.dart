import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../constants/theme.dart';
import 'liquid_glass.dart';

class FloatingNavBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const FloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  State<FloatingNavBar> createState() => _FloatingNavBarState();
}

class _FloatingNavBarState extends State<FloatingNavBar> {
  int? _pressedIndex;

  static const _items = [
    (index: 0, icon: Icons.home_rounded, label: 'Home'),
    (index: 1, icon: Icons.search_rounded, label: 'Explore'),
    (index: 2, icon: Icons.history_rounded, label: 'History'),
    (index: 3, icon: Icons.tune_rounded, label: 'Settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;
    final isDesktop = !isMobile && (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS));

    final double navWidth = isDesktop ? 260.0 : (screenWidth - 32).clamp(240.0, 310.0);
    final double navHeight = isDesktop ? 60.0 : 66.0;
    final double borderRadius = navHeight / 2.0;
    final double iconSize = isDesktop ? 19.0 : 21.0;
    const double fontSize = 10.5;
    const double itemSpacing = 2.0;
    final double pillRadius = isDesktop ? 18.0 : 22.0;
    final EdgeInsets itemMargin = isDesktop
        ? const EdgeInsets.symmetric(horizontal: 2.5, vertical: 1.5)
        : const EdgeInsets.symmetric(horizontal: 3.0, vertical: 1.5);

    final activeIdx = widget.currentIndex.clamp(0, _items.length - 1);
    final pillAlignment = Alignment(-1.0 + (2.0 * activeIdx / (_items.length - 1)), 0.0);

    return Center(
      child: SizedBox(
        width: navWidth,
        height: navHeight,
        child: LiquidGlassCard(
          borderRadius: borderRadius,
          blurSigma: 14.0,
          blurBackdrop: true,
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Fluid sliding Apple-style dark magenta indicator pill
              AnimatedAlign(
                duration: const Duration(milliseconds: 480),
                curve: AppMotion.easeOut,
                alignment: pillAlignment,
                child: FractionallySizedBox(
                  widthFactor: 1.0 / _items.length,
                  heightFactor: 1.0,
                  child: Container(
                    margin: itemMargin,
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(pillRadius),
                      border: Border.all(
                        color: AppColors.accentBright.withValues(alpha: 0.50),
                        width: 0.9,
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final item in _items)
                    _buildNavItem(
                      index: item.index,
                      icon: item.icon,
                      label: item.label,
                      iconSize: iconSize,
                      fontSize: fontSize,
                      itemSpacing: itemSpacing,
                      pillRadius: pillRadius,
                      itemMargin: itemMargin,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required String label,
    required double iconSize,
    required double fontSize,
    required double itemSpacing,
    required double pillRadius,
    required EdgeInsets itemMargin,
  }) {
    final isSelected = widget.currentIndex == index;
    final isPressed = _pressedIndex == index;
    final palette = AppColors.of(context);
    final unselectedColor = palette.isDark
        ? Colors.white.withValues(alpha: 0.78)
        : palette.textPrimary.withValues(alpha: 0.74);
    final fgShadows = (isSelected || palette.isDark) ? AppColors.frostedTextShadows : null;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressedIndex = index),
        onTapUp: (_) => setState(() => _pressedIndex = null),
        onTapCancel: () => setState(() => _pressedIndex = null),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap(index);
        },
        child: AnimatedScale(
          scale: isPressed ? 0.92 : 1.0,
          duration: AppMotion.press,
          curve: AppMotion.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: AppMotion.easeOut,
            margin: itemMargin,
            decoration: BoxDecoration(
              // Ultra-subtle tactile feedback instead of bright Material InkWell white splash
              color: isPressed
                  ? (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.05)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(pillRadius),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      icon,
                      size: iconSize,
                      color: isSelected ? Colors.white : unselectedColor,
                      shadows: fgShadows,
                    ),
                    SizedBox(height: itemSpacing),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: fontSize,
                        height: 1.1,
                        fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                        color: isSelected ? Colors.white : unselectedColor,
                        shadows: fgShadows,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
