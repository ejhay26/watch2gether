import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../services/settings_service.dart';
import '../../utils/audio_dsp.dart';
import '../components/apple_controls.dart';
import '../components/audio_equalizer_controls.dart';
import '../components/liquid_glass.dart';
import '../components/subtitle_adjustment_controls.dart';

class PlaybackSettingsScreen extends StatelessWidget {
  const PlaybackSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsService>(context);
    final palette = AppColors.of(context);
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    final mq = MediaQuery.of(context);
    final screenWidth = mq.size.width;
    final topPad = mq.padding.top;
    final isMobile =
        screenWidth < 650 ||
        (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

    return Scaffold(
      backgroundColor: palette.background,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: palette.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Playback Settings',
          style: TextStyle(
            color: palette.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.2,
          ),
        ),
      ),
      body: ProgressiveBlurScrollRegion(
        topExtent: topPad + kToolbarHeight + 48,
        sigma: 18.0,
        edgeIntensity: 0.085,
        child: SafeArea(
          top: false,
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 740),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  isMobile ? 16 : 24,
                  topPad + kToolbarHeight + 12,
                  isMobile ? 16 : 24,
                  32,
                ),
                children: [
                  // Section 1: Seeking & Gestures
                  _buildSectionHeader(context, 'Seeking & Gestures'),
                  const SizedBox(height: 10),
                  AppleGroupedContainer(
                    borderRadius: 18,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.fast_forward_rounded,
                                color: palette.accentBright,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Seek Duration',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    'Double-tap and arrow keys jump ±${settings.seekDurationSeconds} seconds',
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: palette.accentBright.withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              ),
                              child: Text(
                                '${settings.seekDurationSeconds}s',
                                style: TextStyle(
                                  color: palette.accentBright,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        // Segmented Quick Buttons
                        Row(
                          children: [5, 10, 15, 30].map((dur) {
                            final isSelected =
                                settings.seekDurationSeconds == dur;
                            return Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    settings.setSeekDurationSeconds(dur);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? AppColors.accent
                                          : (palette.isDark
                                                    ? Colors.white
                                                    : Colors.black)
                                                .withValues(alpha: 0.06),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: isSelected
                                            ? AppColors.accent
                                            : palette.surfaceBorder,
                                      ),
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      '${dur}s',
                                      style: TextStyle(
                                        color: isSelected
                                            ? Colors.white
                                            : palette.textSecondary,
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 12),
                        AppleSlider(
                          value: settings.seekDurationSeconds.toDouble().clamp(
                            5.0,
                            30.0,
                          ),
                          min: 5,
                          max: 30,
                          divisions: 5,
                          onChanged: (val) =>
                              settings.setSeekDurationSeconds(val.round()),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Section 2: HUD & Control Visibility
                  _buildSectionHeader(context, 'HUD & Control Visibility'),
                  const SizedBox(height: 10),
                  AppleGroupedContainer(
                    borderRadius: 18,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.timer_outlined,
                                color: palette.accentBright,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Auto-Hide Controls',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    settings.autoHideControlsSeconds > 0
                                        ? 'Controls fade after ${settings.autoHideControlsSeconds} seconds of inactivity'
                                        : 'Controls remain visible until tapped',
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: palette.accentBright.withValues(
                                    alpha: 0.35,
                                  ),
                                ),
                              ),
                              child: Text(
                                settings.autoHideControlsSeconds > 0
                                    ? '${settings.autoHideControlsSeconds}s'
                                    : 'Never',
                                style: TextStyle(
                                  color: palette.accentBright,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            _buildHideOption(context, settings, 2.0, '2.0s'),
                            _buildHideOption(context, settings, 3.5, '3.5s'),
                            _buildHideOption(context, settings, 5.0, '5.0s'),
                            _buildHideOption(context, settings, 0.0, 'Never'),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Divider(color: palette.divider, height: 1),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Icon(
                              Icons.touch_app_rounded,
                              color: palette.textMuted,
                              size: 16,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Background tap toggles controls immediately. Play/pause operates exclusively from the center and bottom-left buttons.',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 11.5,
                                  height: 1.3,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Section 3: Subtitles Styling & Preferences
                  _buildSectionHeader(
                    context,
                    'Subtitle Preferences & Appearance',
                  ),
                  const SizedBox(height: 10),
                  AppleGroupedContainer(
                    borderRadius: 18,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildToggleRow(
                          context: context,
                          icon: Icons.subtitles_rounded,
                          iconColor: palette.accentBright,
                          title: 'Subtitles by Default',
                          subtitle:
                              'Automatically attach multi-language subtitles when opening streams',
                          value: settings.subtitlesEnabled,
                          onChanged: (val) => settings.setSubtitlesEnabled(val),
                        ),
                        Divider(color: palette.divider, height: 16),

                        SubtitleAdjustmentControls(
                          settings: settings,
                          accentColor: AppColors.accentBright,
                          showPreview: true,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Section 3.5: Stream Quality & Data Saver
                  _buildSectionHeader(context, 'Stream Quality & Data Saver'),
                  const SizedBox(height: 10),
                  AppleGroupedContainer(
                    borderRadius: 18,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(alpha: 0.24),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.high_quality_rounded,
                                color: palette.accentBright,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Default Stream Quality',
                                    style: TextStyle(
                                      color: palette.textPrimary,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    settings.defaultQuality == 'Auto'
                                        ? 'Adaptive highest quality when bandwidth allows'
                                        : 'Prefer ${settings.defaultQuality} (tune down to load faster or save data)',
                                    style: TextStyle(
                                      color: palette.textSecondary,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.accent.withValues(
                                  alpha: palette.isDark ? 0.28 : 0.14,
                                ),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: AppColors.accentBright.withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              ),
                              child: Text(
                                settings.defaultQuality,
                                style: TextStyle(
                                  color: palette.accentBright,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final q in const [
                              'Auto',
                              '1080p',
                              '720p',
                              '480p',
                              '360p',
                            ])
                              Builder(
                                builder: (context) {
                                  final isSelected =
                                      settings.defaultQuality.toLowerCase() ==
                                      q.toLowerCase();
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      settings.setDefaultQuality(q);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? AppColors.accent
                                            : (palette.isDark
                                                      ? Colors.white
                                                      : Colors.black)
                                                  .withValues(alpha: 0.06),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: isSelected
                                              ? AppColors.accentBright
                                              : palette.surfaceBorder,
                                        ),
                                      ),
                                      child: Text(
                                        q,
                                        style: TextStyle(
                                          color: isSelected
                                              ? Colors.white
                                              : palette.textSecondary,
                                          fontWeight: isSelected
                                              ? FontWeight.bold
                                              : FontWeight.w500,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),

                  // Section 3.8: Volume Boost & Sound Equalizer
                  _buildSectionHeader(
                    context,
                    'Volume Boost & Sound Equalizer',
                  ),
                  const SizedBox(height: 10),
                  const AppleGroupedContainer(
                    borderRadius: 18,
                    padding: EdgeInsets.all(16),
                    child: AudioEqualizerControls(),
                  ),
                  const SizedBox(height: 22),

                  // Section 4: Continuous Playback & Engine
                  _buildSectionHeader(context, 'Continuous Playback & Engine'),
                  const SizedBox(height: 10),
                  AppleGroupedContainer(
                    borderRadius: 18,
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      children: [
                        _buildToggleRow(
                          context: context,
                          icon: Icons.playlist_play_rounded,
                          iconColor: palette.accentBright,
                          title: 'Auto-Play Next Episode',
                          subtitle:
                              'Automatically launch next TV episode when current video ends',
                          value: settings.autoPlayNextEpisode,
                          onChanged: (val) =>
                              settings.setAutoPlayNextEpisode(val),
                        ),
                        Divider(color: palette.divider, height: 1, indent: 56),
                        _buildToggleRow(
                          context: context,
                          icon: Icons.fast_forward_rounded,
                          iconColor: palette.accentBright,
                          title: 'Auto-Skip Intros & Recaps',
                          subtitle:
                              'Automatically jump past opening credits when intro timestamps are available',
                          value: settings.autoSkipIntro,
                          onChanged: (val) => settings.setAutoSkipIntro(val),
                        ),
                        Divider(color: palette.divider, height: 1, indent: 56),
                        _buildToggleRow(
                          context: context,
                          icon: Icons.skip_next_rounded,
                          iconColor: palette.accentBright,
                          title: 'Auto-Skip Outros & Credits',
                          subtitle:
                              'Automatically jump past ending credits or advance to the next episode',
                          value: settings.autoSkipOutro,
                          onChanged: (val) => settings.setAutoSkipOutro(val),
                        ),
                        Divider(color: palette.divider, height: 1, indent: 56),
                        _buildToggleRow(
                          context: context,
                          icon: Icons.sync_rounded,
                          iconColor: palette.accentBright,
                          title: 'Auto-Sync Watch Party',
                          subtitle:
                              'Micro-adjust playback clock drift within 150ms with group members',
                          value: settings.autoSyncParty,
                          onChanged: (val) => settings.setAutoSyncParty(val),
                        ),
                        Divider(color: palette.divider, height: 1, indent: 56),
                        _buildToggleRow(
                          context: context,
                          icon: Icons.blur_on_rounded,
                          iconColor: palette.accentBright,
                          title: 'Ambient Mode',
                          subtitle:
                              'Soft animated cinema glow behind non-fullscreen player in dark mode',
                          value: settings.ambientMode,
                          onChanged: (val) => settings.setAmbientMode(val),
                        ),
                        Divider(color: palette.divider, height: 1, indent: 56),
                        _buildToggleRow(
                          context: context,
                          icon: Icons.offline_pin_rounded,
                          iconColor: palette.accentBright,
                          title: 'Auto-Play Offline Downloads',
                          subtitle:
                              'Play downloaded copy automatically instead of streaming online',
                          value: settings.preferOfflineDownloads,
                          onChanged: (val) =>
                              settings.setPreferOfflineDownloads(val),
                        ),
                        if (isDesktop) ...[
                          Divider(
                            color: palette.divider,
                            height: 1,
                            indent: 56,
                          ),
                          _buildToggleRow(
                            context: context,
                            icon: Icons.speed_rounded,
                            iconColor: palette.accentBright,
                            title: platformHardwareAccelTitle(),
                            subtitle: platformHardwareAccelSubtitle(),
                            value: settings.hardwareAccel,
                            onChanged: (val) => settings.setHardwareAccel(val),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    final palette = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          color: palette.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildHideOption(
    BuildContext context,
    SettingsService settings,
    double val,
    String label,
  ) {
    final isSelected = (settings.autoHideControlsSeconds - val).abs() < 0.05;
    final palette = AppColors.of(context);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () {
            HapticFeedback.selectionClick();
            settings.setAutoHideControlsSeconds(val);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: isSelected
                  ? AppColors.accent.withValues(alpha: 0.22)
                  : (palette.isDark ? Colors.white : Colors.black).withValues(
                      alpha: 0.06,
                    ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isSelected
                    ? palette.accentBright
                    : palette.surfaceBorder,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: isSelected
                    ? palette.accentBright
                    : palette.textSecondary,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToggleRow({
    required BuildContext context,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final palette = AppColors.of(context);
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: palette.textPrimary,
          fontSize: 14.5,
          fontWeight: FontWeight.bold,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: palette.textSecondary,
          fontSize: 12,
          height: 1.3,
        ),
      ),
      trailing: AppleToggleSwitch(value: value, onChanged: onChanged),
    );
  }
}
