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
    return LayoutBuilder(
      builder: (context, constraints) {
        final screenWidth = constraints.maxWidth;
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
          onVerticalDragStart: hasVolumeSwipe
              ? (details) {
                  _isRightVolumeDrag = details.localPosition.dx >= screenWidth * 0.72;
                  if (_isRightVolumeDrag) {
                    widget.onVolumeSwipeStart?.call();
                  }
                }
              : null,
          onVerticalDragUpdate: hasVolumeSwipe
              ? (details) {
                  if (!_isRightVolumeDrag) return;
                  widget.onVolumeSwipeUpdate?.call(-details.delta.dy / (screenHeight * 0.65));
                }
              : null,
          onVerticalDragEnd: hasVolumeSwipe
              ? (_) {
                  if (_isRightVolumeDrag) {
                    _isRightVolumeDrag = false;
                    widget.onVolumeSwipeEnd?.call();
                  }
                }
              : null,
          onVerticalDragCancel: hasVolumeSwipe
              ? () {
                  if (_isRightVolumeDrag) {
                    _isRightVolumeDrag = false;
                    widget.onVolumeSwipeEnd?.call();
                  }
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
