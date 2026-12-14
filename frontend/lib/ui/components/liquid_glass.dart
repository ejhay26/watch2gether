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
  final bool blurBackdrop;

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
    this.blurBackdrop = false,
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

/// Non-overlapping multi-band progressive blur over scrollable content.
/// Isolates [child] inside a [RepaintBoundary] and blurs each pixel in [topExtent]
/// at most once across 3 contiguous slices for 120fps scrolling + smooth header scrim.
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
    final isolatedChild = RepaintBoundary(child: child);

    if (topExtent <= 0) {
      return isolatedChild;
    }

    if (!isFrosted) {
      return Stack(
        fit: StackFit.expand,
        children: [
          isolatedChild,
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

    final slices = <({double topFrac, double heightFrac, double sliceSigma})>[
      (topFrac: 0.0, heightFrac: 0.52, sliceSigma: (sigma * 0.55).clamp(4.0, 12.0)),
      (topFrac: 0.52, heightFrac: 0.26, sliceSigma: (sigma * 0.25).clamp(2.0, 5.5)),
      (topFrac: 0.78, heightFrac: 0.22, sliceSigma: (sigma * 0.10).clamp(1.0, 2.2)),
    ];

    return Stack(
      fit: StackFit.expand,
      children: [
        isolatedChild,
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
                  for (final s in slices)
                    Positioned(
                      top: topExtent * s.topFrac,
                      left: 0,
                      right: 0,
                      height: topExtent * s.heightFrac,
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(
                            sigmaX: s.sliceSigma,
                            sigmaY: s.sliceSigma,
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
                        scrimBase.withValues(alpha: 0.78),
                        scrimBase.withValues(alpha: 0.58),
                        scrimBase.withValues(alpha: 0.36),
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
