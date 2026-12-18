import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../constants/theme.dart';

/// YouTube-style ambient bias-lighting glow behind non-fullscreen video players.
/// Active only in dark mode outside fullscreen, rendering a tiny low-res artwork
/// blur + gentle breathing radial gradient that bleeds smoothly into the canvas.
class AmbientVideoBackdrop extends StatefulWidget {
  final String? imageUrl;
  final bool enabled;
  final bool isPlaying;

  const AmbientVideoBackdrop({
    super.key,
    required this.imageUrl,
    this.enabled = true,
    this.isPlaying = true,
  });

  @override
  State<AmbientVideoBackdrop> createState() => _AmbientVideoBackdropState();
}

class _AmbientVideoBackdropState extends State<AmbientVideoBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant AmbientVideoBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled || oldWidget.isPlaying != widget.isPlaying) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.enabled && widget.isPlaying) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat(reverse: true);
      }
    } else {
      if (_pulseController.isAnimating) {
        _pulseController.stop(canceled: false);
      }
    }
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || Theme.of(context).brightness != Brightness.dark) {
      return const SizedBox.shrink();
    }

    final url = (widget.imageUrl ?? '').trim();
    final palette = AppColors.of(context);

    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _pulseController,
          builder: (context, _) {
            final t = _pulseController.value;
            final wave = math.sin(t * math.pi);
            final driftX = (t - 0.5) * 0.08;
            final scale = 1.06 + (wave * 0.06);

            return Stack(
              fit: StackFit.expand,
              children: [
                Transform.scale(
                  scale: scale,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 54, sigmaY: 54),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (url.isNotEmpty && url.startsWith('http'))
                          Opacity(
                            opacity: 0.42 + (wave * 0.08),
                            child: Image.network(
                              url,
                              fit: BoxFit.cover,
                              cacheWidth: 72,
                              cacheHeight: 40,
                              filterQuality: FilterQuality.low,
                              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                            ),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: Alignment(driftX, -0.35),
                              radius: 0.95,
                              colors: [
                                AppColors.accentBright.withValues(alpha: 0.34 + wave * 0.08),
                                AppColors.accent.withValues(alpha: 0.22 + wave * 0.06),
                                Colors.transparent,
                              ],
                              stops: const [0.0, 0.48, 1.0],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // Soft vertical fade mask blending aura cleanly into background canvas
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        palette.background.withValues(alpha: 0.45),
                        palette.background,
                      ],
                      stops: const [0.18, 0.68, 1.0],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
