import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../services/settings_service.dart';

/// Clean frosted glass container with uniform backdrop blur and theme-adaptive scrim
/// so foreground text & icons remain crisp across Dark and Light surfaces.
class LiquidGlassCard extends StatelessWidget {
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final double blurSigma;
  final bool? forceLiquidGlass;

  const LiquidGlassCard({
    super.key,
    required this.child,
    this.borderRadius = 20.0,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.blurSigma = 24.0,
    this.forceLiquidGlass,
  });

  bool _resolveFrosted(BuildContext context) {
    if (forceLiquidGlass != null) {
      return forceLiquidGlass!;
    }
    try {
      return Provider.of<SettingsService>(context).liquidGlass;
    } catch (_) {
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final useFrosted = _resolveFrosted(context);
    final palette = AppColors.of(context);
    final radius = BorderRadius.circular(borderRadius);

    if (!useFrosted) {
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

    return Container(
      width: width,
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.36 : 0.10),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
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

/// Seamless top progressive blur over scrollable content.
/// Keeps [child] untouched in the compositor layer tree and overlays a progressive
/// multi-step top-anchored Gaussian feather plus soft 6-stop header scrim.
class ProgressiveBlurScrollRegion extends StatelessWidget {
  final Widget child;
  final double topExtent;
  final double sigma;
  final bool? enabled;
  final Color? tintColor;

  static const List<double> _heightFractions = [
    1.0,
    0.88,
    0.76,
    0.64,
    0.52,
    0.40,
    0.28,
    0.16,
  ];

  static const List<double> _sigmaWeights = [
    0.03,
    0.05,
    0.08,
    0.11,
    0.14,
    0.17,
    0.20,
    0.22,
  ];

  const ProgressiveBlurScrollRegion({
    super.key,
    required this.child,
    required this.topExtent,
    this.sigma = 22.0,
    this.enabled,
    this.tintColor,
  });

  bool _resolveFrosted(BuildContext context) {
    if (enabled != null) return enabled!;
    try {
      return Provider.of<SettingsService>(context).liquidGlass;
    } catch (_) {
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final isFrosted = _resolveFrosted(context);
    final resolvedTint = tintColor ?? palette.background.withValues(alpha: palette.isDark ? 0.34 : 0.44);

    if (topExtent <= 0) {
      return child;
    }

    if (!isFrosted) {
      return Stack(
        fit: StackFit.expand,
        children: [
          child,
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
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: topExtent,
          child: IgnorePointer(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (sigma > 0)
                  for (int i = 0; i < _heightFractions.length; i++)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: topExtent * _heightFractions[i],
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(
                            sigmaX: i == 0
                                ? (sigma * _sigmaWeights[i]).clamp(0.5, sigma)
                                : sigma * _sigmaWeights[i],
                            sigmaY: i == 0
                                ? (sigma * _sigmaWeights[i]).clamp(0.5, sigma)
                                : sigma * _sigmaWeights[i],
                            tileMode: TileMode.mirror,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        scrimBase.withValues(alpha: 0.76),
                        scrimBase.withValues(alpha: 0.56),
                        scrimBase.withValues(alpha: 0.34),
                        scrimBase.withValues(alpha: 0.16),
                        scrimBase.withValues(alpha: 0.05),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.26, 0.50, 0.72, 0.88, 1.0],
                    ),
                  ),
                ),
              ],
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
    this.blurSigma = 24.0,
  });

  @override
  Widget build(BuildContext context) {
    bool useFrosted = true;
    try {
      useFrosted = Provider.of<SettingsService>(context).liquidGlass;
    } catch (_) {
      useFrosted = true;
    }
    final palette = AppColors.of(context);

    final scrimGradient = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: useFrosted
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

    if (!useFrosted) {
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
