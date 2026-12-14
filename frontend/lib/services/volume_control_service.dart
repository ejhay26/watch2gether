import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show ValueChanged, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// App-wide media volume controller that takes over Android hardware volume keys
/// (suppressing OS volume UI) and drives an iOS / HyperOS-style floating volume bar.
class VolumeControlService extends ChangeNotifier {
  static const MethodChannel _volumeChannel = MethodChannel('watch2gether/volume');

  double _volume = 0.7;
  double _lastNonZeroVolume = 0.7;
  bool _isVisible = false;
  bool _isCondensed = false;
  bool _isDragging = false;
  bool _isVirtualLandscape = false;
  double _overscroll = 0.0;
  double _dragTravel = 0.0;
  Timer? _hideTimer;
  DateTime? _lastHardwarePressAt;
  DateTime? _lastNativeSyncAt;
  int _consecutivePressCount = 0;
  bool _listenerAttached = false;
  ValueChanged<double>? _playerVolumeCallback;

  double get volume => _volume;
  bool get isMuted => _volume <= 0.005;
  bool get isVisible => _isVisible;
  bool get isCondensed => _isCondensed;
  bool get isDragging => _isDragging;
  bool get isVirtualLandscape => _isVirtualLandscape;
  double get overscroll => _overscroll;

  VolumeControlService() {
    _initPlatformChannel();
  }

  bool get _usesNativeAndroidVolume => !kIsWeb && Platform.isAndroid;

  void _initPlatformChannel() {
    if (_listenerAttached || !_usesNativeAndroidVolume) return;
    _listenerAttached = true;
    _volumeChannel.setMethodCallHandler((call) async {
      if (call.method == 'onHardwareVolumeKey') {
        final args = call.arguments as Map<dynamic, dynamic>?;
        final vol = (args?['volume'] as num?)?.toDouble() ?? _volume;
        final delta = (args?['delta'] as num?)?.toInt() ?? 0;
        final repeat = (args?['repeatCount'] as num?)?.toInt() ?? 0;
        handleHardwareVolumeKey(volume: vol, delta: delta, repeatCount: repeat);
      } else if (call.method == 'onHardwareVolumeKeyUp') {
        if (_overscroll != 0.0) {
          _overscroll = 0.0;
          notifyListeners();
        }
        _scheduleHide(const Duration(milliseconds: 1800));
      }
    });
    _syncFromNative();
  }

  Future<void> _syncFromNative() async {
    if (!_usesNativeAndroidVolume) return;
    try {
      final res = await _volumeChannel.invokeMethod<num>('getVolume');
      if (res != null) {
        _volume = res.toDouble().clamp(0.0, 1.0);
        if (_volume > 0.01) _lastNonZeroVolume = _volume;
        notifyListeners();
      }
    } catch (_) {}
  }

  /// Registers the active player volume setter. On Android the system stream
  /// controls output hardware volume so media_kit remains unattenuated (1.0).
  void attachPlayerVolumeHandler(ValueChanged<double>? cb, {double? initialVolume}) {
    _playerVolumeCallback = cb;
    if (cb == null) return;
    if (_usesNativeAndroidVolume) {
      cb(1.0);
      _syncFromNative();
    } else if (initialVolume != null) {
      _volume = initialVolume.clamp(0.0, 1.0);
      if (_volume > 0.01) _lastNonZeroVolume = _volume;
      notifyListeners();
    }
  }

  void setVirtualLandscape(bool value) {
    if (_isVirtualLandscape == value) return;
    _isVirtualLandscape = value;
    notifyListeners();
  }

  void showExpanded() {
    _isVisible = true;
    _isCondensed = false;
    _overscroll = 0.0;
    _consecutivePressCount = 0;
    notifyListeners();
    _scheduleHide(const Duration(milliseconds: 2400));
  }

  void handleHardwareVolumeKey({
    required double volume,
    required int delta,
    int repeatCount = 0,
  }) {
    final now = DateTime.now();
    final rapid = repeatCount > 0 ||
        (_isVisible &&
            _lastHardwarePressAt != null &&
            now.difference(_lastHardwarePressAt!) < const Duration(milliseconds: 550));
    _lastHardwarePressAt = now;

    if (rapid) {
      _consecutivePressCount++;
      if (repeatCount > 0 || _consecutivePressCount >= 2) {
        _isCondensed = true;
      }
    } else {
      _consecutivePressCount = 1;
      _isCondensed = false;
    }

    _volume = volume.clamp(0.0, 1.0);
    if (_volume > 0.01) {
      _lastNonZeroVolume = _volume;
    }
    _isVisible = true;
    if (delta < 0 && _volume <= 0.001) {
      _overscroll = -0.6;
    } else if (delta > 0 && _volume >= 0.999) {
      _overscroll = 0.6;
    } else {
      _overscroll = 0.0;
    }
    notifyListeners();
    _scheduleHide(const Duration(milliseconds: 1800));
  }

  void adjustByDelta(
    double delta, {
    bool condense = false,
    bool fromContinuousInput = false,
  }) {
    final now = DateTime.now();
    final rapid = fromContinuousInput ||
        (_isVisible &&
            _lastHardwarePressAt != null &&
            now.difference(_lastHardwarePressAt!) < const Duration(milliseconds: 550));
    _lastHardwarePressAt = now;

    if (condense || rapid) {
      _consecutivePressCount++;
      if (condense || _consecutivePressCount >= 2 || fromContinuousInput) {
        _isCondensed = true;
      }
    } else {
      _consecutivePressCount = 1;
      _isCondensed = false;
    }

    final target = (_volume + delta).clamp(0.0, 1.0);
    if (delta < 0 && target <= 0.001 && _volume <= 0.001) {
      _overscroll = -0.6;
    } else if (delta > 0 && target >= 0.999 && _volume >= 0.999) {
      _overscroll = 0.6;
    } else {
      _overscroll = 0.0;
    }

    _applyVolume(target);
    _isVisible = true;
    notifyListeners();
    _scheduleHide(const Duration(milliseconds: 1800));
  }

  void setVolume(double value, {bool showHud = true, bool condense = false}) {
    final target = value.clamp(0.0, 1.0);
    _applyVolume(target);
    _overscroll = 0.0;
    if (showHud) {
      _isVisible = true;
      _isCondensed = condense;
      _scheduleHide(const Duration(milliseconds: 1800));
    }
    notifyListeners();
  }

  void toggleMute() {
    if (_volume > 0.01) {
      _lastNonZeroVolume = _volume;
      setVolume(0.0, showHud: true, condense: false);
    } else {
      final restore = _lastNonZeroVolume > 0.05 ? _lastNonZeroVolume : 0.65;
      setVolume(restore, showHud: true, condense: false);
    }
  }

  void beginDrag() {
    _hideTimer?.cancel();
    _isDragging = true;
    _isVisible = true;
    _dragTravel = 0.0;
    _overscroll = 0.0;
    notifyListeners();
  }

  void updateDragDelta(double normalizedDelta) {
    if (!_isDragging) {
      beginDrag();
    }
    _hideTimer?.cancel();
    _dragTravel += normalizedDelta.abs();
    if (_dragTravel > 0.03) {
      _isCondensed = true;
    }

    final raw = _volume + normalizedDelta;
    if (raw < 0.0) {
      _overscroll = raw.clamp(-0.35, 0.0) * 1.8;
    } else if (raw > 1.0) {
      _overscroll = (raw - 1.0).clamp(0.0, 0.35) * 1.8;
    } else {
      _overscroll = 0.0;
    }

    _applyVolume(raw.clamp(0.0, 1.0), throttleNative: true);
    _isVisible = true;
    notifyListeners();
  }

  void endDrag() {
    if (!_isDragging) return;
    _isDragging = false;
    _overscroll = 0.0;
    _pushNativeVolume(_volume);
    notifyListeners();
    _scheduleHide(const Duration(milliseconds: 1500));
  }

  void _applyVolume(double target, {bool throttleNative = false}) {
    _volume = target;
    if (_volume > 0.01) {
      _lastNonZeroVolume = _volume;
    }
    if (_usesNativeAndroidVolume) {
      final now = DateTime.now();
      if (!throttleNative ||
          _lastNativeSyncAt == null ||
          now.difference(_lastNativeSyncAt!) >= const Duration(milliseconds: 28)) {
        _lastNativeSyncAt = now;
        _pushNativeVolume(target);
      }
    } else {
      _playerVolumeCallback?.call(_volume);
    }
  }

  Future<void> _pushNativeVolume(double target) async {
    if (!_usesNativeAndroidVolume) return;
    try {
      await _volumeChannel.invokeMethod('setVolume', {'volume': target});
    } catch (_) {}
  }

  void _scheduleHide(Duration delay) {
    _hideTimer?.cancel();
    if (_isDragging) return;
    _hideTimer = Timer(delay, () {
      _isVisible = false;
      _isCondensed = false;
      _overscroll = 0.0;
      _consecutivePressCount = 0;
      notifyListeners();
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }
}
