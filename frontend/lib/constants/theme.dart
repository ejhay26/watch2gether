import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppPalette {
  final bool isDark;
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceBorder;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color accent;
  final Color accentMid;
  final Color accentBright;
  final Color iconMuted;
  final Color divider;
  final Color glassFill;
  final Color glassBorder;
  final Color chipFill;
  final Color chipBorder;

  const AppPalette({
    required this.isDark,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceBorder,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.accent,
    required this.accentMid,
    required this.accentBright,
    required this.iconMuted,
    required this.divider,
    required this.glassFill,
    required this.glassBorder,
    required this.chipFill,
    required this.chipBorder,
  });
}

class AppColors {
  // 60-30-10 Dark Magenta Cinema Palette
  // 60% Dominant: Deep obsidian-plum canvas
  static const Color background = Color(0xFF070509);
  static const Color surface = Color(0xFF100B13);

  // 30% Secondary: Elevated plum-slate chrome & muted text hierarchy
  static const Color surfaceElevated = Color(0xFF19111E);
  static const Color surfaceBorder = Color(0xFF2D1B35);

  // 10% Accent: Signature dark magenta (#5E0042) & legible dark-surface highlights
  static const Color accent = Color(0xFF5E0042);
  static const Color accentMid = Color(0xFF8C1668);
  static const Color accentBright = Color(0xFFC85AA8);
  static const Color accentDim = Color(0xFF3E002B);
  static const Color accentGlow = Color(0x4D5E0042);

  static const Color textPrimary = Color(0xFFF8F4FC);
  static const Color textSecondary = Color(0xFFA99DB8);
  static const Color textMuted = Color(0xFF726682);

  static const Color ratingAmber = Color(0xFFF59E0B);
  static const Color liveIndicator = Color(0xFF10B981);
  static const Color warning = Color(0xFFF59E0B);
  static const Color danger = Color(0xFFEF4444);

  // Subtle shadow keeping foreground icons & typography solid on bright frosted glass
  static const List<Shadow> frostedTextShadows = [
    Shadow(color: Color(0x8A000000), blurRadius: 5, offset: Offset(0, 1)),
  ];

  static const AppPalette darkPalette = AppPalette(
    isDark: true,
    background: background,
    surface: surface,
    surfaceElevated: surfaceElevated,
    surfaceBorder: surfaceBorder,
    textPrimary: textPrimary,
    textSecondary: textSecondary,
    textMuted: textMuted,
    accent: accent,
    accentMid: accentMid,
    accentBright: accentBright,
    iconMuted: Color(0x99FFFFFF),
    divider: Color(0x1AFFFFFF),
    glassFill: Color(0x3D130B17),
    glassBorder: Color(0x24FFFFFF),
    chipFill: Color(0xCC16101B),
    chipBorder: Color(0x1EFFFFFF),
  );

  static const AppPalette lightPalette = AppPalette(
    isDark: false,
    background: Color(0xFFF6F2F8),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEEE6F3),
    surfaceBorder: Color(0xFFDDD0E4),
    textPrimary: Color(0xFF160C1C),
    textSecondary: Color(0xFF5A4866),
    textMuted: Color(0xFF837290),
    accent: accent,
    accentMid: Color(0xFF7E115D),
    accentBright: Color(0xFF8C1668),
    iconMuted: Color(0x99160C1C),
    divider: Color(0x18160C1C),
    glassFill: Color(0x94FFFFFF),
    glassBorder: Color(0x1C160C1C),
    chipFill: Color(0xE6FFFFFF),
    chipBorder: Color(0x24160C1C),
  );

  /// Set by SettingsService while Liquid Glass is active: lifts secondary / muted text and icon
  /// contrast so copy stays readable on translucent, refractive surfaces.
  static bool glassContrast = false;

  static const AppPalette darkGlassPalette = AppPalette(
    isDark: true,
    background: background,
    surface: surface,
    surfaceElevated: surfaceElevated,
    surfaceBorder: surfaceBorder,
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFE2D8EE),
    textMuted: Color(0xFFC0B2D0),
    accent: accent,
    accentMid: accentMid,
    accentBright: Color(0xFFE27CC4),
    iconMuted: Color(0xDDFFFFFF),
    divider: Color(0x2AFFFFFF),
    glassFill: Color(0x3D130B17),
    glassBorder: Color(0x38FFFFFF),
    chipFill: Color(0xCC16101B),
    chipBorder: Color(0x30FFFFFF),
  );

  static const AppPalette lightGlassPalette = AppPalette(
    isDark: false,
    background: Color(0xFFF6F2F8),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFEEE6F3),
    surfaceBorder: Color(0xFFDDD0E4),
    textPrimary: Color(0xFF0E0612),
    textSecondary: Color(0xFF34243F),
    textMuted: Color(0xFF55446A),
    accent: accent,
    accentMid: Color(0xFF7E115D),
    accentBright: Color(0xFF7A0F58),
    iconMuted: Color(0xCC160C1C),
    divider: Color(0x24160C1C),
    glassFill: Color(0x94FFFFFF),
    glassBorder: Color(0x30160C1C),
    chipFill: Color(0xE6FFFFFF),
    chipBorder: Color(0x30160C1C),
  );

  static AppPalette of(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    if (glassContrast) return dark ? darkGlassPalette : lightGlassPalette;
    return dark ? darkPalette : lightPalette;
  }
}

class AppRadii {
  static const double sm = 10.0;
  static const double md = 14.0;
  static const double lg = 18.0;
  static const double sheet = 24.0;
  static const double pill = 999.0;
}

class AppMotion {
  // Dramatic iOS fluid motion curves with deep deceleration tails
  static const Curve easeOut = Cubic(0.16, 1.0, 0.30, 1.0);
  static const Curve easeInOut = Cubic(0.65, 0.0, 0.35, 1.0);
  static const Curve easeDrawer = Cubic(0.22, 1.0, 0.36, 1.0);

  // Slower, expressive timing specifications
  static const Duration press = Duration(milliseconds: 160);
  static const Duration fast = Duration(milliseconds: 280);
  static const Duration normal = Duration(milliseconds: 420);
  static const Duration modal = Duration(milliseconds: 480);
  static const Duration dramatic = Duration(milliseconds: 580);
}

class AnimatedPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final HitTestBehavior behavior;

  const AnimatedPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.97,
    this.behavior = HitTestBehavior.opaque,
  });

  @override
  State<AnimatedPressable> createState() => _AnimatedPressableState();
}

class _AnimatedPressableState extends State<AnimatedPressable> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: enabled ? (_) => setState(() => _isPressed = true) : null,
      onTapUp: enabled ? (_) => setState(() => _isPressed = false) : null,
      onTapCancel: enabled ? () => setState(() => _isPressed = false) : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _isPressed ? widget.pressedScale : 1.0,
        duration: AppMotion.press,
        curve: AppMotion.easeOut,
        child: widget.child,
      ),
    );
  }
}

class AppTheme {
  static ThemeData darkTheme() => _buildTheme(
        ThemeData.dark(useMaterial3: true),
        AppColors.darkPalette,
      );

  static ThemeData lightTheme() => _buildTheme(
        ThemeData.light(useMaterial3: true),
        AppColors.lightPalette,
      );

  static ThemeData _buildTheme(ThemeData base, AppPalette p) {
    final textTheme = GoogleFonts.interTextTheme(base.textTheme);

    return base.copyWith(
      scaffoldBackgroundColor: p.background,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: (p.isDark ? Colors.white : Colors.black).withValues(alpha: 0.05),
      hoverColor: (p.isDark ? Colors.white : Colors.black).withValues(alpha: 0.04),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: CupertinoPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
        },
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: p.surfaceBorder),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4.0,
        activeTrackColor: p.accentBright,
        inactiveTrackColor: (p.isDark ? Colors.white : Colors.black).withValues(alpha: 0.16),
        thumbColor: Colors.white,
        overlayColor: Colors.transparent,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7.5),
      ),
      colorScheme: p.isDark
          ? ColorScheme.dark(
              primary: p.accent,
              secondary: p.accentBright,
              surface: p.surface,
              surfaceContainerHighest: p.surfaceElevated,
              onSurface: p.textPrimary,
            )
          : ColorScheme.light(
              primary: p.accent,
              secondary: p.accentBright,
              surface: p.surface,
              surfaceContainerHighest: p.surfaceElevated,
              onSurface: p.textPrimary,
            ),
      textTheme: textTheme.copyWith(
        titleLarge: textTheme.titleLarge?.copyWith(
          color: p.textPrimary,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        titleMedium: textTheme.titleMedium?.copyWith(
          color: p.textPrimary,
          fontWeight: FontWeight.w600,
        ),
        bodyLarge: textTheme.bodyLarge?.copyWith(
          color: p.textPrimary,
        ),
        bodyMedium: textTheme.bodyMedium?.copyWith(
          color: p.textSecondary,
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: BorderSide(color: p.surfaceBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: BorderSide(color: p.surfaceBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.md),
          borderSide: BorderSide(color: p.accentMid, width: 1.5),
        ),
        hintStyle: TextStyle(color: p.textMuted),
      ),
    );
  }
}
