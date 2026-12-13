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
    this.blurSigma = 18.0,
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
              // Uniform translucent dark plum scrim keeps labels solid even over white posters
              color: const Color(0xFF130B17).withValues(alpha: 0.56),
              borderRadius: radius,
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.11),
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

/// Faded frosted blur header backdrop for scrolled content passing under top AppBars.
class FadedBlurAppBarBackground extends StatelessWidget {
  final double blurSigma;

  const FadedBlurAppBarBackground({
    super.key,
    this.blurSigma = 18.0,
  });

  @override
  Widget build(BuildContext context) {
    bool useFrosted = true;
    try {
      useFrosted = Provider.of<SettingsService>(context).liquidGlass;
    } catch (_) {
      useFrosted = true;
    }

    if (!useFrosted) {
      return Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.background,
              AppColors.background.withValues(alpha: 0.88),
              Colors.transparent,
            ],
            stops: const [0.0, 0.7, 1.0],
          ),
        ),
      );
    }

    return ShaderMask(
      shaderCallback: (bounds) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Colors.white, Colors.white, Colors.transparent],
        stops: [0.0, 0.64, 1.0],
      ).createShader(bounds),
      blendMode: BlendMode.dstIn,
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppColors.background.withValues(alpha: 0.80),
                  AppColors.background.withValues(alpha: 0.44),
                  Colors.transparent,
                ],
                stops: const [0.0, 0.72, 1.0],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
