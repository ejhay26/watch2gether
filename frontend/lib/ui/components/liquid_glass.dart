import 'dart:io' show Platform;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:provider/provider.dart';
import 'package:variable_blur/variable_blur.dart';
import '../../constants/theme.dart';
import '../../models/settings_model.dart';
import '../../services/settings_service.dart';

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
          border: Border.all(
            color: palette.surfaceBorder,
            width: 1.0,
          ),
        ),
        child: child,
      );
    }

    // 3. Real Liquid Glass (liquid_glass_easy)
    if (styleMode == UiSurfaceStyle.liquidGlass) {
      final paddedChild = padding != null ? Padding(padding: padding!, child: child) : child;
      final glassShape = LiquidGlassShape.roundedRectangle(cornerRadius: borderRadius);

      if (!blurBackdrop) {
        final liteFill = Color.alphaBlend(
          palette.glassFill.withValues(alpha: palette.isDark ? 0.55 : 0.72),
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
                color: Colors.black.withValues(alpha: palette.isDark ? 0.28 : 0.08),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: LiquidGlassLite(
            shape: glassShape,
            specular: LiquidGlassLight.specular(
              thickness: 2.8,
              intensity: palette.isDark ? 0.75 : 0.90,
            ),
            glow: const LiquidGlassLight.glow(
              thickness: 6.0,
              intensity: 0.45,
            ),
            blur: 0.0,
            color: liteFill,
            child: paddedChild,
          ),
        );
      }

      final clampedSigma = blurSigma.clamp(4.0, 14.0);
      final useImpeller = !kIsWeb && (Platform.isIOS || Platform.isMacOS);
      return Container(
        width: width,
        height: height,
        margin: margin,
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: palette.isDark ? 0.38 : 0.12),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: LiquidGlassLens(
          useImpellerBackdrop: useImpeller,
          touch: interactiveFlex
              ? const LiquidGlassTouch.flexing(
                  LiquidGlassFlex(stretch: 14, lean: 0.32),
                )
              : null,
          style: LiquidGlassStyle(
            shape: glassShape,
            specular: const LiquidGlassLight.specular(
              thickness: 4.0,
              intensity: 0.95,
            ),
            glow: const LiquidGlassLight.glow(
              thickness: 8.0,
              intensity: 0.55,
            ),
            blur: clampedSigma,
            color: palette.glassFill,
            refractionIndex: 1.08,
            refractionWidth: 16.0,
            magnification: 1.02,
          ),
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
          border: Border.all(
            color: palette.glassBorder,
            width: 0.85,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: palette.isDark ? 0.28 : 0.08),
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
          filter: ui.ImageFilter.blur(sigmaX: clampedSigma, sigmaY: clampedSigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: palette.glassFill,
              borderRadius: radius,
              border: Border.all(
                color: palette.glassBorder,
                width: 0.85,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Progressive variable blur over scrollable content powered by `package:variable_blur`,
/// fading smoothly from full blur at the top into crisp sharp content below without layered seams.
class ProgressiveBlurScrollRegion extends StatelessWidget {
  final Widget child;
  final double topExtent;
  final double sigma;
  final bool? enabled;
  final Color? tintColor;

  const ProgressiveBlurScrollRegion({
    super.key,
    required this.child,
    required this.topExtent,
    this.sigma = 20.0,
    this.enabled,
    this.tintColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final styleMode = resolveAppSurfaceStyle(
      context,
      forceLiquidGlass: enabled,
    );
    final isBlurredMode = styleMode != UiSurfaceStyle.solid;
    final resolvedTint =
        tintColor ?? palette.background.withValues(alpha: palette.isDark ? 0.34 : 0.44);

    if (topExtent <= 0) {
      return RepaintBoundary(child: child);
    }

    if (!isBlurredMode || sigma <= 0) {
      return Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: child),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topExtent,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      palette.background.withValues(alpha: 0.94),
                      palette.background.withValues(alpha: 0.56),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.55, 1.0],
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
          sigma: sigma.clamp(6.0, 22.0),
          blurSides: ResponsiveBlurSides.vertical(top: topExtent),
          quality: BlurQuality.medium,
          edgeIntensity: 0.20,
          useRepaintBoundary: true,
          child: child,
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topExtent,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    scrimBase.withValues(alpha: 0.72),
                    scrimBase.withValues(alpha: 0.48),
                    scrimBase.withValues(alpha: 0.24),
                    scrimBase.withValues(alpha: 0.08),
                    Colors.transparent,
                  ],
                  stops: const [0.0, 0.30, 0.58, 0.82, 1.0],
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

  const FadedBlurAppBarBackground({
    super.key,
    this.blurSigma = 20.0,
  });

  @override
  Widget build(BuildContext context) {
    final styleMode = resolveAppSurfaceStyle(context);
    final useBlur = styleMode != UiSurfaceStyle.solid;
    final palette = AppColors.of(context);

    final scrimGradient = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: useBlur
              ? [
                  palette.background.withValues(alpha: 0.78),
                  palette.background.withValues(alpha: 0.56),
                  palette.background.withValues(alpha: 0.22),
                  Colors.transparent,
                ]
              : [
                  palette.background,
                  palette.background.withValues(alpha: 0.90),
                  palette.background.withValues(alpha: 0.45),
                  Colors.transparent,
                ],
          stops: const [0.0, 0.52, 0.82, 1.0],
        ),
      ),
    );

    if (!useBlur) {
      return scrimGradient;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxH = constraints.maxHeight.isFinite ? constraints.maxHeight : 110.0;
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
                  filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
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
    barrierLabel: barrierLabel ?? MaterialLocalizations.of(context).modalBarrierDismissLabel,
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
      contentTextStyle: TextStyle(
        color: palette.textSecondary,
        fontSize: 13.5,
      ),
      style: LiquidGlassStyle(
        shape: const LiquidGlassShape.roundedRectangle(cornerRadius: 24),
        specular: const LiquidGlassLight.specular(thickness: 4.5),
        glow: const LiquidGlassLight.glow(thickness: 8, intensity: 0.5),
        color: palette.isDark ? const Color(0x9C150C1C) : const Color(0xD8FFFFFF),
        blur: 12,
        refractionIndex: 1.09,
        refractionWidth: 16,
      ),
    );
  }

  return AlertDialog(
    backgroundColor: styleMode == UiSurfaceStyle.frosted
        ? Color.alphaBlend(palette.glassFill, palette.surfaceElevated)
        : palette.surfaceElevated,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: palette.surfaceBorder),
    ),
    icon: icon,
    title: DefaultTextStyle.merge(
      style: TextStyle(color: palette.textPrimary, fontSize: 18, fontWeight: FontWeight.bold),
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
      foregroundColor: (isPrimary || isDestructive) ? Colors.white : palette.textPrimary,
      touch: const LiquidGlassTouch.flexing(
        LiquidGlassFlex(stretch: 12, lean: 0.35),
      ),
      style: LiquidGlassButton.defaultStyle.copyWith(
        color: tint,
        blur: 4,
      ),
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
}) {
  final styleMode = resolveAppSurfaceStyle(context);
  final palette = AppColors.of(context);
  if (styleMode == UiSurfaceStyle.liquidGlass) {
    return showLiquidGlassSheet<T>(
      context: context,
      builder: builder,
      header: header,
      isScrollControlled: isScrollControlled,
      anchor: LiquidGlassSheetAnchor.floating,
      grabber: true,
      touch: const LiquidGlassTouch.flexing(LiquidGlassFlex(stretch: 10, lean: 0.25)),
      style: LiquidGlassStyle(
        shape: const LiquidGlassShape.roundedRectangle(cornerRadius: 24),
        color: palette.isDark ? const Color(0xA6130B17) : const Color(0xD8FFFFFF),
        blur: 14,
        refractionIndex: 1.08,
        refractionWidth: 16,
      ),
    );
  }

  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: styleMode == UiSurfaceStyle.frosted
        ? Color.alphaBlend(palette.glassFill, palette.surfaceElevated)
        : palette.surfaceElevated,
    isScrollControlled: isScrollControlled,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: palette.textMuted.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          if (header != null) header,
          Flexible(child: builder(ctx)),
        ],
      ),
    ),
  );
}
