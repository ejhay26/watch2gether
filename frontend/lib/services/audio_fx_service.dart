import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'settings_service.dart';
import '../utils/audio_dsp.dart';

/// Native Android AudioFX bridge (`LoudnessEnhancer`, `Equalizer`, `BassBoost`, `Virtualizer`).
/// No-ops gracefully on non-Android platforms or unit test environments without a platform plugin.
class AudioFxService {
  AudioFxService._();
  static final AudioFxService instance = AudioFxService._();

  static const MethodChannel _channel = MethodChannel('watch2gether/audio_fx');

  bool _queried = false;
  bool _supported = false;
  int _minLevelMb = -1500;
  int _maxLevelMb = 1500;
  List<int> _centerFreqsHz = const [60, 230, 910, 3600, 14000];

  bool get isSupported => !kIsWeb && Platform.isAndroid && _supported;

  Future<void> _ensureCapabilities() async {
    if (!AudioDsp.supportsAndroidHardwareAudioFx) return;
    if (_queried) return;
    _queried = true;
    try {
      final resp = await _channel.invokeMapMethod<String, dynamic>('getCapabilities');
      if (resp != null && resp['supported'] == true) {
        _supported = true;
        _minLevelMb = (resp['minLevelMb'] as num?)?.toInt() ?? -1500;
        _maxLevelMb = (resp['maxLevelMb'] as num?)?.toInt() ?? 1500;
        final rawFreqs = resp['centerFreqsHz'] as List?;
        if (rawFreqs != null && rawFreqs.isNotEmpty) {
          _centerFreqsHz = rawFreqs.map((e) => (e as num).toInt()).toList();
        }
      }
    } on MissingPluginException {
      _supported = false;
    } catch (_) {
      _supported = false;
    }
  }

  Future<void> applyFromSettings(SettingsService settings) async {
    if (!AudioDsp.supportsAndroidHardwareAudioFx) return;
    await _ensureCapabilities();
    if (!_supported) return;

    final bandLevels = AudioDsp.computeAndroidHardwareBandLevels(
      bandCenterFreqsHz: _centerFreqsHz,
      minLevelMb: _minLevelMb,
      maxLevelMb: _maxLevelMb,
      eqEnabled: settings.eqEnabled,
      eqBandCount: settings.eqBandCount,
      eqBandGains: settings.eqBandGains,
      bassGainDb: settings.bassGainDb,
      midGainDb: settings.midGainDb,
      trebleGainDb: settings.trebleGainDb,
    );

    final bassPosDb = settings.bassGainDb.clamp(0.0, AudioDsp.maxGainDb);
    final bassStrength = ((bassPosDb / AudioDsp.maxGainDb) * 1000.0).round().clamp(0, 1000);

    final mode = settings.surroundMode.trim().toLowerCase();
    final virtualizerStrength = mode == 'off'
        ? 0
        : (settings.surroundStrength.clamp(0.0, 1.0) * 1000.0).round().clamp(0, 1000);

    // Additional LoudnessEnhancer DRC headroom above 100% (paired with mpv volume-max)
    final boost = settings.volumeBoostPercent.clamp(100, AudioDsp.maxVolumeBoostPercent);
    final loudnessGainMb = boost <= 100 ? 0 : ((boost - 100) * 4).round().clamp(0, 600);

    try {
      await _channel.invokeMethod('applyEffects', {
        'eqEnabled': settings.eqEnabled,
        'bandLevelsMb': bandLevels,
        'bassStrength': bassStrength,
        'virtualizerStrength': virtualizerStrength,
        'loudnessGainMb': loudnessGainMb,
      });
    } on MissingPluginException {
      _supported = false;
    } catch (_) {}
  }

  Future<void> release() async {
    if (!AudioDsp.supportsAndroidHardwareAudioFx) return;
    try {
      await _channel.invokeMethod('release');
    } catch (_) {}
  }
}
