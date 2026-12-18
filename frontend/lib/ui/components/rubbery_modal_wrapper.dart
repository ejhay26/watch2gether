import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// Wraps a modal card/sheet so overscrolling at top or bottom bounds pulls the
/// entire modal container elastically and springs back smoothly upon release.
class RubberyPullModal extends StatefulWidget {
  final Widget child;
  final VoidCallback? onPullDismiss;
  final double maxDisplacement;
  final double dismissThreshold;

  const RubberyPullModal({
    super.key,
    required this.child,
    this.onPullDismiss,
    this.maxDisplacement = 52.0,
    this.dismissThreshold = 95.0,
  });

  @override
  State<RubberyPullModal> createState() => _RubberyPullModalState();
}

class _RubberyPullModalState extends State<RubberyPullModal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _springCtrl;
  double _rawAccumulated = 0.0;
  double _offsetY = 0.0;
  bool _dismissTriggered = false;

  @override
  void initState() {
    super.initState();
    _springCtrl = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        if (!mounted) return;
        setState(() {
          _offsetY = _springCtrl.value;
        });
      });
  }

  @override
  void dispose() {
    _springCtrl.dispose();
    super.dispose();
  }

  double _dampen(double raw) {
    final abs = raw.abs();
    final cap = widget.maxDisplacement;
    // Smooth asymptotic rubber band curve so pull feels progressively firmer.
    final damped = cap * (1.0 - math.exp(-abs / (cap * 1.45)));
    return raw >= 0 ? damped : -damped;
  }

  void _applyOverscroll(double overscroll) {
    if (overscroll == 0) return;
    _springCtrl.stop();
    // Positive overscroll happens at maxScrollExtent (bottom) -> pull modal UP (negative Y);
    // negative overscroll happens at minScrollExtent (top) -> pull modal DOWN (positive Y).
    final delta = -overscroll * 0.55;
    _rawAccumulated = (_rawAccumulated + delta).clamp(-220.0, 220.0);
    final nextOffset = _dampen(_rawAccumulated);
    if (nextOffset != _offsetY) {
      setState(() {
        _offsetY = nextOffset;
      });
    }
  }

  void _springBack() {
    if (_rawAccumulated == 0.0 && _offsetY.abs() < 0.25) return;
    if (!_dismissTriggered &&
        widget.onPullDismiss != null &&
        _rawAccumulated >= widget.dismissThreshold) {
      _dismissTriggered = true;
      widget.onPullDismiss!();
      return;
    }
    _rawAccumulated = 0.0;
    const spring = SpringDescription(mass: 1.0, stiffness: 320.0, damping: 24.0);
    final sim = SpringSimulation(spring, _offsetY, 0.0, 0.0);
    _springCtrl.animateWith(sim);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerUp: (_) => _springBack(),
      onPointerCancel: (_) => _springBack(),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification is OverscrollNotification) {
            if (notification.dragDetails != null) {
              _applyOverscroll(notification.overscroll);
            }
          } else if (notification is ScrollEndNotification) {
            _springBack();
          }
          return false;
        },
        child: Transform.translate(
          offset: Offset(0, _offsetY),
          child: widget.child,
        ),
      ),
    );
  }
}
