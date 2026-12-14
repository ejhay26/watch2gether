import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:animated_theme_switcher/animated_theme_switcher.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../models/settings_model.dart';
import '../../services/settings_service.dart';
import 'liquid_glass.dart';

/// iOS-inspired fluid toggle pill that renders `LiquidGlassSwitch` in Liquid Glass mode
/// and the low-overhead custom spring switch in Solid / Frosted modes.
class AppleToggleSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  const AppleToggleSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
  });

  @override
  State<AppleToggleSwitch> createState() => _AppleToggleSwitchState();
}

class _AppleToggleSwitchState extends State<AppleToggleSwitch> {
  bool _pressed = false;

  void _handleTap() {
    if (widget.onChanged == null) return;
    HapticFeedback.selectionClick();
    widget.onChanged!(!widget.value);
  }

  UiSurfaceStyle _resolveMode(BuildContext context) {
    try {
      return Provider.of<SettingsService>(context).surfaceStyle;
    } catch (_) {
      return UiSurfaceStyle.frosted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final palette = AppColors.of(context);
    final activeTrack = widget.activeColor ?? AppColors.accentMid;
    final activeBorder = Color.lerp(activeTrack, Colors.white, 0.25) ?? AppColors.accentBright;

    if (enabled && _resolveMode(context) == UiSurfaceStyle.liquidGlass) {
      return Semantics(
        toggled: widget.value,
        enabled: true,
        child: LiquidGlassSwitch(
          value: widget.value,
          onChanged: (next) {
            HapticFeedback.selectionClick();
            widget.onChanged!(next);
          },
          activeColor: activeTrack,
          inactiveColor: palette.isDark
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.black.withValues(alpha: 0.14),
          width: 58,
          height: 30,
          pixelRatio: 0.75,
        ),
      );
    }

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _handleTap : null,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          opacity: enabled ? 1.0 : 0.45,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 380),
            curve: AppMotion.easeOut,
            width: 52,
            height: 31,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: widget.value
                  ? activeTrack.withValues(alpha: 0.92)
                  : (palette.isDark
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.12)),
              border: Border.all(
                color: widget.value
                    ? activeBorder.withValues(alpha: 0.65)
                    : (palette.isDark
                        ? Colors.white.withValues(alpha: 0.16)
                        : Colors.black.withValues(alpha: 0.14)),
                width: 1.0,
              ),
              boxShadow: widget.value
                  ? [
                      BoxShadow(
                        color: activeTrack.withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 380),
              curve: AppMotion.easeOut,
              alignment: widget.value ? Alignment.centerRight : Alignment.centerLeft,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: AppMotion.easeOut,
                width: _pressed ? 29 : 25,
                height: 25,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: palette.isDark ? 0.32 : 0.22),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Native iOS [CupertinoSlider] wrapper matching Apple Settings aesthetics with discrete step haptics.
class AppleSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final Color? activeColor;

  const AppleSlider({
    super.key,
    required this.value,
    this.min = 0.0,
    this.max = 1.0,
    this.divisions,
    required this.onChanged,
    this.onChangeEnd,
    this.activeColor,
  });

  @override
  State<AppleSlider> createState() => _AppleSliderState();
}

class _AppleSliderState extends State<AppleSlider> {
  int? _lastStep;

  int? _stepFor(double v) {
    final divs = widget.divisions;
    if (divs == null || divs <= 0 || widget.max <= widget.min) return null;
    final ratio = ((v - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0);
    return (ratio * divs).round();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final safeMin = widget.min;
    final safeMax = widget.max > safeMin ? widget.max : safeMin + 1.0;
    final clamped = widget.value.clamp(safeMin, safeMax).toDouble();

    if (resolveAppSurfaceStyle(context) == UiSurfaceStyle.liquidGlass && widget.onChanged != null) {
      return _GlassSlider(
        value: clamped,
        min: safeMin,
        max: safeMax,
        divisions: widget.divisions,
        activeColor: widget.activeColor ?? palette.accentBright,
        onChanged: (v) {
          final step = _stepFor(v);
          if (step != null && step != _lastStep) {
            _lastStep = step;
            HapticFeedback.selectionClick();
          }
          widget.onChanged!(v);
        },
        onChangeEnd: widget.onChangeEnd,
      );
    }

    return SizedBox(
      width: double.infinity,
      child: CupertinoSlider(
        value: clamped,
        min: safeMin,
        max: safeMax,
        divisions: widget.divisions,
        activeColor: widget.activeColor ?? palette.accentBright,
        thumbColor: Colors.white,
        onChangeStart: (v) {
          _lastStep = _stepFor(v);
        },
        onChanged: widget.onChanged == null
            ? null
            : (v) {
                final step = _stepFor(v);
                if (step != null && step != _lastStep) {
                  _lastStep = step;
                  HapticFeedback.selectionClick();
                }
                widget.onChanged!(v);
              },
        onChangeEnd: widget.onChangeEnd,
      ),
    );
  }
}

/// Slider with a thick track and a draggable liquid glass capsule thumb (Liquid Glass mode).
class _GlassSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final Color activeColor;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  const _GlassSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.activeColor,
    required this.onChanged,
    this.onChangeEnd,
  });

  @override
  State<_GlassSlider> createState() => _GlassSliderState();
}

class _GlassSliderState extends State<_GlassSlider> {
  bool _dragging = false;

  double _valueFor(double dx, double width, double thumbW) {
    final usable = (width - thumbW).clamp(1.0, double.infinity);
    var t = ((dx - thumbW / 2) / usable).clamp(0.0, 1.0);
    final divs = widget.divisions;
    if (divs != null && divs > 0) {
      t = (t * divs).round() / divs;
    }
    return widget.min + t * (widget.max - widget.min);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final thumbW = _dragging ? 58.0 : 46.0;
    final thumbH = _dragging ? 36.0 : 30.0;
    final frac = ((widget.value - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, c) {
        final width = c.maxWidth;
        final usable = (width - thumbW).clamp(1.0, double.infinity);
        final thumbLeft = frac * usable;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => widget.onChanged(_valueFor(d.localPosition.dx, width, thumbW)),
          onHorizontalDragStart: (d) => setState(() => _dragging = true),
          onHorizontalDragUpdate: (d) => widget.onChanged(_valueFor(d.localPosition.dx, width, thumbW)),
          onHorizontalDragEnd: (_) {
            setState(() => _dragging = false);
            widget.onChangeEnd?.call(widget.value);
          },
          onHorizontalDragCancel: () => setState(() => _dragging = false),
          child: SizedBox(
            height: 44,
            width: double.infinity,
            child: Stack(
              alignment: Alignment.centerLeft,
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Positioned(
                  left: 0,
                  child: Container(
                    height: 8,
                    width: thumbLeft + thumbW / 2,
                    decoration: BoxDecoration(
                      color: widget.activeColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 90),
                  curve: Curves.easeOut,
                  left: thumbLeft,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    width: thumbW,
                    height: thumbH,
                    child: LiquidGlassCard(
                      borderRadius: thumbH / 2,
                      blurBackdrop: true,
                      width: thumbW,
                      height: thumbH,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Clean Apple InsetGrouped section container used in Settings screens — stays borderless in
/// Liquid Glass / Frosted modes while preserving sharp card definition in Solid mode.
class AppleGroupedContainer extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double borderRadius;

  const AppleGroupedContainer({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = 18.0,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    UiSurfaceStyle styleMode = UiSurfaceStyle.frosted;
    try {
      styleMode = Provider.of<SettingsService>(context).surfaceStyle;
    } catch (_) {
      styleMode = UiSurfaceStyle.frosted;
    }

    final radius = BorderRadius.circular(borderRadius);
    final Color fillColor = palette.isDark ? palette.surfaceElevated : palette.surface;
    final BoxBorder? border = styleMode == UiSurfaceStyle.solid
        ? Border.all(color: palette.surfaceBorder, width: 0.9)
        : null;

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: radius,
        border: border,
        boxShadow: palette.isDark
            ? null
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 12,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: padding != null ? Padding(padding: padding!, child: child) : child,
    );
  }
}

/// Circular theme reveal centered dynamically at the top-right corner across all screen sizes.
class TopRightThemeCircleClipper implements ThemeSwitcherClipper {
  const TopRightThemeCircleClipper();

  @override
  Path getClip(Size size, Offset? offset, double? sizeRate) {
    final origin = Offset(size.width, 0.0);
    final maxRadius = math.sqrt(size.width * size.width + size.height * size.height);
    final eased = Curves.easeInOutCubic.transform((sizeRate ?? 0.0).clamp(0.0, 1.0));
    final radius = ui.lerpDouble(0.0, maxRadius, eased) ?? 0.0;
    return Path()..addOval(Rect.fromCircle(center: origin, radius: radius));
  }

  @override
  bool shouldReclip(
    CustomClipper<Path> oldClipper,
    Offset? offset,
    double? sizeRate,
  ) {
    return true;
  }
}

/// Removes Android Material overscroll glow/stretch and enables Apple-style bounce on mobile & macOS.
class AppleScrollBehavior extends MaterialScrollBehavior {
  const AppleScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    final platform = getPlatform(context);
    if (platform == TargetPlatform.iOS ||
        platform == TargetPlatform.android ||
        platform == TargetPlatform.macOS) {
      return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
    }
    return const ClampingScrollPhysics();
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}
