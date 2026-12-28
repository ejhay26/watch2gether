import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

/// Snapshot returned when processing a pinch gesture scale delta.
class VideoZoomStepResult {
  final double scale;
  final bool justSnapped;
  final bool justUnlocked;
  final String label;

  const VideoZoomStepResult({
    required this.scale,
    required this.justSnapped,
    required this.justUnlocked,
    required this.label,
  });
}

/// Interactive video pinch/wheel zoom controller with magnetic snap locks at
/// Original (1.0x), Fit Screen (viewport aspect fill), and 1.5x, requiring
/// intentional breakout pull past [breakoutDelta] to continue past a lock.
class VideoZoomController {
  static const double minScale = 1.0;
  static const double rubberBandMinScale = 0.90;
  static const double maxScale = 3.0;
  static const double minimapThreshold = 1.75;
  static const double snapTolerance = 0.08;
  static const double breakoutDelta = 0.16;

  double _scale = 1.0;
  Offset _pan = Offset.zero;
  double _gestureStartScale = 1.0;
  double? _lockedSnap;
  double? _justBrokenSnap;

  double get scale => _scale;
  Offset get pan => _pan;
  bool get isZoomed => _scale > 1.015;
  bool get shouldShowMinimap => _scale >= minimapThreshold;
  bool get isPanLockedAt15x => _scale > 1.405 && _scale < 1.595;
  double? get activeLockedSnap => _lockedSnap;

  /// Computes the scale needed to fill [viewportSize] without black bars for [videoAspect].
  static double computeFitScale(
    Size viewportSize, {
    double videoAspect = 16 / 9,
  }) {
    if (viewportSize.width <= 0 ||
        viewportSize.height <= 0 ||
        videoAspect <= 0) {
      return 1.0;
    }
    final viewportAspect = viewportSize.width / viewportSize.height;
    final ratio = math.max(
      viewportAspect / videoAspect,
      videoAspect / viewportAspect,
    );
    return ratio.clamp(minScale, maxScale);
  }

  /// Returns ordered snap stops applicable to [viewportSize].
  static List<double> snapStopsFor(
    Size viewportSize, {
    double videoAspect = 16 / 9,
  }) {
    final stops = <double>[1.0, 1.5];
    final fit = computeFitScale(viewportSize, videoAspect: videoAspect);
    if (fit > 1.06 && fit < 2.85 && (fit - 1.5).abs() > 0.07) {
      stops.add(fit);
    }
    stops.sort();
    return stops;
  }

  /// Human-readable label for a zoom scale ratio.
  static String labelFor(
    double s,
    Size viewportSize, {
    double videoAspect = 16 / 9,
  }) {
    if ((s - 1.0).abs() <= 0.03) return 'Original';
    final fit = computeFitScale(viewportSize, videoAspect: videoAspect);
    if (fit > 1.06 && (s - fit).abs() <= 0.035) {
      return 'Fill Screen (${s.toStringAsFixed(2)}x)';
    }
    return '${s.toStringAsFixed(2)}x';
  }

  void beginPinch() {
    _gestureStartScale = _scale;
  }

  VideoZoomStepResult updatePinch(
    double gestureScale, {
    required Size viewportSize,
    double videoAspect = 16 / 9,
  }) {
    final rawUnclamped = _gestureStartScale * gestureScale;
    // Allow tactile rubber-band overscroll down to 0.90x while pinching out; springs back to 1.0x on release.
    final raw = rawUnclamped < minScale
        ? (minScale - ((minScale - rawUnclamped) * 0.35)).clamp(
            rubberBandMinScale,
            minScale,
          )
        : rawUnclamped.clamp(minScale, maxScale);
    final stops = snapStopsFor(viewportSize, videoAspect: videoAspect);

    if (raw < minScale) {
      _lockedSnap = null;
      _scale = raw;
      _pan = Offset.zero;
      return VideoZoomStepResult(
        scale: _scale,
        justSnapped: false,
        justUnlocked: false,
        label: 'Original',
      );
    }

    if (_justBrokenSnap != null &&
        (raw - _justBrokenSnap!).abs() >= breakoutDelta) {
      _justBrokenSnap = null;
    }

    if (_lockedSnap != null) {
      if ((raw - _lockedSnap!).abs() < breakoutDelta) {
        _scale = _lockedSnap!;
        return VideoZoomStepResult(
          scale: _scale,
          justSnapped: false,
          justUnlocked: false,
          label: labelFor(_scale, viewportSize, videoAspect: videoAspect),
        );
      }
      _justBrokenSnap = _lockedSnap;
      _lockedSnap = null;
      _scale = raw;
      _clampPan(viewportSize);
      return VideoZoomStepResult(
        scale: _scale,
        justSnapped: false,
        justUnlocked: true,
        label: labelFor(_scale, viewportSize, videoAspect: videoAspect),
      );
    }

    for (final stop in stops) {
      if (_justBrokenSnap != null && (stop - _justBrokenSnap!).abs() < 0.02) {
        continue;
      }
      if ((raw - stop).abs() <= snapTolerance) {
        final changedLock =
            _lockedSnap == null || (_lockedSnap! - stop).abs() > 0.01;
        _lockedSnap = stop;
        _scale = stop;
        if (stop <= 1.01) {
          _pan = Offset.zero;
        } else {
          _clampPan(viewportSize);
        }
        return VideoZoomStepResult(
          scale: _scale,
          justSnapped: changedLock,
          justUnlocked: false,
          label: labelFor(_scale, viewportSize, videoAspect: videoAspect),
        );
      }
    }

    _scale = raw;
    _clampPan(viewportSize);
    return VideoZoomStepResult(
      scale: _scale,
      justSnapped: false,
      justUnlocked: false,
      label: labelFor(_scale, viewportSize, videoAspect: videoAspect),
    );
  }

  /// Returns whether the gesture bounced back from rubber-band underscroll (< 1.0x).
  bool endPinch() {
    _justBrokenSnap = null;
    final bouncedFromMin = _scale < minScale - 0.002;
    if (_scale < 1.02) {
      _scale = 1.0;
      _pan = Offset.zero;
      _lockedSnap = 1.0;
    }
    return bouncedFromMin;
  }

  /// Discrete step zoom for desktop wheel or button adjustments, still honoring snap stops.
  VideoZoomStepResult adjustByStep(
    double delta, {
    required Size viewportSize,
    double videoAspect = 16 / 9,
  }) {
    final prevLock = _lockedSnap;
    final raw = (_scale + delta).clamp(minScale, maxScale);
    final stops = snapStopsFor(viewportSize, videoAspect: videoAspect);
    for (final stop in stops) {
      if (prevLock != null && (stop - prevLock).abs() < 0.02) continue;
      final crossed =
          (delta > 0 && _scale < stop && raw >= stop - 0.04) ||
          (delta < 0 && _scale > stop && raw <= stop + 0.04) ||
          (raw - stop).abs() <= 0.04;
      if (crossed) {
        _lockedSnap = stop;
        _scale = stop;
        if (stop <= 1.01) _pan = Offset.zero;
        _clampPan(viewportSize);
        return VideoZoomStepResult(
          scale: _scale,
          justSnapped: true,
          justUnlocked: false,
          label: labelFor(_scale, viewportSize, videoAspect: videoAspect),
        );
      }
    }
    _lockedSnap = null;
    _scale = raw;
    if (_scale <= 1.02) {
      _scale = 1.0;
      _pan = Offset.zero;
    } else {
      _clampPan(viewportSize);
    }
    return VideoZoomStepResult(
      scale: _scale,
      justSnapped: false,
      justUnlocked: prevLock != null,
      label: labelFor(_scale, viewportSize, videoAspect: videoAspect),
    );
  }

  Offset updatePan(Offset delta, Size viewportSize) {
    if (!isZoomed || isPanLockedAt15x) {
      _pan = Offset.zero;
      return _pan;
    }
    _pan += delta;
    _clampPan(viewportSize);
    return _pan;
  }

  void _clampPan(Size viewportSize) {
    if (!isZoomed ||
        isPanLockedAt15x ||
        viewportSize.width <= 0 ||
        viewportSize.height <= 0) {
      _pan = Offset.zero;
      return;
    }
    final maxX = ((_scale - 1.0) * viewportSize.width) / 2.0;
    final maxY = ((_scale - 1.0) * viewportSize.height) / 2.0;
    _pan = Offset(_pan.dx.clamp(-maxX, maxX), _pan.dy.clamp(-maxY, maxY));
  }

  void reset() {
    _scale = 1.0;
    _pan = Offset.zero;
    _gestureStartScale = 1.0;
    _lockedSnap = null;
    _justBrokenSnap = null;
  }
}
