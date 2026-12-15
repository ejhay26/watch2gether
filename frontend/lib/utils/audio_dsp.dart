import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;

/// Audio DSP configuration, 10/15-band equalizer curves, surround virtualization
/// presets, and FFmpeg `lavfi` filter serialization for libmpv.
class AudioDsp {
  AudioDsp._();

  static const double minGainDb = -12.0;
  static const double maxGainDb = 12.0;
  static const int minVolumeBoostPercent = 100;
  static const int maxVolumeBoostPercent = 250;

  static const List<int> eq10BandsHz = [
    31,
    62,
    125,
    250,
    500,
    1000,
    2000,
    4000,
    8000,
    16000,
  ];

  static const List<int> eq15BandsHz = [
    25,
    40,
    63,
    100,
    160,
    250,
    400,
    630,
    1000,
    1600,
    2500,
    4000,
    6300,
    10000,
    16000,
  ];

  static const Map<String, List<double>> eqPresets10 = {
    'Flat': [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
    'Cinema': [3.5, 3.0, 2.0, 0.5, -0.5, 0.5, 2.0, 3.0, 2.5, 1.5],
    'Bass Boost': [6.5, 5.5, 4.0, 2.0, 0.5, 0.0, 0.0, 0.5, 1.0, 1.0],
    'Vocal Clarity': [-3.0, -2.5, -1.5, 0.5, 2.5, 4.0, 4.5, 3.0, 1.0, -0.5],
    'Treble Boost': [0.0, 0.0, 0.0, 0.0, 0.5, 1.5, 3.0, 4.5, 5.5, 6.0],
    'Night Mode': [-4.0, -2.5, 0.0, 1.5, 2.5, 3.0, 2.0, 1.0, -1.5, -3.0],
    'Rock': [4.5, 3.5, 2.0, -0.5, -1.5, 0.5, 2.5, 3.5, 4.0, 4.0],
    'Pop': [-1.0, 1.5, 3.0, 3.5, 2.0, -0.5, -1.0, 1.5, 2.5, 3.0],
    'Classical': [3.5, 2.5, 1.5, 0.5, -0.5, -0.5, 0.5, 2.0, 3.0, 3.5],
    'Electronic': [5.0, 4.0, 1.5, -1.5, -1.0, 1.0, 0.5, 2.5, 4.5, 5.0],
  };

  static const List<({String id, String label, String description})> surroundModes = [
    (id: 'off', label: 'Off', description: 'Unprocessed stereo or original mix'),
    (id: 'cinema', label: 'Cinema', description: 'Wide theater stage & subtle depth'),
    (id: 'wide', label: 'Wide Stereo', description: 'Expanded stereo separation'),
    (id: 'headphone', label: 'Headphone 3D', description: 'Crossfeed spatial stage for headphones'),
    (id: 'concert', label: 'Concert Hall', description: 'Rich acoustic ambience & space'),
  ];

  static List<int> frequenciesFor(int bandCount) =>
      bandCount == 15 ? eq15BandsHz : eq10BandsHz;

  static String formatFreqLabel(int hz) {
    if (hz >= 1000) {
      final k = hz / 1000.0;
      if ((k - k.roundToDouble()).abs() < 0.05) {
        return '${k.round()}k';
      }
      return '${k.toStringAsFixed(1)}k';
    }
    return '$hz';
  }

  static List<double> presetBandsFor(String presetName, int bandCount) {
    final base10 = eqPresets10[presetName] ?? eqPresets10['Flat']!;
    if (bandCount == 10) {
      return List<double>.from(base10);
    }
    return resampleEqBands(base10, bandCount);
  }

  /// Linearly resamples a 10- or 15-band EQ curve to [targetCount] bands.
  static List<double> resampleEqBands(List<double> bands, int targetCount) {
    final count = targetCount == 15 ? 15 : 10;
    if (bands.isEmpty) {
      return List<double>.filled(count, 0.0);
    }
    if (bands.length == count) {
      return bands.map((v) => v.clamp(minGainDb, maxGainDb)).toList();
    }
    if (bands.length == 1) {
      return List<double>.filled(count, bands.first.clamp(minGainDb, maxGainDb));
    }
    final out = <double>[];
    for (int i = 0; i < count; i++) {
      final pos = (i * (bands.length - 1)) / (count - 1);
      final lo = pos.floor().clamp(0, bands.length - 1);
      final hi = pos.ceil().clamp(0, bands.length - 1);
      final t = pos - lo;
      final val = bands[lo] + (bands[hi] - bands[lo]) * t;
      final snapped = ((val * 2.0).round() / 2.0).clamp(minGainDb, maxGainDb);
      out.add(snapped);
    }
    return out;
  }

  /// Builds an FFmpeg `lavfi=[...]` audio filter graph for libmpv.
  /// Returns an empty string when all DSP controls are neutral.
  static String buildMpvAudioFilter({
    int volumeBoostPercent = 100,
    bool eqEnabled = false,
    int eqBandCount = 10,
    List<double> eqBandGains = const [],
    double bassGainDb = 0.0,
    double midGainDb = 0.0,
    double trebleGainDb = 0.0,
    String surroundMode = 'off',
    double surroundStrength = 0.5,
  }) {
    final filters = <String>[];

    if (eqEnabled) {
      final freqs = frequenciesFor(eqBandCount);
      final normalized = resampleEqBands(
        eqBandGains.isEmpty ? List<double>.filled(freqs.length, 0.0) : eqBandGains,
        freqs.length,
      );
      final qWidth = freqs.length == 15 ? '2.2' : '1.4';
      for (int i = 0; i < freqs.length; i++) {
        final g = normalized[i].clamp(minGainDb, maxGainDb);
        if (g.abs() >= 0.1) {
          filters.add('equalizer=f=${freqs[i]}:t=q:w=$qWidth:g=${g.toStringAsFixed(1)}');
        }
      }
    }

    final bass = bassGainDb.clamp(minGainDb, maxGainDb);
    if (bass.abs() >= 0.1) {
      filters.add('bass=g=${bass.toStringAsFixed(1)}:f=100:w=0.6');
    }

    final mid = midGainDb.clamp(minGainDb, maxGainDb);
    if (mid.abs() >= 0.1) {
      filters.add('equalizer=f=1000:t=q:w=1.0:g=${mid.toStringAsFixed(1)}');
    }

    final treble = trebleGainDb.clamp(minGainDb, maxGainDb);
    if (treble.abs() >= 0.1) {
      filters.add('treble=g=${treble.toStringAsFixed(1)}:f=6000:w=0.6');
    }

    final mode = surroundMode.trim().toLowerCase();
    final s = surroundStrength.clamp(0.0, 1.0);
    if (mode != 'off' && s > 0.02) {
      switch (mode) {
        case 'cinema':
          filters.add('extrastereo=m=${(1.0 + s * 1.4).toStringAsFixed(2)}');
          filters.add('aecho=0.8:0.88:26:${(0.10 + s * 0.14).toStringAsFixed(2)}');
          break;
        case 'wide':
          filters.add('extrastereo=m=${(1.0 + s * 1.8).toStringAsFixed(2)}');
          break;
        case 'headphone':
          filters.add(
            'stereowiden=delay=18:feedback=${(0.18 + s * 0.22).toStringAsFixed(2)}:crossfeed=${(0.25 + s * 0.20).toStringAsFixed(2)}:drymix=0.8',
          );
          break;
        case 'concert':
          filters.add('extrastereo=m=${(1.0 + s * 1.1).toStringAsFixed(2)}');
          filters.add('aecho=0.8:0.85:${(35 + s * 35).round()}:${(0.18 + s * 0.18).toStringAsFixed(2)}');
          break;
      }
    }

    final boost = volumeBoostPercent.clamp(minVolumeBoostPercent, maxVolumeBoostPercent);
    if (boost > 100) {
      filters.add('volume=${(boost / 100.0).toStringAsFixed(2)}');
      filters.add('alimiter=limit=0.95:attack=5:release=50');
    }

    if (filters.isEmpty) return '';
    return 'lavfi=[${filters.join(',')}]';
  }
}

/// Platform-appropriate label for desktop hardware video acceleration settings.
String platformHardwareAccelTitle() {
  if (!kIsWeb && Platform.isMacOS) {
    return 'Hardware Acceleration (Metal / VideoToolbox)';
  }
  if (!kIsWeb && Platform.isWindows) {
    return 'Hardware Acceleration (Direct3D 11)';
  }
  if (!kIsWeb && Platform.isLinux) {
    return 'Hardware Acceleration (VA-API / OpenGL)';
  }
  return 'Hardware Acceleration';
}

/// Platform-appropriate description for hardware acceleration settings.
String platformHardwareAccelSubtitle() {
  if (!kIsWeb && Platform.isMacOS) {
    return 'Use Apple VideoToolbox GPU decoding and Metal rendering on macOS';
  }
  if (!kIsWeb && Platform.isWindows) {
    return 'Use Direct3D 11 GPU decoding for smooth 1080p 60fps streaming';
  }
  if (!kIsWeb && Platform.isLinux) {
    return 'Use GPU video decoding for smooth 1080p 60fps streaming';
  }
  return 'Use device GPU decoding for smooth video streaming';
}
