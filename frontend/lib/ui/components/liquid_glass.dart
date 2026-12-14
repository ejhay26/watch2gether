import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

/// Seamless single-pass top progressive blur over scrollable content.
/// Composites ONE strong GPU Gaussian blur masked smoothly with per-pixel alpha feathering
/// (`BlendMode.dstIn`), eliminating stepped layer bands and sharp blur edges on both Skia & Impeller.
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

    if (!isFrosted || topExtent <= 0) {
      return Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (topExtent > 0)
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

    return _ProgressiveBlurRenderWidget(
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      topExtent: topExtent,
      sigma: sigma,
      tintColor: resolvedTint,
      child: child,
    );
  }
}

class _ProgressiveBlurRenderWidget extends SingleChildRenderObjectWidget {
  final double devicePixelRatio;
  final double topExtent;
  final double sigma;
  final Color tintColor;

  const _ProgressiveBlurRenderWidget({
    required this.devicePixelRatio,
    required this.topExtent,
    required this.sigma,
    required this.tintColor,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderProgressiveBlurRegion(
      devicePixelRatio: devicePixelRatio,
      topExtent: topExtent,
      sigma: sigma,
      tintColor: tintColor,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderProgressiveBlurRegion renderObject,
  ) {
    renderObject
      ..devicePixelRatio = devicePixelRatio
      ..topExtent = topExtent
      ..sigma = sigma
      ..tintColor = tintColor;
  }
}

class _RenderProgressiveBlurRegion extends RenderProxyBox {
  _RenderProgressiveBlurRegion({
    required double devicePixelRatio,
    required double topExtent,
    required double sigma,
    required Color tintColor,
  })  : _devicePixelRatio = devicePixelRatio,
        _topExtent = topExtent,
        _sigma = sigma,
        _tintColor = tintColor;

  double _devicePixelRatio;
  double get devicePixelRatio => _devicePixelRatio;
  set devicePixelRatio(double value) {
    if (_devicePixelRatio == value) return;
    _devicePixelRatio = value;
    markNeedsCompositedLayerUpdate();
  }

  double _topExtent;
  double get topExtent => _topExtent;
  set topExtent(double value) {
    if (_topExtent == value) return;
    _topExtent = value;
    markNeedsCompositedLayerUpdate();
  }

  double _sigma;
  double get sigma => _sigma;
  set sigma(double value) {
    if (_sigma == value) return;
    _sigma = value;
    markNeedsCompositedLayerUpdate();
  }

  Color _tintColor;
  Color get tintColor => _tintColor;
  set tintColor(Color value) {
    if (_tintColor == value) return;
    _tintColor = value;
    markNeedsCompositedLayerUpdate();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  OffsetLayer updateCompositedLayer({required covariant _ProgressiveBlurLayer? oldLayer}) {
    final layer = oldLayer ?? _ProgressiveBlurLayer();
    layer
      ..devicePixelRatio = devicePixelRatio
      ..topExtent = topExtent
      ..sigma = sigma
      ..tintColor = tintColor
      ..regionSize = size;
    return layer;
  }
}

class _ProgressiveBlurLayer extends OffsetLayer {
  ui.Picture? _lastPicture;
  double _devicePixelRatio = 1.0;
  double _topExtent = 0.0;
  double _sigma = 22.0;
  Color _tintColor = Colors.transparent;
  Size _regionSize = Size.zero;

  set devicePixelRatio(double value) {
    if (_devicePixelRatio == value) return;
    _devicePixelRatio = value;
    markNeedsAddToScene();
  }

  set topExtent(double value) {
    if (_topExtent == value) return;
    _topExtent = value;
    markNeedsAddToScene();
  }

  set sigma(double value) {
    if (_sigma == value) return;
    _sigma = value;
    markNeedsAddToScene();
  }

  set tintColor(Color value) {
    if (_tintColor == value) return;
    _tintColor = value;
    markNeedsAddToScene();
  }

  set regionSize(Size value) {
    if (_regionSize == value) return;
    _regionSize = value;
    markNeedsAddToScene();
  }

  @override
  void dispose() {
    _lastPicture?.dispose();
    _lastPicture = null;
    super.dispose();
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    ui.Picture? blurPicture;

    if (!_regionSize.isEmpty &&
        _regionSize.width.isFinite &&
        _regionSize.height.isFinite &&
        _topExtent > 0) {
      final double dpr = _devicePixelRatio > 0 ? _devicePixelRatio : 1.0;
      final double captureDpr = dpr > 1.5 ? 1.5 : dpr;
      final double blurPx = (_topExtent * captureDpr).clamp(0.0, _regionSize.height * captureDpr);
      final double captureH = ((_topExtent + _sigma * 2.0) * captureDpr).clamp(0.0, _regionSize.height * captureDpr);
      final int imgW = (_regionSize.width * captureDpr).ceil();
      final int imgH = captureH.ceil();

      if (imgW > 0 && imgH > 0 && blurPx > 0) {
        try {
          // Rasterize strip BEFORE attaching children to the main SceneBuilder so retained engineLayers stay bound.
          final ui.SceneBuilder stripBuilder = ui.SceneBuilder();
          stripBuilder.pushTransform(Matrix4.diagonal3Values(captureDpr, captureDpr, 1.0).storage);
          stripBuilder.pushClipRect(Rect.fromLTWH(0, 0, _regionSize.width, captureH / captureDpr));
          addChildrenToScene(stripBuilder);
          stripBuilder.pop();
          stripBuilder.pop();

          final ui.Scene stripScene = stripBuilder.build();
          final ui.Image image;
          try {
            image = stripScene.toImageSync(imgW, imgH);
          } finally {
            stripScene.dispose();
          }

          final ui.PictureRecorder recorder = ui.PictureRecorder();
          final Canvas canvas = Canvas(recorder);
          try {
            canvas.scale(1.0 / captureDpr);
            final Rect blurRect = Rect.fromLTWH(0, 0, imgW.toDouble(), blurPx);
            canvas.saveLayer(blurRect, Paint());
            canvas.drawImage(
              image,
              Offset.zero,
              Paint()
                ..imageFilter = ui.ImageFilter.blur(
                  sigmaX: _sigma * captureDpr,
                  sigmaY: _sigma * captureDpr,
                  tileMode: TileMode.mirror,
                ),
            );
            if (_tintColor.a > 0) {
              canvas.drawRect(
                blurRect,
                Paint()
                  ..color = _tintColor
                  ..blendMode = BlendMode.srcOver,
              );
            }
            canvas.drawRect(
              blurRect,
              Paint()
                ..blendMode = BlendMode.dstIn
                ..shader = ui.Gradient.linear(
                  Offset.zero,
                  Offset(0, blurPx),
                  const [
                    Color(0xFFFFFFFF),
                    Color(0xF5FFFFFF),
                    Color(0xB8FFFFFF),
                    Color(0x4DFFFFFF),
                    Color(0x14FFFFFF),
                    Color(0x00FFFFFF),
                  ],
                  const [0.0, 0.34, 0.58, 0.78, 0.91, 1.0],
                ),
            );
            canvas.restore();
            blurPicture = recorder.endRecording();
          } finally {
            image.dispose();
          }
        } catch (_) {
          blurPicture = null;
        }
      }
    }

    engineLayer = builder.pushOffset(offset.dx, offset.dy, oldLayer: null);
    addChildrenToScene(builder);
    if (blurPicture != null) {
      _lastPicture?.dispose();
      _lastPicture = blurPicture;
      builder.addPicture(Offset.zero, blurPicture);
    }
    builder.pop();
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
