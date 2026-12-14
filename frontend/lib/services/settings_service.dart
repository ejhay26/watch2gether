import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/theme.dart';
import '../models/settings_model.dart';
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
  double _subtitleFontSize = 24.0;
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
      AppColors.glassContrast = initialSurfaceStyle == UiSurfaceStyle.liquidGlass;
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
      _liquidGlassMagnification = initialLiquidGlassMagnification.clamp(1.0, 1.15);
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
      _subtitleFontSize = prefs.getDouble(_keySubFontSize) ?? 24.0;
      _subtitleTextColor = prefs.getInt(_keySubTextColor) ?? 0xFFFFFFFF;
      _subtitleBackgroundOpacity = prefs.getDouble(_keySubBgOpacity) ?? 0.5;
      _subtitleBottomPadding = prefs.getDouble(_keySubBottomPadding) ?? 24.0;
      _subtitleDelaySeconds = prefs.getDouble(_keySubDelaySeconds) ?? 0.0;
      _autoPipEnabled = prefs.getBool(_keyAutoPipEnabled) ?? true;
      _darkMode = prefs.getBool(_keyDarkMode) ?? true;
      _liquidGlassBlur = (prefs.getDouble(_keyLgBlur) ?? defaultLiquidGlassBlur).clamp(0.0, 10.0);
      _liquidGlassDepth = (prefs.getDouble(_keyLgDepth) ?? defaultLiquidGlassDepth).clamp(1.0, 1.5);
      _liquidGlassDispersion = (prefs.getDouble(_keyLgDispersion) ?? defaultLiquidGlassDispersion).clamp(0.0, 8.0);
      _liquidGlassMagnification =
          (prefs.getDouble(_keyLgMagnification) ?? defaultLiquidGlassMagnification).clamp(1.0, 1.15);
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
        _liquidGlassMagnification = remote.liquidGlassMagnification.clamp(1.0, 1.15);

        // Cache locally
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool(_keyLiquidGlass, _surfaceStyle != UiSurfaceStyle.solid);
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
    await setSurfaceStyle(value ? UiSurfaceStyle.frosted : UiSurfaceStyle.solid);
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

  Future<void> _persistDouble(String key, double val) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(key, val);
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
    );
    ApiService().saveUserSettings(model);
  }
}
