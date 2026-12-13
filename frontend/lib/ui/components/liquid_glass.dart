import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../services/settings_service.dart';

/// Port of Convx's optical liquid-glass recipe (`GlassEffect.kt` + `GlassTintTokens.kt`):
/// - Backdrop vibrancy saturation boost (1.70x) composed beneath Gaussian blur
/// - White-lift translucent surface tint blended over dark obsidian backing
/// - Directional 45-degree specular rim ("pluck" edge highlight) + outer dark rim
/// Responds live to [SettingsService.liquidGlass]; falls back to flat matte surface when disabled.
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
    this.blurSigma = 12.0,
    this.forceLiquidGlass,
  });

  // Convx GlassTintTokens.NavBarSaturationDark = 1.70f luminance-preserving Rec.709 saturation matrix.
  static List<double> _saturationMatrix(double sat) {
    final invSat = 1.0 - sat;
    const rLum = 0.2126;
    const gLum = 0.7152;
    const bLum = 0.0722;
    final r = invSat * rLum;
    final g = invSat * gLum;
    final b = invSat * bLum;
    return <double>[
      r + sat, g, b, 0, 0,
      r, g + sat, b, 0, 0,
      r, g, b + sat, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  bool _resolveLiquidGlass(BuildContext context) {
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
    final useLiquidGlass = _resolveLiquidGlass(context);
    final radius = BorderRadius.circular(borderRadius);

    if (!useLiquidGlass) {
      return Container(
        width: width,
        height: height,
        margin: margin,
        padding: padding,
        decoration: BoxDecoration(
          color: const Color(0xFF131722),
          borderRadius: radius,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.08),
            width: 1.0,
          ),
        ),
        child: child,
      );
    }

    final filter = ImageFilter.compose(
      outer: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
      inner: ColorFilter.matrix(_saturationMatrix(1.70)),
    );

    return Container(
      width: width,
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.34),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: filter,
          child: CustomPaint(
            foregroundPainter: _ConvxSpecularRimPainter(borderRadius: borderRadius),
            child: Container(
              padding: padding,
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Colors.white.withValues(alpha: 0.15),
                    const Color(0xFF10131E).withValues(alpha: 0.62),
                    const Color(0xFF0B0E17).withValues(alpha: 0.72),
                  ],
                  stops: const [0.0, 0.38, 1.0],
                ),
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.32),
                  width: 1.4,
                ),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _ConvxSpecularRimPainter extends CustomPainter {
  final double borderRadius;

  const _ConvxSpecularRimPainter({required this.borderRadius});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final outerRect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      outerRect.deflate(0.8),
      Radius.circular(math.max(0.0, borderRadius - 0.8)),
    );

    // Convx HighlightAngleFrozen = 45 degrees directional specular catch
    const angleRad = math.pi / 4.0;
    final dx = math.cos(angleRad);
    final dy = math.sin(angleRad);

    final highlightPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..shader = LinearGradient(
        begin: Alignment(-dx, -dy),
        end: Alignment(dx, dy),
        colors: [
          Colors.white.withValues(alpha: 0.44),
          Colors.white.withValues(alpha: 0.06),
          Colors.white.withValues(alpha: 0.04),
          Colors.white.withValues(alpha: 0.24),
        ],
        stops: const [0.0, 0.32, 0.70, 1.0],
      ).createShader(outerRect);

    canvas.drawRRect(rrect, highlightPaint);
  }

  @override
  bool shouldRepaint(covariant _ConvxSpecularRimPainter oldDelegate) {
    return oldDelegate.borderRadius != borderRadius;
  }
}
