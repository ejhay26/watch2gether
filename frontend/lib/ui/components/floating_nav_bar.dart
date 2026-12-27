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
  /// the glass pill smoothly with hardware Impeller shaders on Android/iOS/macOS
  /// and Skia capture fallback on Windows/Linux.
  static Widget buildLiquidGlassHost({
    required BuildContext context,
    required int currentIndex,
    required ValueChanged<int> onChanged,
    ValueChanged<int>? onReselected,
    required Widget body,
    Widget? chromeChild,
  }) {
    return _LiquidGlassNavHost(
      currentIndex: currentIndex,
      onChanged: onChanged,
      onReselected: onReselected,
      body: body,
      chromeChild: chromeChild,
    );
  }

  @override
  State<FloatingNavBar> createState() => _FloatingNavBarState();
}

const _navItemsSpec = [
  (index: 0, icon: Icons.home_rounded, label: 'Home'),
  (index: 1, icon: Icons.search_rounded, label: 'Explore'),
  (index: 2, icon: Icons.history_rounded, label: 'History'),
  (index: 3, icon: Icons.tune_rounded, label: 'Settings'),
];

class _LiquidGlassNavHost extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onChanged;
  final ValueChanged<int>? onReselected;
  final Widget body;
  final Widget? chromeChild;

  const _LiquidGlassNavHost({
    required this.currentIndex,
    required this.onChanged,
    this.onReselected,
    required this.body,
    this.chromeChild,
  });

  @override
  State<_LiquidGlassNavHost> createState() => _LiquidGlassNavHostState();
}

class _LiquidGlassNavHostState extends State<_LiquidGlassNavHost> {
  int _bounceTick = 0;

  @override
  void didUpdateWidget(covariant _LiquidGlassNavHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex != oldWidget.currentIndex) {
      _bounceTick++;
    }
  }

  void _handleSelect(int idx) {
    setState(() => _bounceTick++);
    widget.onChanged(idx);
  }

  void _handleReselect(int idx) {
    HapticFeedback.selectionClick();
    setState(() => _bounceTick++);
    widget.onReselected?.call(idx);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final screenWidth = mq.size.width;
    final isMobile = screenWidth < 600;
    final isDesktop =
        !isMobile &&
        (!kIsWeb &&
            (Platform.isWindows || Platform.isLinux || Platform.isMacOS));
    final palette = AppColors.of(context);

    final double navWidth = isDesktop
        ? 260.0
        : (screenWidth - 32).clamp(240.0, 310.0);
    final double navHeight = isDesktop ? 60.0 : 66.0;
    final activeIdx = widget.currentIndex.clamp(0, _navItemsSpec.length - 1);

    final bar = LiquidGlassTabBar(
      items: [
        for (final item in _navItemsSpec)
          LiquidGlassTabBarItem(
            icon: item.icon,
            label: item.label,
            iconBuilder: (_, glyph) => _BouncyNavGlyph(
              tabIndex: item.index,
              icon: item.icon,
              color: glyph.color,
              size: glyph.size,
              isActiveTab: activeIdx == item.index,
              bounceTick: _bounceTick,
            ),
          ),
      ],
      selectedIndex: activeIdx,
      onChanged: _handleSelect,
      onReselected: _handleReselect,
      width: navWidth,
      height: navHeight,
      margin: const EdgeInsets.only(bottom: 12),
      swell: const LiquidGlassTabBarSwell(
        scale: 0.055,
        grip: 0.85,
        stiffness: 340,
        damping: 19,
        releaseDamping: 13,
      ),
      itemStyle: LiquidGlassTabItemStyle(
        selectedColor: palette.isDark
            ? const Color(0xFFFF7AA8)
            : AppColors.accent,
        unselectedColor: palette.isDark
            ? Colors.white.withValues(alpha: 0.88)
            : const Color(0xFF331824).withValues(alpha: 0.88),
        iconSize: isDesktop ? 19.0 : 21.0,
        underGlassIconSize: isDesktop ? 21.5 : 23.5,
        labelFontSize: 10.5,
        underGlassLabelFontSize: 10.5,
        iconLabelGap: 2.0,
      ),
      pillStyle: LiquidGlassTabPillStyle(
        mode: LiquidGlassPillMode.both,
        animated: true,
        color: Colors.white.withValues(alpha: palette.isDark ? 0.15 : 0.62),
        growHeight: 11.0,
        growWidth: 16.0,
        // Pure rim refraction (1.018) keeps focused icon & label crystal-clear and colored while
        // the dragged pill morphs into a lively clear optical glass lens around it.
        blur: 0.0,
        refractionIndex: 1.018,
        refractionWidth: 22.0,
        magnification: 1.0,
        dispersion: 1.4,
        magnifierPill: const LiquidGlassTabMagnifierPillStyle(
          enabled: true,
          magnification: 0.86,
        ),
        motion: const LiquidGlassLensMotionSpec(
          sampleWindow: 0.28,
          sensitivity: 0.00009,
          maxDeformation: 0.16,
          responseTime: 0.16,
        ),
        behavior: const LiquidGlassTabPillBehavior(
          travelDuration: 0.44,
          travelBounce: 0.26,
          liftDuration: 0.22,
          liftBounce: 0.14,
          landingWobbleStrength: 2.3,
        ),
      ),
      style: resolveAppLiquidGlassStyle(
        context,
        cornerRadius: navHeight / 2.0,
        darkTintAlpha: 0.22,
        lightTintAlpha: 0.38,
      ),
    );

    // Omit useImpellerBackdrop so hardware Impeller GPU refraction runs on Android, iOS & macOS.
    return bar.buildGlassPillBar(
      body: widget.body,
      chromeChild: widget.chromeChild,
      bottomInset: mq.padding.bottom,
      pixelRatio: (!kIsWeb && Platform.isMacOS) ? 0.35 : 0.5,
      useSync: true,
      backgroundColor: palette.background,
    );
  }
}

class _FloatingNavBarState extends State<FloatingNavBar> {
  int? _pressedIndex;
  int _bounceTick = 0;

  @override
  void didUpdateWidget(covariant FloatingNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentIndex != oldWidget.currentIndex) {
      _bounceTick++;
    }
  }

  void _onItemTap(int index) {
    HapticFeedback.selectionClick();
    setState(() => _bounceTick++);
    widget.onTap(index);
  }

  @override
  Widget build(BuildContext context) {
    final styleMode = resolveAppSurfaceStyle(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;
    final isDesktop =
        !isMobile &&
        (!kIsWeb &&
            (Platform.isWindows || Platform.isLinux || Platform.isMacOS));
    final palette = AppColors.of(context);

    final double navWidth = isDesktop
        ? 260.0
        : (screenWidth - 32).clamp(240.0, 310.0);
    final double navHeight = isDesktop ? 60.0 : 66.0;
    final double borderRadius = navHeight / 2.0;
    final double iconSize = isDesktop ? 19.0 : 21.0;
    const double fontSize = 10.5;
    const double itemSpacing = 2.0;
    final double pillRadius = (navHeight - 8.0) / 2.0;
    final EdgeInsets itemMargin = isDesktop
        ? const EdgeInsets.symmetric(horizontal: 2.5, vertical: 1.5)
        : const EdgeInsets.symmetric(horizontal: 3.0, vertical: 1.5);

    final activeIdx = widget.currentIndex.clamp(0, _navItemsSpec.length - 1);

    if (styleMode == UiSurfaceStyle.liquidGlass) {
      return Center(
        child: LiquidGlassTabBar(
          items: [
            for (final item in _navItemsSpec)
              LiquidGlassTabBarItem(
                icon: item.icon,
                label: item.label,
                iconBuilder: (_, glyph) => _BouncyNavGlyph(
                  tabIndex: item.index,
                  icon: item.icon,
                  color: glyph.color,
                  size: glyph.size,
                  isActiveTab: activeIdx == item.index,
                  bounceTick: _bounceTick,
                ),
              ),
          ],
          selectedIndex: activeIdx,
          onChanged: _onItemTap,
          onReselected: _onItemTap,
          width: navWidth,
          height: navHeight,
          itemStyle: LiquidGlassTabItemStyle(
            selectedColor: palette.isDark
                ? const Color(0xFFFF7AA8)
                : AppColors.accent,
            unselectedColor: palette.isDark
                ? Colors.white.withValues(alpha: 0.88)
                : const Color(0xFF331824).withValues(alpha: 0.86),
            iconSize: iconSize,
            labelFontSize: fontSize,
            iconLabelGap: itemSpacing,
          ),
          pillStyle: LiquidGlassTabPillStyle(
            mode: LiquidGlassPillMode.none,
            animated: true,
            color: Colors.white.withValues(alpha: palette.isDark ? 0.15 : 0.62),
            animationDuration: const Duration(milliseconds: 460),
            animationCurve: const Cubic(0.34, 1.32, 0.64, 1.0),
          ),
          style: resolveAppLiquidGlassStyle(
            context,
            cornerRadius: borderRadius,
            darkTintAlpha: 0.22,
            lightTintAlpha: 0.38,
          ),
        ),
      );
    }

    final isFrosted = styleMode == UiSurfaceStyle.frosted;
    final pillColor = isFrosted
        ? Colors.white.withValues(alpha: palette.isDark ? 0.14 : 0.62)
        : AppColors.accent.withValues(alpha: 0.92);
    final pillBorderColor = isFrosted
        ? Colors.white.withValues(alpha: palette.isDark ? 0.22 : 0.80)
        : AppColors.accentBright.withValues(alpha: 0.55);

    final pillAlignment = Alignment(
      -1.0 + (2.0 * activeIdx / (_navItemsSpec.length - 1)),
      0.0,
    );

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
              // Bouncy overshooting Apple-style oval indicator pill
              AnimatedAlign(
                duration: const Duration(milliseconds: 460),
                curve: const Cubic(0.34, 1.32, 0.64, 1.0),
                alignment: pillAlignment,
                child: FractionallySizedBox(
                  widthFactor: 1.0 / _navItemsSpec.length,
                  heightFactor: 1.0,
                  child: Container(
                    margin: itemMargin,
                    decoration: BoxDecoration(
                      color: pillColor,
                      borderRadius: BorderRadius.circular(pillRadius),
                      border: Border.all(color: pillBorderColor, width: 0.9),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final item in _navItemsSpec)
                    _buildNavItem(
                      index: item.index,
                      icon: item.icon,
                      label: item.label,
                      iconSize: iconSize,
                      fontSize: fontSize,
                      itemSpacing: itemSpacing,
                      pillRadius: pillRadius,
                      itemMargin: itemMargin,
                      isFrosted: isFrosted,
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
    required bool isFrosted,
  }) {
    final isSelected = widget.currentIndex == index;
    final isPressed = _pressedIndex == index;
    final palette = AppColors.of(context);
    final selectedFgColor = isFrosted
        ? (palette.isDark ? const Color(0xFFFF7AA8) : AppColors.accent)
        : Colors.white;
    final unselectedColor = isFrosted
        ? (palette.isDark
              ? Colors.white.withValues(alpha: 0.88)
              : palette.textPrimary.withValues(alpha: 0.84))
        : (palette.isDark
              ? Colors.white.withValues(alpha: 0.78)
              : palette.textPrimary.withValues(alpha: 0.74));
    final fgShadows = (isFrosted && isSelected)
        ? null
        : ((isSelected || palette.isDark)
              ? AppColors.frostedTextShadows
              : null);

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressedIndex = index),
        onTapUp: (_) => setState(() => _pressedIndex = null),
        onTapCancel: () => setState(() => _pressedIndex = null),
        onTap: () => _onItemTap(index),
        child: AnimatedScale(
          scale: isPressed ? 0.88 : 1.0,
          duration: AppMotion.press,
          curve: AppMotion.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: AppMotion.easeOut,
            margin: itemMargin,
            decoration: BoxDecoration(
              color: isPressed
                  ? (palette.isDark ? Colors.white : Colors.black).withValues(
                      alpha: 0.05,
                    )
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
                    _BouncyNavGlyph(
                      tabIndex: index,
                      icon: icon,
                      size: iconSize,
                      color: isSelected ? selectedFgColor : unselectedColor,
                      isActiveTab: isSelected,
                      bounceTick: _bounceTick,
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
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isSelected ? selectedFgColor : unselectedColor,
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

/// Springy icon glyph that squashes, hops upward, and kicks with tab-specific character
/// whenever its tab becomes active or is re-tapped.
class _BouncyNavGlyph extends StatefulWidget {
  final int tabIndex;
  final IconData icon;
  final Color color;
  final double size;
  final bool isActiveTab;
  final int bounceTick;
  final List<Shadow>? shadows;

  const _BouncyNavGlyph({
    required this.tabIndex,
    required this.icon,
    required this.color,
    required this.size,
    required this.isActiveTab,
    required this.bounceTick,
    this.shadows,
  });

  @override
  State<_BouncyNavGlyph> createState() => _BouncyNavGlyphState();
}

class _BouncyNavGlyphState extends State<_BouncyNavGlyph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _dyAnim;
  late Animation<double> _angleAnim;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );

    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 1.0,
          end: 0.80,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 14,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 0.80,
          end: 1.24,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 34,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 1.24,
          end: 0.94,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 24,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 0.94,
          end: 1.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 28,
      ),
    ]).animate(_controller);

    _dyAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 0.0,
          end: -4.5,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 38,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: -4.5,
          end: 0.8,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 32,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: 0.8,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 30,
      ),
    ]).animate(_controller);

    _angleAnim = _buildAngleAnimation(widget.tabIndex);
  }

  Animation<double> _buildAngleAnimation(int tabIndex) {
    final (double a1, double a2, double a3) = switch (tabIndex) {
      0 => (-0.08, 0.05, 0.0), // Home gentle rock
      1 => (-0.18, 0.14, -0.05), // Explore glass wiggle
      2 => (-0.42, 0.08, 0.0), // History rewind tick
      _ => (0.22, -0.10, 0.0), // Settings dial rock
    };
    return TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(
          begin: 0.0,
          end: a1,
        ).chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 34,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: a1,
          end: a2,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 30,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: a2,
          end: a3,
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 18,
      ),
      TweenSequenceItem(
        tween: Tween(
          begin: a3,
          end: 0.0,
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 18,
      ),
    ]).animate(_controller);
  }

  @override
  void didUpdateWidget(covariant _BouncyNavGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tabIndex != oldWidget.tabIndex) {
      _angleAnim = _buildAngleAnimation(widget.tabIndex);
    }
    final becameActive = widget.isActiveTab && !oldWidget.isActiveTab;
    final retappedActive =
        widget.isActiveTab && widget.bounceTick != oldWidget.bounceTick;
    if (becameActive || retappedActive) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(0, _dyAnim.value),
          child: Transform.rotate(
            angle: _angleAnim.value,
            child: Transform.scale(scale: _scaleAnim.value, child: child),
          ),
        );
      },
      child: Icon(
        widget.icon,
        size: widget.size,
        color: widget.color,
        shadows: widget.shadows,
      ),
    );
  }
}
