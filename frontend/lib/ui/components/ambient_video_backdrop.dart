import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import '../../constants/theme.dart';

/// YouTube-style dynamic ambient bias-lighting glow behind non-fullscreen video players.
/// Periodically samples low-res video frame colors (left, center, right) from [player]
/// and blends wide radial gradients smoothly to transparent with no hard box edge.
class AmbientVideoBackdrop extends StatefulWidget {
  final String? imageUrl;
  final Player? player;
  final bool enabled;
  final bool isPlaying;

  const AmbientVideoBackdrop({
    super.key,
    this.imageUrl,
    this.player,
    this.enabled = true,
    this.isPlaying = true,
  });

  /// Extracts muted-to-vivid left, center, and right ambient glow colors from RGBA pixels.
  static ({Color left, Color center, Color right}) extractZoneColorsFromRgba(
    Uint8List rgba,
    int width,
    int height,
  ) {
    final fallbackLeft = AppColors.accent.withValues(alpha: 0.42);
    final fallbackCenter = AppColors.accentBright.withValues(alpha: 0.36);
    final fallbackRight = AppColors.accentMid.withValues(alpha: 0.38);

    if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
      return (left: fallbackLeft, center: fallbackCenter, right: fallbackRight);
    }

    Color sampleZone(int xStart, int xEnd, Color fallback) {
      int sumR = 0;
      int sumG = 0;
      int sumB = 0;
      int count = 0;

      for (int y = 0; y < height; y++) {
        for (int x = xStart; x < xEnd; x++) {
          final i = (y * width + x) * 4;
          final r = rgba[i];
          final g = rgba[i + 1];
          final b = rgba[i + 2];
          // Skip near-black letterboxing and blown-out white subtitles/highlights
          if (r + g + b < 36) continue;
          if (r > 245 && g > 245 && b > 245) continue;
          sumR += r;
          sumG += g;
          sumB += b;
          count++;
        }
      }

      if (count < 2) return fallback;
      final avg = Color.fromARGB(
        255,
        (sumR / count).round().clamp(0, 255),
        (sumG / count).round().clamp(0, 255),
        (sumB / count).round().clamp(0, 255),
      );
      final hsl = HSLColor.fromColor(avg);
      final tuned = hsl
          .withSaturation(hsl.saturation.clamp(0.30, 0.80))
          .withLightness(hsl.lightness.clamp(0.24, 0.56));
      return tuned.toColor().withValues(alpha: 0.46);
    }

    final third = math.max(1, width ~/ 3);
    final twoThirds = math.max(third + 1, (width * 2) ~/ 3).clamp(0, width);

    final left = sampleZone(0, third.clamp(0, width), fallbackLeft);
    final center = sampleZone(
      third.clamp(0, width),
      twoThirds,
      fallbackCenter,
    );
    final right = sampleZone(twoThirds, width, fallbackRight);
    return (left: left, center: center, right: right);
  }

  @override
  State<AmbientVideoBackdrop> createState() => _AmbientVideoBackdropState();
}

class _AmbientVideoBackdropState extends State<AmbientVideoBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _lerpController;
  Timer? _initialSampleTimer;
  Timer? _sampleTimer;
  bool _sampling = false;

  late Color _fromLeft;
  late Color _fromCenter;
  late Color _fromRight;
  late Color _toLeft;
  late Color _toCenter;
  late Color _toRight;

  @override
  void initState() {
    super.initState();
    _fromLeft = AppColors.accent.withValues(alpha: 0.34);
    _fromCenter = AppColors.accentBright.withValues(alpha: 0.28);
    _fromRight = AppColors.accentMid.withValues(alpha: 0.30);
    _toLeft = _fromLeft;
    _toCenter = _fromCenter;
    _toRight = _fromRight;

    _lerpController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
      value: 1.0,
    );
    _syncSampling();
  }

  @override
  void didUpdateWidget(covariant AmbientVideoBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.player != widget.player) {
      _syncSampling();
    }
  }

  void _syncSampling() {
    _initialSampleTimer?.cancel();
    _sampleTimer?.cancel();
    _initialSampleTimer = null;
    _sampleTimer = null;

    if (!widget.enabled || !widget.isPlaying || widget.player == null || kIsWeb) {
      return;
    }

    _initialSampleTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) {
        unawaited(_sampleLiveFrame());
      }
    });
    _sampleTimer = Timer.periodic(const Duration(milliseconds: 1350), (_) {
      if (mounted) {
        unawaited(_sampleLiveFrame());
      }
    });
  }

  Future<void> _sampleLiveFrame() async {
    final player = widget.player;
    if (_sampling || !mounted || !widget.enabled || !widget.isPlaying || player == null) {
      return;
    }
    _sampling = true;
    ui.Codec? codec;
    ui.Image? frameImage;
    try {
      final bytes = await player.screenshot(
        format: 'image/jpeg',
        includeLibassSubtitles: false,
      );
      if (!mounted || bytes == null || bytes.isEmpty) return;

      codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: 24,
        targetHeight: 14,
      );
      final frame = await codec.getNextFrame();
      frameImage = frame.image;
      final byteData = await frameImage.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (!mounted || byteData == null) return;

      final zones = AmbientVideoBackdrop.extractZoneColorsFromRgba(
        byteData.buffer.asUint8List(),
        frameImage.width,
        frameImage.height,
      );

      final t = Curves.easeInOut.transform(_lerpController.value);
      _fromLeft = Color.lerp(_fromLeft, _toLeft, t) ?? _toLeft;
      _fromCenter = Color.lerp(_fromCenter, _toCenter, t) ?? _toCenter;
      _fromRight = Color.lerp(_fromRight, _toRight, t) ?? _toRight;
      _toLeft = zones.left;
      _toCenter = zones.center;
      _toRight = zones.right;
      _lerpController.forward(from: 0.0);
    } catch (_) {
      // Ignore transient screenshot errors while seeking/switching streams
    } finally {
      frameImage?.dispose();
      codec?.dispose();
      _sampling = false;
    }
  }

  @override
  void dispose() {
    _initialSampleTimer?.cancel();
    _sampleTimer?.cancel();
    _lerpController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || Theme.of(context).brightness != Brightness.dark) {
      return const SizedBox.shrink();
    }

    final palette = AppColors.of(context);

    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _lerpController,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(_lerpController.value);
            final left = Color.lerp(_fromLeft, _toLeft, t) ?? _toLeft;
            final center = Color.lerp(_fromCenter, _toCenter, t) ?? _toCenter;
            final right = Color.lerp(_fromRight, _toRight, t) ?? _toRight;

            return Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(-0.55, -0.25),
                      radius: 1.02,
                      colors: [
                        left,
                        left.withValues(alpha: left.a * 0.42),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.46, 1.0],
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.0, -0.35),
                      radius: 1.12,
                      colors: [
                        center,
                        center.withValues(alpha: center.a * 0.44),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.48, 1.0],
                    ),
                  ),
                ),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.55, -0.25),
                      radius: 1.02,
                      colors: [
                        right,
                        right.withValues(alpha: right.a * 0.42),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.46, 1.0],
                    ),
                  ),
                ),
                // Soft vertical fade mask blending smoothly into dark canvas with zero edge cut
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        palette.background.withValues(alpha: 0.36),
                        palette.background,
                      ],
                      stops: const [0.22, 0.68, 0.96],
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
