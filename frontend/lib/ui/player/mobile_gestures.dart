import 'dart:async';
import 'package:flutter/material.dart';
import '../../constants/theme.dart';

class MobileGesturesOverlay extends StatefulWidget {
  final Widget child;
  final VoidCallback onDoubleTapLeft;
  final VoidCallback onDoubleTapRight;
  final VoidCallback onTap;
  final int seekDurationSeconds;
  final bool showBuiltinIndicator;
  final VoidCallback? onVolumeSwipeStart;
  final ValueChanged<double>? onVolumeSwipeUpdate;
  final VoidCallback? onVolumeSwipeEnd;
  final VoidCallback? onZoomStart;
  final ValueChanged<double>? onZoomUpdate;
  final VoidCallback? onZoomEnd;
  final bool isZoomed;
  final ValueChanged<Offset>? onZoomPanUpdate;
  final VoidCallback? onMinimizeDragStart;
  final ValueChanged<double>? onMinimizeDragUpdate;
  final ValueChanged<double>? onMinimizeDragEnd;

  const MobileGesturesOverlay({
    super.key,
    required this.child,
    required this.onDoubleTapLeft,
    required this.onDoubleTapRight,
    required this.onTap,
    this.seekDurationSeconds = 10,
    this.showBuiltinIndicator = true,
    this.onVolumeSwipeStart,
    this.onVolumeSwipeUpdate,
    this.onVolumeSwipeEnd,
    this.onZoomStart,
    this.onZoomUpdate,
    this.onZoomEnd,
    this.isZoomed = false,
    this.onZoomPanUpdate,
    this.onMinimizeDragStart,
    this.onMinimizeDragUpdate,
    this.onMinimizeDragEnd,
  });

  @override
  State<MobileGesturesOverlay> createState() => _MobileGesturesOverlayState();
}

class _MobileGesturesOverlayState extends State<MobileGesturesOverlay> {
  String? _indicatorText;
  bool _showIndicator = false;
  bool _isLeft = false;
  int _accumulatedSeconds = 0;
  Timer? _hideTimer;
  bool _isRightVolumeDrag = false;
  bool _isPinchZoom = false;
  bool _isZoomPan = false;
  bool _isMinimizeDrag = false;

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _triggerIndicator({required bool isLeft}) {
    if (!widget.showBuiltinIndicator) return;
    final step = widget.seekDurationSeconds;
    setState(() {
      if (_showIndicator && _isLeft == isLeft) {
        _accumulatedSeconds += step;
      } else {
        _accumulatedSeconds = step;
      }
      _isLeft = isLeft;
      _indicatorText = '${isLeft ? '-' : '+'}${_accumulatedSeconds}s';
      _showIndicator = true;
    });
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) {
        setState(() {
          _showIndicator = false;
          _accumulatedSeconds = 0;
        });
      }
    });
  }

  IconData _seekIcon(bool isLeft, int step) {
    if (step == 5) {
      return isLeft ? Icons.replay_5_rounded : Icons.forward_5_rounded;
    }
    if (step == 10) {
      return isLeft ? Icons.replay_10_rounded : Icons.forward_10_rounded;
    }
    if (step == 30) {
      return isLeft ? Icons.replay_30_rounded : Icons.forward_30_rounded;
    }
    return isLeft ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final bool hasVolumeSwipe = widget.onVolumeSwipeUpdate != null;
    final bool hasZoom = widget.onZoomUpdate != null;
    final bool hasMinimize = widget.onMinimizeDragUpdate != null;
    final bool hasScaleOrDrag = hasVolumeSwipe || hasZoom || hasMinimize || widget.isZoomed;

    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = constraints.maxWidth > 0 ? constraints.maxWidth : 360.0;
        final screenHeight = constraints.maxHeight > 0 ? constraints.maxHeight : 260.0;

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: widget.onTap,
          onDoubleTapDown: (details) {
            final dx = details.localPosition.dx;
            if (dx < screenWidth * 0.40) {
              widget.onDoubleTapLeft();
              _triggerIndicator(isLeft: true);
            } else if (dx > screenWidth * 0.60) {
              widget.onDoubleTapRight();
              _triggerIndicator(isLeft: false);
            }
          },
          onScaleStart: hasScaleOrDrag
              ? (details) {
                  _isPinchZoom = false;
                  _isZoomPan = false;
                  _isRightVolumeDrag = false;
                  _isMinimizeDrag = false;

                  if (hasZoom && details.pointerCount >= 2) {
                    _isPinchZoom = true;
                    widget.onZoomStart?.call();
                  } else if (widget.isZoomed && widget.onZoomPanUpdate != null) {
                    _isZoomPan = true;
                  } else if (hasVolumeSwipe && details.localFocalPoint.dx >= screenWidth * 0.72) {
                    _isRightVolumeDrag = true;
                    widget.onVolumeSwipeStart?.call();
                  } else if (hasMinimize) {
                    _isMinimizeDrag = true;
                    widget.onMinimizeDragStart?.call();
                  }
                }
              : null,
          onScaleUpdate: hasScaleOrDrag
              ? (details) {
                  if (hasZoom && details.pointerCount >= 2) {
                    if (_isRightVolumeDrag) {
                      _isRightVolumeDrag = false;
                      widget.onVolumeSwipeEnd?.call();
                    }
                    _isMinimizeDrag = false;
                    _isZoomPan = false;
                    if (!_isPinchZoom) {
                      _isPinchZoom = true;
                      widget.onZoomStart?.call();
                    }
                    widget.onZoomUpdate?.call(details.scale);
                    if (widget.isZoomed) {
                      widget.onZoomPanUpdate?.call(details.focalPointDelta);
                    }
                    return;
                  }
                  if (_isPinchZoom) {
                    // Wait until finger lift before resetting pinch state
                    return;
                  }
                  if (_isZoomPan) {
                    widget.onZoomPanUpdate?.call(details.focalPointDelta);
                    return;
                  }
                  if (_isRightVolumeDrag) {
                    widget.onVolumeSwipeUpdate?.call(
                      -details.focalPointDelta.dy / (screenHeight * 0.65),
                    );
                    return;
                  }
                  if (_isMinimizeDrag) {
                    widget.onMinimizeDragUpdate?.call(details.focalPointDelta.dy);
                  }
                }
              : null,
          onScaleEnd: hasScaleOrDrag
              ? (details) {
                  if (_isPinchZoom) {
                    _isPinchZoom = false;
                    widget.onZoomEnd?.call();
                  }
                  if (_isRightVolumeDrag) {
                    _isRightVolumeDrag = false;
                    widget.onVolumeSwipeEnd?.call();
                  }
                  if (_isMinimizeDrag) {
                    _isMinimizeDrag = false;
                    widget.onMinimizeDragEnd?.call(details.velocity.pixelsPerSecond.dy);
                  }
                  _isZoomPan = false;
                }
              : null,
          child: Stack(
            fit: StackFit.expand,
            children: [
              widget.child,
              if (widget.showBuiltinIndicator && _showIndicator && _indicatorText != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Align(
                      alignment: _isLeft ? const Alignment(-0.64, 0.0) : const Alignment(0.64, 0.0),
                      child: Container(
                        key: Key(_isLeft ? 'seek_indicator_left' : 'seek_indicator_right'),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.74),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _seekIcon(_isLeft, widget.seekDurationSeconds),
                              color: AppColors.accentBright,
                              size: 22,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              _indicatorText!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
