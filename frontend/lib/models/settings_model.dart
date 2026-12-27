enum UiSurfaceStyle {
  solid,
  frosted,
  liquidGlass;

  String get storageValue => switch (this) {
    UiSurfaceStyle.solid => 'solid',
    UiSurfaceStyle.frosted => 'frosted',
    UiSurfaceStyle.liquidGlass => 'liquid_glass',
  };

  static UiSurfaceStyle fromStorage(String? raw, {bool fallbackGlass = true}) {
    switch (raw) {
      case 'solid':
        return UiSurfaceStyle.solid;
      case 'frosted':
        return UiSurfaceStyle.frosted;
      case 'liquid_glass':
        return UiSurfaceStyle.liquidGlass;
      default:
        return fallbackGlass ? UiSurfaceStyle.frosted : UiSurfaceStyle.solid;
    }
  }
}

class UserSettingsModel {
  final bool liquidGlass;
  final UiSurfaceStyle surfaceStyle;
  final bool autoSyncParty;
  final bool hardwareAccel;
  final bool subtitlesEnabled;
  final String defaultQuality;
  final int seekDurationSeconds;
  final double autoHideControlsSeconds;
  final bool autoPlayNextEpisode;
  final double subtitleFontSize;
  final int subtitleTextColor;
  final double subtitleBackgroundOpacity;
  final double subtitleBottomPadding;
  final double subtitleDelaySeconds;
  final bool autoPipEnabled;
  final bool darkMode;
  final double liquidGlassBlur;
  final double liquidGlassDepth;
  final double liquidGlassDispersion;
  final double liquidGlassMagnification;
  final bool alwaysOnTopMiniPlayer;
  final int volumeBoostPercent;
  final bool eqEnabled;
  final int eqBandCount;
  final String eqPreset;
  final List<double> eqBandGains;
  final double bassGainDb;
  final double midGainDb;
  final double trebleGainDb;
  final String surroundMode;
  final double surroundStrength;
  final bool showIntimateContent;
  final bool ambientMode;
  final bool preferOfflineDownloads;
  final bool autoSkipIntro;
  final bool autoSkipOutro;

  const UserSettingsModel({
    this.liquidGlass = true,
    this.surfaceStyle = UiSurfaceStyle.frosted,
    this.autoSyncParty = true,
    this.hardwareAccel = true,
    this.subtitlesEnabled = true,
    this.defaultQuality = 'Auto',
    this.seekDurationSeconds = 10,
    this.autoHideControlsSeconds = 3.5,
    this.autoPlayNextEpisode = true,
    this.subtitleFontSize = 30.0,
    this.subtitleTextColor = 0xFFFFFFFF,
    this.subtitleBackgroundOpacity = 0.5,
    this.subtitleBottomPadding = 24.0,
    this.subtitleDelaySeconds = 0.0,
    this.autoPipEnabled = true,
    this.darkMode = true,
    this.liquidGlassBlur = 2.2,
    this.liquidGlassDepth = 1.26,
    this.liquidGlassDispersion = 2.4,
    this.liquidGlassMagnification = 1.04,
    this.alwaysOnTopMiniPlayer = true,
    this.volumeBoostPercent = 100,
    this.eqEnabled = false,
    this.eqBandCount = 10,
    this.eqPreset = 'Flat',
    this.eqBandGains = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.bassGainDb = 0.0,
    this.midGainDb = 0.0,
    this.trebleGainDb = 0.0,
    this.surroundMode = 'off',
    this.surroundStrength = 0.5,
    this.showIntimateContent = false,
    this.ambientMode = true,
    this.preferOfflineDownloads = true,
    this.autoSkipIntro = false,
    this.autoSkipOutro = false,
  });

  factory UserSettingsModel.fromJson(Map<String, dynamic> json) {
    final fallbackGlass = json['liquid_glass'] as bool? ?? true;
    final parsedStyle = UiSurfaceStyle.fromStorage(
      json['ui_surface_style'] as String?,
      fallbackGlass: fallbackGlass,
    );
    final rawBandCount = (json['eq_band_count'] as num?)?.toInt() ?? 10;
    final bandCount = rawBandCount == 15 ? 15 : 10;
    final rawBands =
        (json['eq_band_gains'] as List<dynamic>?)
            ?.map((e) => ((e as num?)?.toDouble() ?? 0.0).clamp(-12.0, 12.0))
            .toList() ??
        List<double>.filled(bandCount, 0.0);
    return UserSettingsModel(
      liquidGlass: parsedStyle != UiSurfaceStyle.solid,
      surfaceStyle: parsedStyle,
      autoSyncParty: json['auto_sync_party'] as bool? ?? true,
      hardwareAccel: json['hardware_accel'] as bool? ?? true,
      subtitlesEnabled: json['subtitles_enabled'] as bool? ?? true,
      defaultQuality: json['default_quality'] as String? ?? 'Auto',
      seekDurationSeconds: json['seek_duration_seconds'] as int? ?? 10,
      autoHideControlsSeconds:
          (json['auto_hide_controls_seconds'] as num?)?.toDouble() ?? 3.5,
      autoPlayNextEpisode: json['auto_play_next_episode'] as bool? ?? true,
      subtitleFontSize:
          (json['subtitle_font_size'] as num?)?.toDouble() ?? 30.0,
      subtitleTextColor: json['subtitle_text_color'] as int? ?? 0xFFFFFFFF,
      subtitleBackgroundOpacity:
          (json['subtitle_background_opacity'] as num?)?.toDouble() ?? 0.5,
      subtitleBottomPadding:
          (json['subtitle_bottom_padding'] as num?)?.toDouble() ?? 24.0,
      subtitleDelaySeconds:
          (json['subtitle_delay_seconds'] as num?)?.toDouble() ?? 0.0,
      autoPipEnabled: json['auto_pip_enabled'] as bool? ?? true,
      darkMode: json['dark_mode'] as bool? ?? true,
      liquidGlassBlur:
          (json['liquid_glass_blur'] as num?)?.toDouble().clamp(0.0, 10.0) ??
          2.2,
      liquidGlassDepth:
          (json['liquid_glass_depth'] as num?)?.toDouble().clamp(1.0, 1.5) ??
          1.26,
      liquidGlassDispersion:
          (json['liquid_glass_dispersion'] as num?)?.toDouble().clamp(
            0.0,
            8.0,
          ) ??
          2.4,
      liquidGlassMagnification:
          (json['liquid_glass_magnification'] as num?)?.toDouble().clamp(
            1.0,
            1.15,
          ) ??
          1.04,
      alwaysOnTopMiniPlayer: json['always_on_top_mini_player'] as bool? ?? true,
      volumeBoostPercent:
          ((json['volume_boost_percent'] as num?)?.toInt() ?? 100).clamp(
            100,
            250,
          ),
      eqEnabled: json['eq_enabled'] as bool? ?? false,
      eqBandCount: bandCount,
      eqPreset: (json['eq_preset'] as String?) ?? 'Flat',
      eqBandGains: rawBands.length == bandCount
          ? rawBands
          : List<double>.filled(bandCount, 0.0),
      bassGainDb: ((json['bass_gain_db'] as num?)?.toDouble() ?? 0.0).clamp(
        -12.0,
        12.0,
      ),
      midGainDb: ((json['mid_gain_db'] as num?)?.toDouble() ?? 0.0).clamp(
        -12.0,
        12.0,
      ),
      trebleGainDb: ((json['treble_gain_db'] as num?)?.toDouble() ?? 0.0).clamp(
        -12.0,
        12.0,
      ),
      surroundMode: (json['surround_mode'] as String?) ?? 'off',
      surroundStrength: ((json['surround_strength'] as num?)?.toDouble() ?? 0.5)
          .clamp(0.0, 1.0),
      showIntimateContent: json['show_intimate_content'] as bool? ?? false,
      ambientMode: json['ambient_mode'] as bool? ?? true,
      preferOfflineDownloads: json['prefer_offline_downloads'] as bool? ?? true,
      autoSkipIntro: json['auto_skip_intro'] as bool? ?? false,
      autoSkipOutro: json['auto_skip_outro'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'liquid_glass': surfaceStyle != UiSurfaceStyle.solid,
      'ui_surface_style': surfaceStyle.storageValue,
      'auto_sync_party': autoSyncParty,
      'hardware_accel': hardwareAccel,
      'subtitles_enabled': subtitlesEnabled,
      'default_quality': defaultQuality,
      'seek_duration_seconds': seekDurationSeconds,
      'auto_hide_controls_seconds': autoHideControlsSeconds,
      'auto_play_next_episode': autoPlayNextEpisode,
      'subtitle_font_size': subtitleFontSize,
      'subtitle_text_color': subtitleTextColor,
      'subtitle_background_opacity': subtitleBackgroundOpacity,
      'subtitle_bottom_padding': subtitleBottomPadding,
      'subtitle_delay_seconds': subtitleDelaySeconds,
      'auto_pip_enabled': autoPipEnabled,
      'dark_mode': darkMode,
      'liquid_glass_blur': liquidGlassBlur,
      'liquid_glass_depth': liquidGlassDepth,
      'liquid_glass_dispersion': liquidGlassDispersion,
      'liquid_glass_magnification': liquidGlassMagnification,
      'always_on_top_mini_player': alwaysOnTopMiniPlayer,
      'volume_boost_percent': volumeBoostPercent,
      'eq_enabled': eqEnabled,
      'eq_band_count': eqBandCount,
      'eq_preset': eqPreset,
      'eq_band_gains': eqBandGains,
      'bass_gain_db': bassGainDb,
      'mid_gain_db': midGainDb,
      'treble_gain_db': trebleGainDb,
      'surround_mode': surroundMode,
      'surround_strength': surroundStrength,
      'show_intimate_content': showIntimateContent,
      'ambient_mode': ambientMode,
      'prefer_offline_downloads': preferOfflineDownloads,
      'auto_skip_intro': autoSkipIntro,
      'auto_skip_outro': autoSkipOutro,
    };
  }

  UserSettingsModel copyWith({
    bool? liquidGlass,
    UiSurfaceStyle? surfaceStyle,
    bool? autoSyncParty,
    bool? hardwareAccel,
    bool? subtitlesEnabled,
    String? defaultQuality,
    int? seekDurationSeconds,
    double? autoHideControlsSeconds,
    bool? autoPlayNextEpisode,
    double? subtitleFontSize,
    int? subtitleTextColor,
    double? subtitleBackgroundOpacity,
    double? subtitleBottomPadding,
    double? subtitleDelaySeconds,
    bool? autoPipEnabled,
    bool? darkMode,
    double? liquidGlassBlur,
    double? liquidGlassDepth,
    double? liquidGlassDispersion,
    double? liquidGlassMagnification,
    bool? alwaysOnTopMiniPlayer,
    int? volumeBoostPercent,
    bool? eqEnabled,
    int? eqBandCount,
    String? eqPreset,
    List<double>? eqBandGains,
    double? bassGainDb,
    double? midGainDb,
    double? trebleGainDb,
    String? surroundMode,
    double? surroundStrength,
    bool? showIntimateContent,
    bool? ambientMode,
    bool? preferOfflineDownloads,
    bool? autoSkipIntro,
    bool? autoSkipOutro,
  }) {
    final nextStyle =
        surfaceStyle ??
        (liquidGlass != null
            ? (liquidGlass ? UiSurfaceStyle.frosted : UiSurfaceStyle.solid)
            : this.surfaceStyle);
    final nextBands = (eqBandCount ?? this.eqBandCount) == 15 ? 15 : 10;
    return UserSettingsModel(
      liquidGlass: nextStyle != UiSurfaceStyle.solid,
      surfaceStyle: nextStyle,
      autoSyncParty: autoSyncParty ?? this.autoSyncParty,
      hardwareAccel: hardwareAccel ?? this.hardwareAccel,
      subtitlesEnabled: subtitlesEnabled ?? this.subtitlesEnabled,
      defaultQuality: defaultQuality ?? this.defaultQuality,
      seekDurationSeconds: seekDurationSeconds ?? this.seekDurationSeconds,
      autoHideControlsSeconds:
          autoHideControlsSeconds ?? this.autoHideControlsSeconds,
      autoPlayNextEpisode: autoPlayNextEpisode ?? this.autoPlayNextEpisode,
      subtitleFontSize: subtitleFontSize ?? this.subtitleFontSize,
      subtitleTextColor: subtitleTextColor ?? this.subtitleTextColor,
      subtitleBackgroundOpacity:
          subtitleBackgroundOpacity ?? this.subtitleBackgroundOpacity,
      subtitleBottomPadding:
          subtitleBottomPadding ?? this.subtitleBottomPadding,
      subtitleDelaySeconds: subtitleDelaySeconds ?? this.subtitleDelaySeconds,
      autoPipEnabled: autoPipEnabled ?? this.autoPipEnabled,
      darkMode: darkMode ?? this.darkMode,
      liquidGlassBlur: (liquidGlassBlur ?? this.liquidGlassBlur).clamp(
        0.0,
        10.0,
      ),
      liquidGlassDepth: (liquidGlassDepth ?? this.liquidGlassDepth).clamp(
        1.0,
        1.5,
      ),
      liquidGlassDispersion:
          (liquidGlassDispersion ?? this.liquidGlassDispersion).clamp(0.0, 8.0),
      liquidGlassMagnification:
          (liquidGlassMagnification ?? this.liquidGlassMagnification).clamp(
            1.0,
            1.15,
          ),
      alwaysOnTopMiniPlayer:
          alwaysOnTopMiniPlayer ?? this.alwaysOnTopMiniPlayer,
      volumeBoostPercent: (volumeBoostPercent ?? this.volumeBoostPercent).clamp(
        100,
        250,
      ),
      eqEnabled: eqEnabled ?? this.eqEnabled,
      eqBandCount: nextBands,
      eqPreset: eqPreset ?? this.eqPreset,
      eqBandGains: eqBandGains ?? this.eqBandGains,
      bassGainDb: (bassGainDb ?? this.bassGainDb).clamp(-12.0, 12.0),
      midGainDb: (midGainDb ?? this.midGainDb).clamp(-12.0, 12.0),
      trebleGainDb: (trebleGainDb ?? this.trebleGainDb).clamp(-12.0, 12.0),
      surroundMode: surroundMode ?? this.surroundMode,
      surroundStrength: (surroundStrength ?? this.surroundStrength).clamp(
        0.0,
        1.0,
      ),
      showIntimateContent: showIntimateContent ?? this.showIntimateContent,
      ambientMode: ambientMode ?? this.ambientMode,
      preferOfflineDownloads:
          preferOfflineDownloads ?? this.preferOfflineDownloads,
      autoSkipIntro: autoSkipIntro ?? this.autoSkipIntro,
      autoSkipOutro: autoSkipOutro ?? this.autoSkipOutro,
    );
  }
}
