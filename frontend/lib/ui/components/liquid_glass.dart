import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:provider/provider.dart';
import 'package:variable_blur/variable_blur.dart';
import '../../constants/theme.dart';
import '../../models/settings_model.dart';
import '../../services/settings_service.dart';
import 'rubbery_modal_wrapper.dart';

/// Resolves the active [UiSurfaceStyle] (Solid / Frosted / Liquid Glass),
/// honoring explicit widget overrides first and falling back safely when
/// a [SettingsService] provider is not mounted in isolated tests.
UiSurfaceStyle resolveAppSurfaceStyle(
  BuildContext context, {
  UiSurfaceStyle? forceSurfaceStyle,
  bool? forceLiquidGlass,
}) {
  if (forceSurfaceStyle != null) {
    return forceSurfaceStyle;
  }
  UiSurfaceStyle providerStyle = UiSurfaceStyle.frosted;
  try {
    providerStyle = Provider.of<SettingsService>(context).surfaceStyle;
  } catch (_) {
    providerStyle = UiSurfaceStyle.frosted;
  }
  if (forceLiquidGlass != null) {
    if (!forceLiquidGlass) return UiSurfaceStyle.solid;
    return providerStyle == UiSurfaceStyle.liquidGlass
        ? UiSurfaceStyle.liquidGlass
        : UiSurfaceStyle.frosted;
  }
  return providerStyle;
}

/// Reads user-tuned Liquid Glass optical parameters from [SettingsService] with safe defaults.
({double blur, double depth, double dispersion, double magnification})
resolveAppLiquidGlassTuning(BuildContext context) {
  try {
    final s = Provider.of<SettingsService>(context);
    return (
      blur: s.liquidGlassBlur,
      depth: s.liquidGlassDepth,
      dispersion: s.liquidGlassDispersion,
      magnification: s.liquidGlassMagnification,
    );
  } catch (_) {
    return (
      blur: SettingsService.defaultLiquidGlassBlur,
      depth: SettingsService.defaultLiquidGlassDepth,
      dispersion: SettingsService.defaultLiquidGlassDispersion,
      magnification: SettingsService.defaultLiquidGlassMagnification,
    );
  }
}

/// Builds a high-depth, low-blur optical [LiquidGlassStyle] driven by live user settings.
LiquidGlassStyle resolveAppLiquidGlassStyle(
  BuildContext context, {
  required double cornerRadius,
  double blurScale = 1.0,
  double? darkTintAlpha,
  double? lightTintAlpha,
  bool includeShadow = true,
}) {
  final palette = AppColors.of(context);
  final tuning = resolveAppLiquidGlassTuning(context);
  final depth = tuning.depth.clamp(1.0, 1.5);
  final depthT = ((depth - 1.0) / 0.5).clamp(0.0, 1.0);
  final resolvedBlur = (tuning.blur * blurScale).clamp(0.0, 10.0);

  return LiquidGlassStyle(
    shape: LiquidGlassShape.continuousRoundedRectangle(
      cornerRadius: cornerRadius,
    ),
    specular: LiquidGlassLight.specular(
      thickness: 3.4 + depthT * 2.4,
      intensity: 1.0,
      angle: 39,
    ),
    glow: LiquidGlassLight.glow(
      thickness: 6.5 + depthT * 5.5,
      intensity: palette.isDark ? 0.65 : 0.55,
      angle: 129,
    ),
    blur: resolvedBlur,
    saturation: palette.isDark ? 1.35 : 1.65,
    color: palette.isDark
        ? const Color(0xFF190A10).withValues(alpha: darkTintAlpha ?? 0.24)
        : Colors.white.withValues(alpha: lightTintAlpha ?? 0.36),
    refractionIndex: depth,
    refractionWidth: 14.0 + depthT * 16.0,
    magnification: tuning.magnification.clamp(1.0, 1.15),
    dispersion: tuning.dispersion.clamp(0.0, 8.0),
    shadow: includeShadow
        ? LiquidGlassShadow(blur: 22, opacity: palette.isDark ? 0.30 : 0.14)
        : null,
  );
}

/// Returns a consistent JakiFlix frosted glass [BoxDecoration] for standalone
/// chrome pills, modals, and sheets across dark and light themes.
BoxDecoration buildFrostedSurfaceDecoration(
  AppPalette palette, {
  required double borderRadius,
  bool heavy = false,
  Color? borderColor,
}) {
  final Color fillColor = palette.isDark
      ? (heavy ? const Color(0xBD1A0810) : const Color(0x9E1C0A12))
      : (heavy ? const Color(0xCCFDF5F8) : const Color(0xB8FFFFFF));
  final Color resolvedBorder =
      borderColor ??
      (palette.isDark
          ? Colors.white.withValues(alpha: heavy ? 0.18 : 0.16)
          : Colors.white.withValues(alpha: 0.85));
  return BoxDecoration(
    color: fillColor,
    borderRadius: BorderRadius.circular(borderRadius),
    border: Border.all(color: resolvedBorder, width: 0.9),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(
          alpha: palette.isDark ? (heavy ? 0.48 : 0.28) : (heavy ? 0.16 : 0.08),
        ),
        blurRadius: heavy ? 28 : 16,
        offset: Offset(0, heavy ? 12 : 5),
      ),
    ],
  );
}

/// Multi-mode surface card supporting all 3 visual themes:
/// - **Solid**: high-contrast opaque obsidian/lavender card.
/// - **Frosted**: fast translucent backdrop/frosted fill for 120fps.
/// - **Liquid Glass**: `liquid_glass_easy` shader lens (`LiquidGlassLens` when
///   floating over live content with `blurBackdrop: true`, or shader-free lit-rim
///   `LiquidGlassLite` for dense scrollable lists).
class LiquidGlassCard extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final double blurSigma;
  final bool? forceLiquidGlass;
  final UiSurfaceStyle? forceSurfaceStyle;
  final bool blurBackdrop;
  final bool interactiveFlex;
  final bool includeShadow;

  const LiquidGlassCard({
    super.key,
    required this.child,
    this.borderRadius = 20.0,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.blurSigma = 14.0,
    this.forceLiquidGlass,
    this.forceSurfaceStyle,
    this.blurBackdrop = false,
    this.interactiveFlex = false,
    this.includeShadow = true,
  });

  @override
  Widget build(BuildContext context) {
    final styleMode = resolveAppSurfaceStyle(
      context,
      forceSurfaceStyle: forceSurfaceStyle,
      forceLiquidGlass: forceLiquidGlass,
    );
    final palette = AppColors.of(context);
    final radius = BorderRadius.circular(borderRadius);

    // 1. Classic Solid UI
    if (styleMode == UiSurfaceStyle.solid) {
      return Container(
        width: width,
        height: height,
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: radius,
          border: Border.all(color: palette.surfaceBorder, width: 1.0),
        ),
        child: child,
      );
    }

    // 3. Real Liquid Glass (liquid_glass_easy)
    if (styleMode == UiSurfaceStyle.liquidGlass) {
      final paddedChild = padding != null
          ? Padding(padding: padding!, child: child)
          : child;

      if (!blurBackdrop) {
        final tuning = resolveAppLiquidGlassTuning(context);
        final depthT = ((tuning.depth - 1.0) / 0.5).clamp(0.0, 1.0);
        final liteFill = Color.alphaBlend(
          palette.glassFill.withValues(alpha: palette.isDark ? 0.52 : 0.68),
          palette.surface,
        );
        return Container(
          width: width,
          height: height,
          margin: margin,
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: palette.isDark ? 0.28 : 0.08,
                ),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: LiquidGlassLite(
            shape: LiquidGlassShape.continuousRoundedRectangle(
              cornerRadius: borderRadius,
            ),
            specular: LiquidGlassLight.specular(
              thickness: 3.0 + depthT * 1.8,
              intensity: palette.isDark ? 0.85 : 0.95,
            ),
            glow: LiquidGlassLight.glow(
              thickness: 6.5 + depthT * 3.5,
              intensity: 0.52,
            ),
            blur: 0.0,
            color: liteFill,
            child: paddedChild,
          ),
        );
      }

      // Omit useImpellerBackdrop so Impeller hardware shader runs natively on Android, iOS & macOS.
      final glassStyle = resolveAppLiquidGlassStyle(
        context,
        cornerRadius: borderRadius,
        includeShadow: includeShadow,
      );
      return Container(
        width: width,
        height: height,
        margin: margin,
        child: LiquidGlassLens(
          touch: interactiveFlex
              ? const LiquidGlassTouch.flexing(
                  LiquidGlassFlex(stretch: 14, lean: 0.32),
                )
              : null,
          style: glassStyle,
          child: paddedChild,
        ),
      );
    }

    // 2. Frosted UI (fast 120fps translucent frost + opt-in blur)
    if (!blurBackdrop) {
      final frostedFill = Color.alphaBlend(palette.glassFill, palette.surface);
      return Container(
        width: width,
        height: height,
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: frostedFill,
          borderRadius: radius,
          border: Border.all(color: palette.glassBorder, width: 0.85),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: palette.isDark ? 0.28 : 0.08,
              ),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: child,
      );
    }

    final clampedSigma = blurSigma.clamp(0.0, 16.0);
    return Container(
      width: width,
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.36 : 0.10),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: clampedSigma,
            sigmaY: clampedSigma,
          ),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: palette.glassFill,
              borderRadius: radius,
              border: Border.all(color: palette.glassBorder, width: 0.85),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Compact poster age-rating pill shown in card top-right corners so users see `16+` / `18+`
/// before opening details. Returns `null` when [ageRating] is absent.
Widget? buildAgeRatingBadge(String? ageRating) {
  final raw = (ageRating ?? '').trim();
  if (raw.isEmpty) return null;
  final upper = raw.toUpperCase();
  final isMature =
      upper.contains('16') ||
      upper.contains('18') ||
      upper == 'R' ||
      upper == 'NC-17' ||
      upper == 'TV-MA';
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.78),
      borderRadius: BorderRadius.circular(AppRadii.pill),
      border: Border.all(
        color: isMature
            ? const Color(0xFFE11D48).withValues(alpha: 0.85)
            : Colors.white.withValues(alpha: 0.28),
        width: 0.9,
      ),
    ),
    child: Text(
      raw,
      style: TextStyle(
        color: isMature ? const Color(0xFFFFB4C4) : Colors.white,
        fontSize: 9.5,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.2,
      ),
    ),
  );
}

/// Progressive variable blur over scrollable content powered by `package:variable_blur`,
/// fading smoothly from full blur at the top into crisp sharp content below without layered seams.
class ProgressiveBlurScrollRegion extends StatefulWidget {
  final Widget child;
  final double topExtent;
  final double sigma;
  final double edgeIntensity;
  final bool? enabled;
  final Color? tintColor;

  const ProgressiveBlurScrollRegion({
    super.key,
    required this.child,
    required this.topExtent,
    this.sigma = 18.0,
    this.edgeIntensity = 0.085,
    this.enabled,
    this.tintColor,
  });

  @override
  State<ProgressiveBlurScrollRegion> createState() =>
      _ProgressiveBlurScrollRegionState();
}

class _ProgressiveBlurScrollRegionState
    extends State<ProgressiveBlurScrollRegion> {
  final GlobalKey _childKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final styleMode = resolveAppSurfaceStyle(
      context,
      forceLiquidGlass: widget.enabled,
    );
    final isBlurredMode = styleMode != UiSurfaceStyle.solid;
    final resolvedTint =
        widget.tintColor ??
        palette.background.withValues(alpha: palette.isDark ? 0.34 : 0.44);

    // Keep child keyed identically across style toggles so scroll position never resets.
    final Widget preservedChild = KeyedSubtree(
      key: _childKey,
      child: widget.child,
    );

    if (widget.topExtent <= 0) {
      return RepaintBoundary(child: preservedChild);
    }

    if (!isBlurredMode || widget.sigma <= 0) {
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: preservedChild),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: widget.topExtent,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: palette.background,
                  border: Border(
                    bottom: BorderSide(
                      color: palette.surfaceBorder.withValues(alpha: 0.78),
                      width: 0.8,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    final scrimBase = Color.alphaBlend(
      resolvedTint.withValues(alpha: (resolvedTint.a * 0.45).clamp(0.0, 0.45)),
      palette.background,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        VariableBlur(
          sigma: widget.sigma.clamp(6.0, 36.0),
          blurSides: ResponsiveBlurSides.vertical(top: widget.topExtent),
          quality: BlurQuality.low,
          edgeIntensity: widget.edgeIntensity.clamp(0.02, 0.35),
          useRepaintBoundary: true,
          child: preservedChild,
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: widget.topExtent,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    scrimBase.withValues(alpha: 0.84),
                    scrimBase.withValues(alpha: 0.52),
                    scrimBase.withValues(alpha: 0.16),
                    scrimBase.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.36, 0.70, 1.0],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Standalone smooth header blur backdrop fallback for widgets outside scroll regions.
class FadedBlurAppBarBackground extends StatelessWidget {
  final double blurSigma;

  const FadedBlurAppBarBackground({super.key, this.blurSigma = 20.0});

  @override
  Widget build(BuildContext context) {
    final styleMode = resolveAppSurfaceStyle(context);
    final useBlur = styleMode != UiSurfaceStyle.solid;
    final palette = AppColors.of(context);

    if (!useBlur) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: palette.background,
          border: Border(
            bottom: BorderSide(
              color: palette.surfaceBorder.withValues(alpha: 0.78),
              width: 0.8,
            ),
          ),
        ),
      );
    }

    final scrimGradient = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            palette.background.withValues(alpha: 0.78),
            palette.background.withValues(alpha: 0.56),
            palette.background.withValues(alpha: 0.22),
            palette.background.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.52, 0.82, 1.0],
        ),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 110.0;
        final fadeTail = (maxH * 0.22).clamp(6.0, 18.0);
        final blurHeight = (maxH - fadeTail).clamp(0.0, maxH);

        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: blurHeight,
              child: ClipRect(
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(
                    sigmaX: blurSigma,
                    sigmaY: blurSigma,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            scrimGradient,
          ],
        );
      },
    );
  }
}

/// Presents dialogs using `liquid_glass_easy`'s scale-condensing `showLiquidGlassDialog`
/// when UI Surface Style is set to Liquid Glass, or an Apple-eased modal transition otherwise.
Future<T?> showAppGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
}) {
  final styleMode = resolveAppSurfaceStyle(context);
  final effectiveBarrier = barrierColor ?? Colors.black.withValues(alpha: 0.72);
  if (styleMode == UiSurfaceStyle.liquidGlass) {
    return showLiquidGlassDialog<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      barrierColor: effectiveBarrier,
      barrierLabel: barrierLabel,
      useSafeArea: useSafeArea,
      transitionDuration: AppMotion.modal,
      transitionCurve: AppMotion.easeOut,
    );
  }

  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: effectiveBarrier,
    barrierLabel:
        barrierLabel ??
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
    transitionDuration: AppMotion.modal,
    pageBuilder: (ctx, _, __) {
      final page = builder(ctx);
      return useSafeArea ? SafeArea(child: page) : page;
    },
    transitionBuilder: (ctx, anim, _, child) {
      final curve = CurvedAnimation(parent: anim, curve: AppMotion.easeOut);
      return ScaleTransition(
        scale: Tween<double>(begin: 0.92, end: 1.0).animate(curve),
        child: FadeTransition(opacity: curve, child: child),
      );
    },
  );
}

/// Builds an adaptive alert dialog across Solid, Frosted, and `LiquidGlassAlertDialog`.
Widget buildAppAlertDialog({
  required BuildContext context,
  Widget? icon,
  required Widget title,
  required Widget content,
  required List<Widget> actions,
  double width = 380.0,
}) {
  final styleMode = resolveAppSurfaceStyle(context);
  final palette = AppColors.of(context);

  if (styleMode == UiSurfaceStyle.liquidGlass) {
    return LiquidGlassAlertDialog(
      icon: icon,
      title: title,
      content: content,
      actions: actions,
      width: width,
      titleTextStyle: TextStyle(
        color: palette.textPrimary,
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
      contentTextStyle: TextStyle(color: palette.textSecondary, fontSize: 13.5),
      style: resolveAppLiquidGlassStyle(
        context,
        cornerRadius: 26,
        darkTintAlpha: 0.34,
        lightTintAlpha: 0.48,
      ),
    );
  }

  if (styleMode == UiSurfaceStyle.frosted) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide.none,
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 22.0, sigmaY: 22.0),
            child: Container(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
              decoration: buildFrostedSurfaceDecoration(
                palette,
                borderRadius: 24,
                heavy: true,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (icon != null) ...[
                    Center(child: icon),
                    const SizedBox(height: 12),
                  ],
                  DefaultTextStyle.merge(
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      decoration: TextDecoration.none,
                    ),
                    child: title,
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: 13.5,
                        decoration: TextDecoration.none,
                      ),
                      child: content,
                    ),
                  ),
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    OverflowBar(
                      alignment: MainAxisAlignment.end,
                      spacing: 8,
                      overflowSpacing: 8,
                      children: actions,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  return AlertDialog(
    backgroundColor: palette.surfaceElevated,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: palette.surfaceBorder),
    ),
    icon: icon,
    title: DefaultTextStyle.merge(
      style: TextStyle(
        color: palette.textPrimary,
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
      child: title,
    ),
    content: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: palette.textSecondary, fontSize: 13.5),
        child: content,
      ),
    ),
    actions: actions,
  );
}

/// Builds a custom modal dialog surface using [LiquidGlassDialog] in Liquid Glass mode
/// or a matching Frosted / Solid elevated card in the other modes.
Widget buildAppGlassDialogContainer({
  required BuildContext context,
  required Widget child,
  double width = 440.0,
  EdgeInsetsGeometry padding = const EdgeInsets.all(20),
  double borderRadius = 26.0,
}) {
  final styleMode = resolveAppSurfaceStyle(context);
  final palette = AppColors.of(context);

  if (styleMode == UiSurfaceStyle.liquidGlass) {
    return LiquidGlassDialog(
      width: width,
      padding: padding,
      style: resolveAppLiquidGlassStyle(
        context,
        cornerRadius: borderRadius,
        darkTintAlpha: 0.34,
        lightTintAlpha: 0.48,
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(
          color: palette.textPrimary,
          decoration: TextDecoration.none,
        ),
        child: child,
      ),
    );
  }

  if (styleMode == UiSurfaceStyle.frosted) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(borderRadius),
        side: BorderSide.none,
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 22.0, sigmaY: 22.0),
            child: Container(
              width: width,
              padding: padding,
              decoration: buildFrostedSurfaceDecoration(
                palette,
                borderRadius: borderRadius,
                heavy: true,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  return Dialog(
    backgroundColor: Colors.transparent,
    elevation: 0,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(borderRadius),
      side: BorderSide.none,
    ),
    insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width),
      child: Container(
        width: width,
        padding: padding,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: palette.surfaceBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: palette.isDark ? 0.72 : 0.18,
              ),
              blurRadius: 34,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: child,
      ),
    ),
  );
}

/// Adaptive dialog action button — renders flex-deforming `LiquidGlassButton` in Liquid Glass mode.
Widget buildAppDialogAction({
  required BuildContext context,
  required String label,
  required VoidCallback? onPressed,
  bool isPrimary = false,
  bool isDestructive = false,
  IconData? icon,
}) {
  final styleMode = resolveAppSurfaceStyle(context);
  final palette = AppColors.of(context);

  if (styleMode == UiSurfaceStyle.liquidGlass) {
    final tint = isDestructive
        ? Colors.redAccent.withValues(alpha: 0.65)
        : (isPrimary
              ? AppColors.accent.withValues(alpha: 0.85)
              : (palette.isDark
                    ? Colors.white.withValues(alpha: 0.14)
                    : Colors.black.withValues(alpha: 0.08)));
    return LiquidGlassButton(
      label: label,
      icon: icon,
      height: 40,
      fontSize: 13.5,
      foregroundColor: (isPrimary || isDestructive)
          ? Colors.white
          : palette.textPrimary,
      touch: const LiquidGlassTouch.flexing(
        LiquidGlassFlex(stretch: 12, lean: 0.35),
      ),
      style: LiquidGlassButton.defaultStyle.copyWith(color: tint, blur: 4),
      onPressed: onPressed,
    );
  }

  if (isPrimary || isDestructive) {
    final bg = isDestructive ? Colors.redAccent : AppColors.accent;
    final btnStyle = ElevatedButton.styleFrom(
      backgroundColor: bg,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    );
    if (icon != null) {
      return ElevatedButton.icon(
        style: btnStyle,
        onPressed: onPressed,
        icon: Icon(icon, size: 17),
        label: Text(label),
      );
    }
    return ElevatedButton(
      style: btnStyle,
      onPressed: onPressed,
      child: Text(label),
    );
  }

  return TextButton(
    onPressed: onPressed,
    child: Text(label, style: TextStyle(color: palette.textSecondary)),
  );
}

/// Presents a bottom sheet as floating `LiquidGlassSheet` when Liquid Glass UI is enabled.
Future<T?> showAppGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  Widget? header,
  bool isScrollControlled = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool grabber = true,
  EdgeInsetsGeometry padding = const EdgeInsets.fromLTRB(20, 4, 20, 20),
  LiquidGlassSheetAnchor anchor = LiquidGlassSheetAnchor.floating,
  Color? barrierColor,
}) {
  final styleMode = resolveAppSurfaceStyle(context);
  final palette = AppColors.of(context);
  if (styleMode == UiSurfaceStyle.liquidGlass) {
    return showLiquidGlassSheet<T>(
      context: context,
      builder: builder,
      header: header,
      isScrollControlled: isScrollControlled,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      anchor: anchor,
      grabber: grabber,
      grabberColor: palette.textMuted.withValues(alpha: 0.45),
      foregroundColor: palette.textPrimary,
      padding: padding,
      barrierColor: barrierColor,
      touch: const LiquidGlassTouch.flexing(
        LiquidGlassFlex(stretch: 8, lean: 0.18),
      ),
      style: resolveAppLiquidGlassStyle(
        context,
        cornerRadius: 28,
        darkTintAlpha: 0.34,
        lightTintAlpha: 0.48,
      ),
    );
  }

  if (styleMode == UiSurfaceStyle.frosted) {
    const topRadius = BorderRadius.vertical(top: Radius.circular(26));
    return showModalBottomSheet<T>(
      context: context,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: barrierColor,
      isScrollControlled: isScrollControlled,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      shape: const RoundedRectangleBorder(borderRadius: topRadius),
      builder: (ctx) {
        final ctxPalette = AppColors.of(ctx);
        return RubberyPullModal(
          onPullDismiss: isDismissible
              ? () => Navigator.of(ctx).maybePop()
              : null,
          child: ClipRRect(
            borderRadius: topRadius,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 22.0, sigmaY: 22.0),
              child: Container(
                decoration: BoxDecoration(
                  color: ctxPalette.isDark
                      ? const Color(0xBD1A0810)
                      : const Color(0xD4FDF5F8),
                  borderRadius: topRadius,
                  border: Border(
                    top: BorderSide(
                      color: ctxPalette.isDark
                          ? Colors.white.withValues(alpha: 0.18)
                          : Colors.white.withValues(alpha: 0.88),
                      width: 0.9,
                    ),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (grabber) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: ctxPalette.textMuted.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ],
                      if (header != null) header,
                      Flexible(
                        child: Padding(padding: padding, child: builder(ctx)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: barrierColor,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => RubberyPullModal(
      onPullDismiss: isDismissible ? () => Navigator.of(ctx).maybePop() : null,
      child: Container(
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (grabber) ...[
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.textMuted.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
              if (header != null) header,
              Flexible(
                child: Padding(padding: padding, child: builder(ctx)),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Floating circular Back-to-Top button rendered in Liquid Glass (unmounted when hidden so zero
/// GPU backdrop work occurs at rest, and never wrapped in `Opacity`).
class BackToTopGlassButton extends StatefulWidget {
  final bool visible;
  final VoidCallback onPressed;

  const BackToTopGlassButton({
    super.key,
    required this.visible,
    required this.onPressed,
  });

  @override
  State<BackToTopGlassButton> createState() => _BackToTopGlassButtonState();
}

class _BackToTopGlassButtonState extends State<BackToTopGlassButton> {
  bool _mounted = false;

  @override
  void initState() {
    super.initState();
    _mounted = widget.visible;
  }

  @override
  void didUpdateWidget(covariant BackToTopGlassButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible && !_mounted) {
      _mounted = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible && !_mounted) {
      return const SizedBox.shrink();
    }
    final palette = AppColors.of(context);
    final styleMode = resolveAppSurfaceStyle(context);

    return AnimatedSlide(
      offset: widget.visible ? Offset.zero : const Offset(0.0, 1.4),
      duration: const Duration(milliseconds: 300),
      curve: widget.visible ? Curves.easeOutBack : Curves.easeInCubic,
      onEnd: () {
        if (mounted && !widget.visible && _mounted) {
          setState(() => _mounted = false);
        }
      },
      child: AnimatedScale(
        scale: widget.visible ? 1.0 : 0.65,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        child: IgnorePointer(
          ignoring: !widget.visible,
          child: Semantics(
            button: true,
            label: 'Back to top',
            child: AnimatedPressable(
              pressedScale: 0.9,
              onTap: widget.onPressed,
              child: LiquidGlassCard(
                width: 46,
                height: 46,
                borderRadius: 23,
                blurBackdrop: true,
                interactiveFlex: true,
                includeShadow: styleMode != UiSurfaceStyle.liquidGlass,
                child: Center(
                  child: Icon(
                    Icons.keyboard_arrow_up_rounded,
                    size: 26,
                    color: palette.isDark ? Colors.white : palette.textPrimary,
                    shadows: palette.isDark
                        ? AppColors.frostedTextShadows
                        : null,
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
