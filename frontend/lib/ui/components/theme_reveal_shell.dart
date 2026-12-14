import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../constants/theme.dart';

/// Zero-capture real-time circular Dark/Light theme reveal anchored at the top-right.
/// Expands a luminance-inverting circle smoothly when entering Dark Mode and retracts
/// it back toward the top-right when switching to Light Mode — keeping UI live with no freeze.
class CircularThemeRevealShell extends StatefulWidget {
  final bool darkMode;
  final Widget child;

  const CircularThemeRevealShell({
    super.key,
    required this.darkMode,
    required this.child,
  });

  @override
  State<CircularThemeRevealShell> createState() => _CircularThemeRevealShellState();
}

class _CircularThemeRevealShellState extends State<CircularThemeRevealShell>
    with SingleTickerProviderStateMixin {
  static const Curve _revealCurve = Cubic(0.4, 0.0, 0.2, 1.0);

  // Hue-preserving luminance inversion matrix (maps light neutral surfaces to dark obsidian
  // and dark inks to light inks while keeping chromatic magenta hues recognizable).
  static const List<double> _lightToDarkMatrix = <double>[
    0.574, -1.430, -0.144, 0.0, 255.0,
    -0.426, -0.430, -0.144, 0.0, 255.0,
    -0.426, -1.430, 0.856, 0.0, 255.0,
    0.0, 0.0, 0.0, 1.0, 0.0,
  ];

  late final AnimationController _controller;
  late bool _renderedDark;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    _renderedDark = widget.darkMode;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
      value: widget.darkMode ? 1.0 : 0.0,
    );
    _controller.addStatusListener(_handleAnimationStatus);
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed && widget.darkMode) {
      setState(() {
        _renderedDark = true;
        _animating = false;
      });
    } else if (status == AnimationStatus.dismissed && !widget.darkMode) {
      setState(() {
        _renderedDark = false;
        _animating = false;
      });
    }
  }

  @override
  void didUpdateWidget(covariant CircularThemeRevealShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.darkMode == oldWidget.darkMode) return;

    if (widget.darkMode) {
      // Switching Light -> Dark: keep live Light tree underneath while circle expands to engulf it.
      if (!_animating) {
        _controller.value = 0.0;
      }
      setState(() {
        _renderedDark = false;
        _animating = true;
      });
      _controller.forward();
    } else {
      // Switching Dark -> Light: mount live Light tree immediately underneath a 100% dark
      // luminance-inverted circle, then retract the circle smoothly back toward top-right.
      if (!_animating) {
        _controller.value = 1.0;
      }
      setState(() {
        _renderedDark = false;
        _animating = true;
      });
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleAnimationStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeTheme = _renderedDark ? AppTheme.darkTheme() : AppTheme.lightTheme();
    final overlayStyle = _renderedDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark;

    return Theme(
      data: activeTheme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (_animating)
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = _revealCurve.transform(_controller.value.clamp(0.0, 1.0));
                  if (t <= 0.001) return const SizedBox.shrink();
                  return Positioned.fill(
                    child: IgnorePointer(
                      child: ClipPath(
                        clipper: _TopRightCircleClipper(progress: t),
                        child: BackdropFilter(
                          filter: const ColorFilter.matrix(_lightToDarkMatrix),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _TopRightCircleClipper extends CustomClipper<Path> {
  final double progress;

  const _TopRightCircleClipper({required this.progress});

  @override
  Path getClip(Size size) {
    if (size.isEmpty) return Path();
    // Responsive top-right anchor adapting to any viewport width/orientation.
    final origin = Offset(size.width * 0.94, size.height * 0.04);
    final dx = math.max(origin.dx, size.width - origin.dx);
    final dy = math.max(origin.dy, size.height - origin.dy);
    final maxRadius = math.sqrt(dx * dx + dy * dy) + 6.0;
    final radius = (maxRadius * progress).clamp(0.0, maxRadius);
    return Path()..addOval(Rect.fromCircle(center: origin, radius: radius));
  }

  @override
  bool shouldReclip(covariant _TopRightCircleClipper oldClipper) {
    return oldClipper.progress != progress;
  }
}
