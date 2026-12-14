import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import '../../constants/theme.dart';
import '../../models/settings_model.dart';
import 'liquid_glass.dart';

class FloatingNavBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;

  const FloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
  });

  /// Builds `liquid_glass_easy`'s dual-pipeline animated morph-pill tab host when
  /// [UiSurfaceStyle.liquidGlass] is active so dragging/tapping across tabs warps
  /// the glass pill smoothly on both Impeller (iOS/macOS) and Skia (Android/Windows/Linux).
  static Widget buildLiquidGlassHost({
    required BuildContext context,
    required int currentIndex,
    required ValueChanged<int> onChanged,
    ValueChanged<int>? onReselected,
    required Widget body,
    Widget? chromeChild,
  }) {
    final mq = MediaQuery.of(context);
    final screenWidth = mq.size.width;
    final isMobile = screenWidth < 600;
    final isDesktop =
        !isMobile && (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS));
    final palette = AppColors.of(context);

    final double navWidth = isDesktop ? 260.0 : (screenWidth - 32).clamp(240.0, 310.0);
    final double navHeight = isDesktop ? 60.0 : 66.0;
    final bool useImpeller = !kIsWeb && (Platform.isIOS || Platform.isMacOS);

    final bar = LiquidGlassTabBar(
      items: const [
        LiquidGlassTabBarItem(icon: Icons.home_rounded, label: 'Home'),
        LiquidGlassTabBarItem(icon: Icons.search_rounded, label: 'Explore'),
        LiquidGlassTabBarItem(icon: Icons.history_rounded, label: 'History'),
        LiquidGlassTabBarItem(icon: Icons.tune_rounded, label: 'Settings'),
      ],
      selectedIndex: currentIndex.clamp(0, 3),
      onChanged: onChanged,
      onReselected: onReselected,
      width: navWidth,
      height: navHeight,
      margin: const EdgeInsets.only(bottom: 12),
      itemStyle: LiquidGlassTabItemStyle(
        selectedColor: Colors.white,
        unselectedColor: palette.isDark
            ? Colors.white.withValues(alpha: 0.78)
            : palette.textPrimary.withValues(alpha: 0.78),
        iconSize: isDesktop ? 19.0 : 21.0,
        underGlassIconSize: isDesktop ? 22.0 : 24.0,
        labelFontSize: 10.5,
        underGlassLabelFontSize: 10.5,
        iconLabelGap: 2.0,
      ),
      pillStyle: LiquidGlassTabPillStyle(
        mode: LiquidGlassPillMode.both,
        animated: true,
        color: AppColors.accent.withValues(alpha: 0.74),
        growHeight: 6.0,
        growWidth: 10.0,
        blur: 4.0,
        refractionIndex: 1.04,
        refractionWidth: 18.0,
        dispersion: 1.1,
      ),
      style: LiquidGlassStyle(
        shape: LiquidGlassShape.roundedRectangle(cornerRadius: navHeight / 2.0),
        specular: const LiquidGlassLight.specular(thickness: 4.0, intensity: 0.9),
        glow: const LiquidGlassLight.glow(thickness: 8.0, intensity: 0.5),
        color: palette.glassFill,
        blur: 10.0,
        refractionIndex: 1.10,
        refractionWidth: 16.0,
      ),
    );

    return bar.buildGlassPillBar(
      body: body,
      chromeChild: chromeChild,
      bottomInset: mq.padding.bottom,
      pixelRatio: 0.5,
      useSync: true,
      useImpellerBackdrop: useImpeller,
      backgroundColor: palette.background,
    );
  }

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
    final styleMode = resolveAppSurfaceStyle(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;
    final isDesktop =
        !isMobile && (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS));
    final palette = AppColors.of(context);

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

    if (styleMode == UiSurfaceStyle.liquidGlass) {
      return Center(
        child: LiquidGlassTabBar(
          items: const [
            LiquidGlassTabBarItem(icon: Icons.home_rounded, label: 'Home'),
            LiquidGlassTabBarItem(icon: Icons.search_rounded, label: 'Explore'),
            LiquidGlassTabBarItem(icon: Icons.history_rounded, label: 'History'),
            LiquidGlassTabBarItem(icon: Icons.tune_rounded, label: 'Settings'),
          ],
          selectedIndex: activeIdx,
          onChanged: widget.onTap,
          onReselected: widget.onTap,
          width: navWidth,
          height: navHeight,
          itemStyle: LiquidGlassTabItemStyle(
            selectedColor: Colors.white,
            unselectedColor: palette.isDark
                ? Colors.white.withValues(alpha: 0.78)
                : palette.textPrimary.withValues(alpha: 0.78),
            iconSize: iconSize,
            labelFontSize: fontSize,
            iconLabelGap: itemSpacing,
          ),
          pillStyle: LiquidGlassTabPillStyle(
            mode: LiquidGlassPillMode.none,
            animated: true,
            color: AppColors.accent.withValues(alpha: 0.74),
          ),
          style: LiquidGlassStyle(
            shape: LiquidGlassShape.roundedRectangle(cornerRadius: borderRadius),
            specular: const LiquidGlassLight.specular(thickness: 4.0, intensity: 0.9),
            glow: const LiquidGlassLight.glow(thickness: 8.0, intensity: 0.5),
            color: palette.glassFill,
            blur: 10.0,
            refractionIndex: 1.08,
            refractionWidth: 16.0,
          ),
        ),
      );
    }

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
