import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/theme.dart';
import '../models/settings_model.dart';
import '../utils/audio_dsp.dart';
import 'api_service.dart';

class SettingsService extends ChangeNotifier {
  static const String _keyLiquidGlass = 'settings_liquid_glass';
  static const String _keyUiSurfaceStyle = 'settings_ui_surface_style';
  static const String _keyAutoSyncParty = 'settings_auto_sync_party';
  static const String _keyHardwareAccel = 'settings_hardware_accel';
  static const String _keySubtitlesEnabled = 'settings_subtitles_enabled';
  static const String _keyDefaultQuality = 'settings_default_quality';
  static const String _keySeekDuration = 'settings_seek_duration';
  static const String _keyAutoHideDuration = 'settings_auto_hide_duration';
  static const String _keyAutoPlayNext = 'settings_auto_play_next';
  static const String _keySubFontSize = 'settings_sub_font_size';
  static const String _keySubTextColor = 'settings_sub_text_color';
  static const String _keySubBgOpacity = 'settings_sub_bg_opacity';
  static const String _keySubBottomPadding = 'settings_sub_bottom_padding';
  static const String _keySubDelaySeconds = 'settings_sub_delay_seconds';
  static const String _keyAutoPipEnabled = 'settings_auto_pip_enabled';
  static const String _keyDarkMode = 'settings_dark_mode';
  static const String _keyLgBlur = 'settings_lg_blur';
  static const String _keyLgDepth = 'settings_lg_depth';
  static const String _keyLgDispersion = 'settings_lg_dispersion';
  static const String _keyLgMagnification = 'settings_lg_magnification';
  static const String _keyAlwaysOnTopMiniPlayer =
      'settings_always_on_top_mini_player';
  static const String _keyVolumeBoost = 'settings_audio_volume_boost';
  static const String _keyEqEnabled = 'settings_audio_eq_enabled';
  static const String _keyEqBandCount = 'settings_audio_eq_bands';
  static const String _keyEqPreset = 'settings_audio_eq_preset';
  static const String _keyEqBandGains = 'settings_audio_eq_gains';
  static const String _keyBassGain = 'settings_audio_bass_db';
  static const String _keyMidGain = 'settings_audio_mid_db';
  static const String _keyTrebleGain = 'settings_audio_treble_db';
  static const String _keySurroundMode = 'settings_audio_surround_mode';
  static const String _keySurroundStrength = 'settings_audio_surround_strength';
  static const String _keyShowIntimateContent =
      'settings_show_intimate_content';
  static const String _keyAmbientMode = 'settings_ambient_mode';
  static const String _keyPreferOfflineDownloads =
      'settings_prefer_offline_downloads';
  static const String _keyAutoSkipIntro = 'settings_auto_skip_intro';
  static const String _keyAutoSkipOutro = 'settings_auto_skip_outro';

  static const double defaultLiquidGlassBlur = 2.2;
  static const double defaultLiquidGlassDepth = 1.26;
  static const double defaultLiquidGlassDispersion = 2.4;
  static const double defaultLiquidGlassMagnification = 1.04;

  UiSurfaceStyle _surfaceStyle = UiSurfaceStyle.frosted;
  bool _autoSyncParty = true;
  bool _hardwareAccel = true;
  bool _subtitlesEnabled = true;
  String _defaultQuality = 'Auto';
  int _seekDurationSeconds = 10;
  double _autoHideControlsSeconds = 3.5;
  bool _autoPlayNextEpisode = true;
  double _subtitleFontSize = 30.0;
  int _subtitleTextColor = 0xFFFFFFFF;
  double _subtitleBackgroundOpacity = 0.5;
  double _subtitleBottomPadding = 24.0;
  double _subtitleDelaySeconds = 0.0;
  bool _autoPipEnabled = true;
  bool _darkMode = true;
  double _liquidGlassBlur = defaultLiquidGlassBlur;
  double _liquidGlassDepth = defaultLiquidGlassDepth;
  double _liquidGlassDispersion = defaultLiquidGlassDispersion;
  double _liquidGlassMagnification = defaultLiquidGlassMagnification;
  bool _alwaysOnTopMiniPlayer = true;
  int _volumeBoostPercent = 100;
  bool _eqEnabled = false;
  int _eqBandCount = 10;
  String _eqPreset = 'Flat';
  List<double> _eqBandGains = List<double>.filled(10, 0.0);
  double _bassGainDb = 0.0;
  double _midGainDb = 0.0;
  double _trebleGainDb = 0.0;
  String _surroundMode = 'off';
  double _surroundStrength = 0.5;
  bool _showIntimateContent = false;
  bool _ambientMode = true;
  bool _preferOfflineDownloads = true;
  bool _autoSkipIntro = false;
  bool _autoSkipOutro = false;
  bool _isLoaded = false;

  UiSurfaceStyle get surfaceStyle => _surfaceStyle;
  bool get liquidGlass => _surfaceStyle != UiSurfaceStyle.solid;
  bool get isLiquidGlassEngine => _surfaceStyle == UiSurfaceStyle.liquidGlass;
  bool get isFrosted => _surfaceStyle == UiSurfaceStyle.frosted;
  bool get autoSyncParty => _autoSyncParty;
  bool get hardwareAccel => _hardwareAccel;
  bool get subtitlesEnabled => _subtitlesEnabled;
  String get defaultQuality => _defaultQuality;
  int get seekDurationSeconds => _seekDurationSeconds;
  double get autoHideControlsSeconds => _autoHideControlsSeconds;
  bool get autoPlayNextEpisode => _autoPlayNextEpisode;
  double get subtitleFontSize => _subtitleFontSize;
  int get subtitleTextColor => _subtitleTextColor;
  double get subtitleBackgroundOpacity => _subtitleBackgroundOpacity;
  double get subtitleBottomPadding => _subtitleBottomPadding;
  double get subtitleDelaySeconds => _subtitleDelaySeconds;
  bool get autoPipEnabled => _autoPipEnabled;
  bool get darkMode => _darkMode;
  double get liquidGlassBlur => _liquidGlassBlur;
  double get liquidGlassDepth => _liquidGlassDepth;
  double get liquidGlassDispersion => _liquidGlassDispersion;
  double get liquidGlassMagnification => _liquidGlassMagnification;
  bool get alwaysOnTopMiniPlayer => _alwaysOnTopMiniPlayer;
  int get volumeBoostPercent => _volumeBoostPercent;
  bool get eqEnabled => _eqEnabled;
  int get eqBandCount => _eqBandCount;
  String get eqPreset => _eqPreset;
  List<double> get eqBandGains => List<double>.unmodifiable(_eqBandGains);
  double get bassGainDb => _bassGainDb;
  double get midGainDb => _midGainDb;
  double get trebleGainDb => _trebleGainDb;
  String get surroundMode => _surroundMode;
  double get surroundStrength => _surroundStrength;
  bool get showIntimateContent => _showIntimateContent;
  bool get ambientMode => _ambientMode;
  bool get preferOfflineDownloads => _preferOfflineDownloads;
  bool get autoSkipIntro => _autoSkipIntro;
  bool get autoSkipOutro => _autoSkipOutro;
  bool get isLoaded => _isLoaded;

  @override
  void notifyListeners() {
    AppColors.glassContrast = _surfaceStyle == UiSurfaceStyle.liquidGlass;
    super.notifyListeners();
  }

  SettingsService({
    bool? initialDarkMode,
    UiSurfaceStyle? initialSurfaceStyle,
    double? initialLiquidGlassBlur,
    double? initialLiquidGlassDepth,
    double? initialLiquidGlassDispersion,
    double? initialLiquidGlassMagnification,
  }) {
    if (initialDarkMode != null) {
      _darkMode = initialDarkMode;
    }
    if (initialSurfaceStyle != null) {
      _surfaceStyle = initialSurfaceStyle;
      AppColors.glassContrast =
          initialSurfaceStyle == UiSurfaceStyle.liquidGlass;
    }
    if (initialLiquidGlassBlur != null) {
      _liquidGlassBlur = initialLiquidGlassBlur.clamp(0.0, 10.0);
    }
    if (initialLiquidGlassDepth != null) {
      _liquidGlassDepth = initialLiquidGlassDepth.clamp(1.0, 1.5);
    }
    if (initialLiquidGlassDispersion != null) {
      _liquidGlassDispersion = initialLiquidGlassDispersion.clamp(0.0, 8.0);
    }
    if (initialLiquidGlassMagnification != null) {
      _liquidGlassMagnification = initialLiquidGlassMagnification.clamp(
        1.0,
        1.15,
      );
    }
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final legacyGlass = prefs.getBool(_keyLiquidGlass) ?? true;
      _surfaceStyle = UiSurfaceStyle.fromStorage(
        prefs.getString(_keyUiSurfaceStyle),
        fallbackGlass: legacyGlass,
      );
      _autoSyncParty = prefs.getBool(_keyAutoSyncParty) ?? true;
      _hardwareAccel = prefs.getBool(_keyHardwareAccel) ?? true;
      _subtitlesEnabled = prefs.getBool(_keySubtitlesEnabled) ?? true;
      _defaultQuality = prefs.getString(_keyDefaultQuality) ?? 'Auto';
      _seekDurationSeconds = prefs.getInt(_keySeekDuration) ?? 10;
      _autoHideControlsSeconds = prefs.getDouble(_keyAutoHideDuration) ?? 3.5;
      _autoPlayNextEpisode = prefs.getBool(_keyAutoPlayNext) ?? true;
      _subtitleFontSize = prefs.getDouble(_keySubFontSize) ?? 30.0;
      _subtitleTextColor = prefs.getInt(_keySubTextColor) ?? 0xFFFFFFFF;
      _subtitleBackgroundOpacity = prefs.getDouble(_keySubBgOpacity) ?? 0.5;
      _subtitleBottomPadding = prefs.getDouble(_keySubBottomPadding) ?? 24.0;
      _subtitleDelaySeconds = prefs.getDouble(_keySubDelaySeconds) ?? 0.0;
      _autoPipEnabled = prefs.getBool(_keyAutoPipEnabled) ?? true;
      _darkMode = prefs.getBool(_keyDarkMode) ?? true;
      _liquidGlassBlur = (prefs.getDouble(_keyLgBlur) ?? defaultLiquidGlassBlur)
          .clamp(0.0, 10.0);
      _liquidGlassDepth =
          (prefs.getDouble(_keyLgDepth) ?? defaultLiquidGlassDepth).clamp(
            1.0,
            1.5,
          );
      _liquidGlassDispersion =
          (prefs.getDouble(_keyLgDispersion) ?? defaultLiquidGlassDispersion)
              .clamp(0.0, 8.0);
      _liquidGlassMagnification =
          (prefs.getDouble(_keyLgMagnification) ??
                  defaultLiquidGlassMagnification)
              .clamp(1.0, 1.15);
      _alwaysOnTopMiniPlayer = prefs.getBool(_keyAlwaysOnTopMiniPlayer) ?? true;
      _volumeBoostPercent = (prefs.getInt(_keyVolumeBoost) ?? 100).clamp(
        100,
        250,
      );
      _eqEnabled = prefs.getBool(_keyEqEnabled) ?? false;
      _eqBandCount = (prefs.getInt(_keyEqBandCount) ?? 10) == 15 ? 15 : 10;
      _eqPreset = prefs.getString(_keyEqPreset) ?? 'Flat';
      _eqBandGains = _decodeBandGains(
        prefs.getString(_keyEqBandGains),
        _eqBandCount,
      );
      _bassGainDb = (prefs.getDouble(_keyBassGain) ?? 0.0).clamp(-12.0, 12.0);
      _midGainDb = (prefs.getDouble(_keyMidGain) ?? 0.0).clamp(-12.0, 12.0);
      _trebleGainDb = (prefs.getDouble(_keyTrebleGain) ?? 0.0).clamp(
        -12.0,
        12.0,
      );
      _surroundMode = prefs.getString(_keySurroundMode) ?? 'off';
      _surroundStrength = (prefs.getDouble(_keySurroundStrength) ?? 0.5).clamp(
        0.0,
        1.0,
      );
      _showIntimateContent = prefs.getBool(_keyShowIntimateContent) ?? false;
      _ambientMode = prefs.getBool(_keyAmbientMode) ?? true;
      _preferOfflineDownloads =
          prefs.getBool(_keyPreferOfflineDownloads) ?? true;
      _autoSkipIntro = prefs.getBool(_keyAutoSkipIntro) ?? false;
      _autoSkipOutro = prefs.getBool(_keyAutoSkipOutro) ?? false;
      ApiService().setIncludeIntimateContent(_showIntimateContent);
      _isLoaded = true;
      notifyListeners();

      // If user is authenticated, sync with database
      await syncWithRemote();
    } catch (e) {
      _isLoaded = true;
      notifyListeners();
    }
  }

  Future<void> syncWithRemote() async {
    try {
      final remote = await ApiService().getUserSettings();
      if (remote != null) {
        _surfaceStyle = remote.surfaceStyle;
        _autoSyncParty = remote.autoSyncParty;
        _hardwareAccel = remote.hardwareAccel;
        _subtitlesEnabled = remote.subtitlesEnabled;
        _defaultQuality = remote.defaultQuality;
        _seekDurationSeconds = remote.seekDurationSeconds;
        _autoHideControlsSeconds = remote.autoHideControlsSeconds;
        _autoPlayNextEpisode = remote.autoPlayNextEpisode;
        _subtitleFontSize = remote.subtitleFontSize;
        _subtitleTextColor = remote.subtitleTextColor;
        _subtitleBackgroundOpacity = remote.subtitleBackgroundOpacity;
        _subtitleBottomPadding = remote.subtitleBottomPadding;
        _subtitleDelaySeconds = remote.subtitleDelaySeconds;
        _autoPipEnabled = remote.autoPipEnabled;
        _darkMode = remote.darkMode;
        _liquidGlassBlur = remote.liquidGlassBlur.clamp(0.0, 10.0);
        _liquidGlassDepth = remote.liquidGlassDepth.clamp(1.0, 1.5);
        _liquidGlassDispersion = remote.liquidGlassDispersion.clamp(0.0, 8.0);
        _surroundMode = remote.surroundMode;
        _surroundStrength = remote.surroundStrength;
        _showIntimateContent = remote.showIntimateContent;
        _ambientMode = remote.ambientMode;
        _preferOfflineDownloads = remote.preferOfflineDownloads;
        _autoSkipIntro = remote.autoSkipIntro;
        _autoSkipOutro = remote.autoSkipOutro;
        ApiService().setIncludeIntimateContent(_showIntimateContent);

        // Cache locally
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(
          _keyLiquidGlass,
          _surfaceStyle != UiSurfaceStyle.solid,
        );
        await prefs.setString(_keyUiSurfaceStyle, _surfaceStyle.storageValue);
        await prefs.setBool(_keyAutoSyncParty, _autoSyncParty);
        await prefs.setBool(_keyHardwareAccel, _hardwareAccel);
        await prefs.setBool(_keySubtitlesEnabled, _subtitlesEnabled);
        await prefs.setString(_keyDefaultQuality, _defaultQuality);
        await prefs.setInt(_keySeekDuration, _seekDurationSeconds);
        await prefs.setDouble(_keyAutoHideDuration, _autoHideControlsSeconds);
        await prefs.setBool(_keyAutoPlayNext, _autoPlayNextEpisode);
        await prefs.setDouble(_keySubFontSize, _subtitleFontSize);
        await prefs.setInt(_keySubTextColor, _subtitleTextColor);
        await prefs.setDouble(_keySubBgOpacity, _subtitleBackgroundOpacity);
        await prefs.setDouble(_keySubBottomPadding, _subtitleBottomPadding);
        await prefs.setDouble(_keySubDelaySeconds, _subtitleDelaySeconds);
        await prefs.setBool(_keyAutoPipEnabled, _autoPipEnabled);
        await prefs.setBool(_keyDarkMode, _darkMode);
        await prefs.setDouble(_keyLgBlur, _liquidGlassBlur);
        await prefs.setDouble(_keyLgDepth, _liquidGlassDepth);
        await prefs.setDouble(_keyLgDispersion, _liquidGlassDispersion);
        await prefs.setDouble(_keyLgMagnification, _liquidGlassMagnification);
        await prefs.setBool(_keyShowIntimateContent, _showIntimateContent);
        await prefs.setBool(_keyAmbientMode, _ambientMode);
        await prefs.setBool(
          _keyPreferOfflineDownloads,
          _preferOfflineDownloads,
        );
        await prefs.setBool(_keyAutoSkipIntro, _autoSkipIntro);
        await prefs.setBool(_keyAutoSkipOutro, _autoSkipOutro);

        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> setSurfaceStyle(UiSurfaceStyle style) async {
    if (_surfaceStyle == style) return;
    _surfaceStyle = style;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyUiSurfaceStyle, style.storageValue);
      await prefs.setBool(_keyLiquidGlass, style != UiSurfaceStyle.solid);
    } catch (_) {}
    _pushToRemote();
  }

  Future<void> setLiquidGlass(bool value) async {
    await setSurfaceStyle(
      value ? UiSurfaceStyle.frosted : UiSurfaceStyle.solid,
    );
  }

  Future<void> setAutoSyncParty(bool value) async {
    if (_autoSyncParty == value) return;
    _autoSyncParty = value;
    notifyListeners();
    _persistLocally(_keyAutoSyncParty, value);
    _pushToRemote();
  }

  Future<void> setHardwareAccel(bool value) async {
    if (_hardwareAccel == value) return;
    _hardwareAccel = value;
    notifyListeners();
    _persistLocally(_keyHardwareAccel, value);
    _pushToRemote();
  }

  Future<void> setSubtitlesEnabled(bool value) async {
    if (_subtitlesEnabled == value) return;
    _subtitlesEnabled = value;
    notifyListeners();
    _persistLocally(_keySubtitlesEnabled, value);
    _pushToRemote();
  }

  Future<void> setDefaultQuality(String value) async {
    if (_defaultQuality == value) return;
    _defaultQuality = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyDefaultQuality, value);
    } catch (_) {}
    _pushToRemote();
  }

  Future<void> setSeekDurationSeconds(int value) async {
    if (_seekDurationSeconds == value) return;
    _seekDurationSeconds = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keySeekDuration, value);
    } catch (_) {}
    _pushToRemote();
  }

  Future<void> setAutoHideControlsSeconds(double value) async {
    if (_autoHideControlsSeconds == value) return;
    _autoHideControlsSeconds = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_keyAutoHideDuration, value);
    } catch (_) {}
    _pushToRemote();
  }

  Future<void> setAutoPlayNextEpisode(bool value) async {
    if (_autoPlayNextEpisode == value) return;
    _autoPlayNextEpisode = value;
    notifyListeners();
    _persistLocally(_keyAutoPlayNext, value);
    _pushToRemote();
  }

  Future<void> setSubtitleFontSize(double value) async {
    if (_subtitleFontSize == value) return;
    _subtitleFontSize = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_keySubFontSize, value);
    } catch (_) {}
    _pushToRemote();
  }

  Future<void> setSubtitleTextColor(int value) async {
    if (_subtitleTextColor == value) return;
    _subtitleTextColor = value;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_keySubTextColor, value);
    } catch (_) {}
    _pushToRemote();
  }

  Future<void> setSubtitleBackgroundOpacity(double value) async {
    if (_subtitleBackgroundOpacity == value) return;
    _subtitleBackgroundOpacity = value;
    notifyListeners();
    _persistDouble(_keySubBgOpacity, value);
    _pushToRemote();
  }

  Future<void> setSubtitleBottomPadding(double value) async {
    final clamped = value.clamp(8.0, 96.0);
    if (_subtitleBottomPadding == clamped) return;
    _subtitleBottomPadding = clamped;
    notifyListeners();
    _persistDouble(_keySubBottomPadding, clamped);
    _pushToRemote();
  }

  Future<void> setSubtitleDelaySeconds(double value) async {
    final rounded = (value * 10).round() / 10.0;
    final clamped = rounded.clamp(-5.0, 5.0);
    if (_subtitleDelaySeconds == clamped) return;
    _subtitleDelaySeconds = clamped;
    notifyListeners();
    _persistDouble(_keySubDelaySeconds, clamped);
    _pushToRemote();
  }

  Future<void> setAutoPipEnabled(bool value) async {
    if (_autoPipEnabled == value) return;
    _autoPipEnabled = value;
    notifyListeners();
    _persistLocally(_keyAutoPipEnabled, value);
    _pushToRemote();
  }

  Future<void> setDarkMode(bool value) async {
    if (_darkMode == value) return;
    _darkMode = value;
    notifyListeners();
    _persistLocally(_keyDarkMode, value);
    _pushToRemote();
  }

  Future<void> setLiquidGlassBlur(double value) async {
    final clamped = ((value * 10).round() / 10.0).clamp(0.0, 10.0);
    if (_liquidGlassBlur == clamped) return;
    _liquidGlassBlur = clamped;
    notifyListeners();
    await _persistDouble(_keyLgBlur, clamped);
    _pushToRemote();
  }

  Future<void> setLiquidGlassDepth(double value) async {
    final clamped = ((value * 100).round() / 100.0).clamp(1.0, 1.5);
    if (_liquidGlassDepth == clamped) return;
    _liquidGlassDepth = clamped;
    notifyListeners();
    await _persistDouble(_keyLgDepth, clamped);
    _pushToRemote();
  }

  Future<void> setLiquidGlassDispersion(double value) async {
    final clamped = ((value * 10).round() / 10.0).clamp(0.0, 8.0);
    if (_liquidGlassDispersion == clamped) return;
    _liquidGlassDispersion = clamped;
    notifyListeners();
    await _persistDouble(_keyLgDispersion, clamped);
    _pushToRemote();
  }

  Future<void> setLiquidGlassMagnification(double value) async {
    final clamped = ((value * 100).round() / 100.0).clamp(1.0, 1.15);
    if (_liquidGlassMagnification == clamped) return;
    _liquidGlassMagnification = clamped;
    notifyListeners();
    await _persistDouble(_keyLgMagnification, clamped);
    _pushToRemote();
  }

  Future<void> resetLiquidGlassDefaults() async {
    _liquidGlassBlur = defaultLiquidGlassBlur;
    _liquidGlassDepth = defaultLiquidGlassDepth;
    _liquidGlassDispersion = defaultLiquidGlassDispersion;
    _liquidGlassMagnification = defaultLiquidGlassMagnification;
    notifyListeners();
    await Future.wait([
      _persistDouble(_keyLgBlur, _liquidGlassBlur),
      _persistDouble(_keyLgDepth, _liquidGlassDepth),
      _persistDouble(_keyLgDispersion, _liquidGlassDispersion),
      _persistDouble(_keyLgMagnification, _liquidGlassMagnification),
    ]);
    _pushToRemote();
  }

  List<double> _decodeBandGains(String? raw, int bandCount) {
    if (raw == null || raw.isEmpty) {
      return List<double>.filled(bandCount, 0.0);
    }
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final list = decoded
          .map(
            (e) => ((e as num?)?.toDouble() ?? 0.0).clamp(
              AudioDsp.minGainDb,
              AudioDsp.maxGainDb,
            ),
          )
          .toList();
      return AudioDsp.resampleEqBands(list, bandCount);
    } catch (_) {
      return List<double>.filled(bandCount, 0.0);
    }
  }

  Future<void> setAlwaysOnTopMiniPlayer(bool value) async {
    if (_alwaysOnTopMiniPlayer == value) return;
    _alwaysOnTopMiniPlayer = value;
    notifyListeners();
    await _persistLocally(_keyAlwaysOnTopMiniPlayer, value);
    _pushToRemote();
  }

  Future<void> setVolumeBoostPercent(int value) async {
    final clamped = value.clamp(
      AudioDsp.minVolumeBoostPercent,
      AudioDsp.maxVolumeBoostPercent,
    );
    if (_volumeBoostPercent == clamped) return;
    _volumeBoostPercent = clamped;
    notifyListeners();
    await _persistInt(_keyVolumeBoost, clamped);
    _pushToRemote();
  }

  Future<void> setEqEnabled(bool value) async {
    if (_eqEnabled == value) return;
    _eqEnabled = value;
    notifyListeners();
    await _persistLocally(_keyEqEnabled, value);
    _pushToRemote();
  }

  Future<void> setEqBandCount(int count) async {
    final nextCount = count == 15 ? 15 : 10;
    if (_eqBandCount == nextCount) return;
    _eqBandCount = nextCount;
    _eqBandGains = _eqPreset == 'Custom'
        ? AudioDsp.resampleEqBands(_eqBandGains, nextCount)
        : AudioDsp.presetBandsFor(_eqPreset, nextCount);
    notifyListeners();
    await Future.wait([
      _persistInt(_keyEqBandCount, nextCount),
      _persistString(_keyEqBandGains, jsonEncode(_eqBandGains)),
    ]);
    _pushToRemote();
  }

  Future<void> applyEqPreset(String preset) async {
    final nextBands = AudioDsp.presetBandsFor(preset, _eqBandCount);
    _eqPreset = AudioDsp.eqPresets10.containsKey(preset) ? preset : 'Flat';
    _eqBandGains = nextBands;
    _eqEnabled = _eqPreset != 'Flat' || _eqEnabled;
    notifyListeners();
    await Future.wait([
      _persistLocally(_keyEqEnabled, _eqEnabled),
      _persistString(_keyEqPreset, _eqPreset),
      _persistString(_keyEqBandGains, jsonEncode(_eqBandGains)),
    ]);
    _pushToRemote();
  }

  Future<void> setEqBandGain(int index, double db) async {
    final padded = AudioDsp.resampleEqBands(_eqBandGains, _eqBandCount);
    if (index < 0 || index >= padded.length) return;
    final snapped = ((db * 2.0).round() / 2.0).clamp(
      AudioDsp.minGainDb,
      AudioDsp.maxGainDb,
    );
    if ((padded[index] - snapped).abs() < 0.01 && _eqEnabled) return;
    padded[index] = snapped;
    _eqBandGains = padded;
    _eqPreset = 'Custom';
    _eqEnabled = true;
    notifyListeners();
    await Future.wait([
      _persistLocally(_keyEqEnabled, true),
      _persistString(_keyEqPreset, _eqPreset),
      _persistString(_keyEqBandGains, jsonEncode(_eqBandGains)),
    ]);
    _pushToRemote();
  }

  Future<void> resetAudioEq() async {
    _eqPreset = 'Flat';
    _eqBandGains = List<double>.filled(_eqBandCount, 0.0);
    _eqEnabled = false;
    notifyListeners();
    await Future.wait([
      _persistLocally(_keyEqEnabled, false),
      _persistString(_keyEqPreset, _eqPreset),
      _persistString(_keyEqBandGains, jsonEncode(_eqBandGains)),
    ]);
    _pushToRemote();
  }

  Future<void> setBassGainDb(double db) async {
    final snapped = ((db * 2.0).round() / 2.0).clamp(
      AudioDsp.minGainDb,
      AudioDsp.maxGainDb,
    );
    if ((_bassGainDb - snapped).abs() < 0.01) return;
    _bassGainDb = snapped;
    notifyListeners();
    await _persistDouble(_keyBassGain, snapped);
    _pushToRemote();
  }

  Future<void> setMidGainDb(double db) async {
    final snapped = ((db * 2.0).round() / 2.0).clamp(
      AudioDsp.minGainDb,
      AudioDsp.maxGainDb,
    );
    if ((_midGainDb - snapped).abs() < 0.01) return;
    _midGainDb = snapped;
    notifyListeners();
    await _persistDouble(_keyMidGain, snapped);
    _pushToRemote();
  }

  Future<void> setTrebleGainDb(double db) async {
    final snapped = ((db * 2.0).round() / 2.0).clamp(
      AudioDsp.minGainDb,
      AudioDsp.maxGainDb,
    );
    if ((_trebleGainDb - snapped).abs() < 0.01) return;
    _trebleGainDb = snapped;
    notifyListeners();
    await _persistDouble(_keyTrebleGain, snapped);
    _pushToRemote();
  }

  Future<void> setSurroundMode(String mode) async {
    final normalized = mode.trim().toLowerCase();
    if (_surroundMode == normalized) return;
    _surroundMode = normalized;
    notifyListeners();
    await _persistString(_keySurroundMode, normalized);
    _pushToRemote();
  }

  Future<void> setSurroundStrength(double strength) async {
    final clamped = ((strength * 20).round() / 20.0).clamp(0.0, 1.0);
    if ((_surroundStrength - clamped).abs() < 0.01) return;
    _surroundStrength = clamped;
    notifyListeners();
    await _persistDouble(_keySurroundStrength, clamped);
    _pushToRemote();
  }

  Future<void> setShowIntimateContent(bool value) async {
    if (_showIntimateContent == value) return;
    _showIntimateContent = value;
    ApiService().setIncludeIntimateContent(value);
    notifyListeners();
    await _persistLocally(_keyShowIntimateContent, value);
    _pushToRemote();
  }

  Future<void> setAmbientMode(bool value) async {
    if (_ambientMode == value) return;
    _ambientMode = value;
    notifyListeners();
    await _persistLocally(_keyAmbientMode, value);
    _pushToRemote();
  }

  Future<void> setPreferOfflineDownloads(bool value) async {
    if (_preferOfflineDownloads == value) return;
    _preferOfflineDownloads = value;
    notifyListeners();
    await _persistLocally(_keyPreferOfflineDownloads, value);
    _pushToRemote();
  }

  Future<void> setAutoSkipIntro(bool value) async {
    if (_autoSkipIntro == value) return;
    _autoSkipIntro = value;
    notifyListeners();
    await _persistLocally(_keyAutoSkipIntro, value);
    _pushToRemote();
  }

  Future<void> setAutoSkipOutro(bool value) async {
    if (_autoSkipOutro == value) return;
    _autoSkipOutro = value;
    notifyListeners();
    await _persistLocally(_keyAutoSkipOutro, value);
    _pushToRemote();
  }

  Future<void> _persistDouble(String key, double val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(key, val);
    } catch (_) {}
  }

  Future<void> _persistInt(String key, int val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(key, val);
    } catch (_) {}
  }

  Future<void> _persistString(String key, String val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, val);
    } catch (_) {}
  }

  Future<void> _persistLocally(String key, bool val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, val);
    } catch (_) {}
  }

  void _pushToRemote() {
    final model = UserSettingsModel(
      liquidGlass: _surfaceStyle != UiSurfaceStyle.solid,
      surfaceStyle: _surfaceStyle,
      autoSyncParty: _autoSyncParty,
      hardwareAccel: _hardwareAccel,
      subtitlesEnabled: _subtitlesEnabled,
      defaultQuality: _defaultQuality,
      seekDurationSeconds: _seekDurationSeconds,
      autoHideControlsSeconds: _autoHideControlsSeconds,
      autoPlayNextEpisode: _autoPlayNextEpisode,
      subtitleFontSize: _subtitleFontSize,
      subtitleTextColor: _subtitleTextColor,
      subtitleBackgroundOpacity: _subtitleBackgroundOpacity,
      subtitleBottomPadding: _subtitleBottomPadding,
      subtitleDelaySeconds: _subtitleDelaySeconds,
      autoPipEnabled: _autoPipEnabled,
      darkMode: _darkMode,
      liquidGlassBlur: _liquidGlassBlur,
      liquidGlassDepth: _liquidGlassDepth,
      liquidGlassDispersion: _liquidGlassDispersion,
      liquidGlassMagnification: _liquidGlassMagnification,
      alwaysOnTopMiniPlayer: _alwaysOnTopMiniPlayer,
      volumeBoostPercent: _volumeBoostPercent,
      eqEnabled: _eqEnabled,
      eqBandCount: _eqBandCount,
      eqPreset: _eqPreset,
      eqBandGains: _eqBandGains,
      bassGainDb: _bassGainDb,
      midGainDb: _midGainDb,
      trebleGainDb: _trebleGainDb,
      surroundMode: _surroundMode,
      surroundStrength: _surroundStrength,
      showIntimateContent: _showIntimateContent,
      ambientMode: _ambientMode,
      preferOfflineDownloads: _preferOfflineDownloads,
      autoSkipIntro: _autoSkipIntro,
      autoSkipOutro: _autoSkipOutro,
    );
    ApiService().saveUserSettings(model);
  }
}
