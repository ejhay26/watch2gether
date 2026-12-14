import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../services/settings_service.dart';

/// Clean frosted glass container with uniform backdrop blur and neutral dark scrim
/// so foreground text & icons remain crisp even over bright poster art.
/// Falls back to a solid matte elevated surface when frosted UI is disabled.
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
    final radius = BorderRadius.circular(borderRadius);

    if (!useFrosted) {
      return Container(
        width: width,
        height: height,
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated,
          borderRadius: radius,
          border: Border.all(
            color: AppColors.surfaceBorder,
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
            color: Colors.black.withValues(alpha: 0.36),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              // High-transparency frosted obsidian scrim keeping icons & copy sharp
              color: const Color(0xFF130B17).withValues(alpha: 0.24),
              borderRadius: radius,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.14),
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

/// Single-pass Apple-style frosted blur header with a pure alpha-feather tail below.
/// Avoids multi-band BackdropFilter stacking seams while preserving crisp legibility.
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

    final scrimGradient = Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: useFrosted
              ? [
                  AppColors.background.withValues(alpha: 0.78),
                  AppColors.background.withValues(alpha: 0.56),
                  AppColors.background.withValues(alpha: 0.22),
                  Colors.transparent,
                ]
              : [
                  AppColors.background,
                  AppColors.background.withValues(alpha: 0.90),
                  AppColors.background.withValues(alpha: 0.45),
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
                  filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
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
