import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../models/settings_model.dart';
import '../../services/volume_control_service.dart';
import 'liquid_glass.dart';

/// iOS / HyperOS-style right-edge frosted volume HUD that expands on tap or
/// single press (`34px`) and morphs into a sleek thin pill (`10px`) while
/// swiping or holding volume buttons.
class VolumeHudOverlay extends StatelessWidget {
  final Widget child;

  const VolumeHudOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        Consumer<VolumeControlService>(
          builder: (context, svc, _) => _VolumeHudPresenter(service: svc),
        ),
      ],
    );
  }
}

class _VolumeHudPresenter extends StatefulWidget {
  final VolumeControlService service;

  const _VolumeHudPresenter({required this.service});

  @override
  State<_VolumeHudPresenter> createState() => _VolumeHudPresenterState();
}

class _VolumeHudPresenterState extends State<_VolumeHudPresenter> {
  bool _mounted = false;
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    _mounted = widget.service.isVisible;
    if (_mounted) _scheduleEnter();
  }

  void _scheduleEnter() {
    _entered = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.service.isVisible) {
        setState(() => _entered = true);
      }
    });
  }

  @override
  void didUpdateWidget(covariant _VolumeHudPresenter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.service.isVisible && !_mounted) {
      _mounted = true;
      _scheduleEnter();
    } else if (widget.service.isVisible && !_entered) {
      _scheduleEnter();
    }
  }

  @override
  Widget build(BuildContext context) {
    final svc = widget.service;
    if (!svc.isVisible && !_mounted) {
      return const SizedBox.shrink();
    }

    final mq = MediaQuery.of(context);
    final double trackHeight = (mq.size.height * 0.34).clamp(116.0, 180.0);
    final double pillWidth = svc.isCondensed ? 10.0 : 34.0;
    final double radius = svc.isCondensed ? 5.0 : 17.0;
    final double scaleY = 1.0 + svc.overscroll.abs() * 0.06;

    final IconData volIcon = svc.volume <= 0.01
        ? Icons.volume_off_rounded
        : (svc.volume < 0.45 ? Icons.volume_down_rounded : Icons.volume_up_rounded);

    final useLiquidGlass = resolveAppSurfaceStyle(context) == UiSurfaceStyle.liquidGlass;
    final Widget pillInner = Stack(
      fit: StackFit.expand,
      children: [
        Align(
          alignment: Alignment.bottomCenter,
          child: FractionallySizedBox(
            widthFactor: 1.0,
            heightFactor: svc.volume.clamp(0.0, 1.0),
            child: Container(
              color: Colors.white.withValues(alpha: 0.94),
            ),
          ),
        ),
        Positioned(
          bottom: 10,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedOpacity(
              opacity: svc.isCondensed ? 0.0 : 1.0,
              duration: const Duration(milliseconds: 160),
              child: Center(
                child: Icon(
                  volIcon,
                  size: 16,
                  color: svc.volume > 0.18
                      ? Colors.black87
                      : Colors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );

    final Widget barBody = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onVerticalDragStart: (_) => svc.beginDrag(),
      onVerticalDragUpdate: (details) =>
          svc.updateDragDelta(-details.delta.dy / trackHeight),
      onVerticalDragEnd: (_) => svc.endDrag(),
      onVerticalDragCancel: () => svc.endDrag(),
      onTapUp: (details) {
        final frac = (1.0 - (details.localPosition.dy / trackHeight)).clamp(0.0, 1.0);
        svc.setVolume(frac, showHud: true, condense: false);
      },
      child: SizedBox(
        width: 54.0,
        height: trackHeight,
        child: Align(
          alignment: Alignment.centerRight,
          child: Transform.scale(
            scaleY: scaleY,
            alignment: svc.overscroll >= 0
                ? Alignment.bottomCenter
                : Alignment.topCenter,
            child: useLiquidGlass
                ? AnimatedContainer(
                    key: const Key('volume_hud_pill'),
                    duration: const Duration(milliseconds: 240),
                    curve: AppMotion.easeOut,
                    width: pillWidth,
                    height: trackHeight,
                    child: LiquidGlassCard(
                      borderRadius: radius,
                      blurBackdrop: true,
                      width: pillWidth,
                      height: trackHeight,
                      child: pillInner,
                    ),
                  )
                : AnimatedContainer(
                    key: const Key('volume_hud_pill'),
                    duration: const Duration(milliseconds: 240),
                    curve: AppMotion.easeOut,
                    width: pillWidth,
                    height: trackHeight,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radius),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.36),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 14.0, sigmaY: 14.0),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.46),
                          borderRadius: BorderRadius.circular(radius),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.24),
                            width: 1.0,
                          ),
                        ),
                        child: pillInner,
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );

    final bool shown = svc.isVisible && _entered;
    final Widget animatedBar = AnimatedOpacity(
      opacity: shown ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
      child: AnimatedSlide(
        offset: shown ? Offset.zero : const Offset(1.9, 0.0),
        duration: const Duration(milliseconds: 520),
        curve: shown ? Curves.easeOutCubic : Curves.easeInCubic,
        onEnd: () {
          if (mounted && !widget.service.isVisible && _mounted) {
            setState(() {
              _mounted = false;
              _entered = false;
            });
          }
        },
        child: barBody,
      ),
    );

    final Widget positionedHud = svc.isVirtualLandscape
        ? Positioned(
            bottom: math.max(12.0, mq.padding.bottom + 8.0),
            left: 0,
            right: 0,
            child: Center(
              child: Transform.rotate(
                angle: math.pi / 2,
                child: animatedBar,
              ),
            ),
          )
        : Positioned(
            right: math.max(10.0, mq.padding.right + (svc.isCondensed ? 8.0 : 12.0)),
            top: 0,
            bottom: 0,
            child: Center(child: animatedBar),
          );

    return IgnorePointer(
      ignoring: !svc.isVisible,
      child: Stack(
        fit: StackFit.expand,
        children: [positionedHud],
      ),
    );
  }
}
