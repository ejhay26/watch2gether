import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../services/settings_service.dart';
import '../components/liquid_glass.dart';
import '../components/subtitle_adjustment_controls.dart';

class PlaybackSettingsScreen extends StatelessWidget {
  const PlaybackSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsService>(context);
    final isDesktop = !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 650 || (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Playback Settings',
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.2,
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                isMobile ? 16 : 24,
                8,
                isMobile ? 16 : 24,
                32,
              ),
              children: [
                // Section 1: Seeking & Gestures
                _buildSectionHeader('Seeking & Gestures'),
                const SizedBox(height: 10),
                LiquidGlassCard(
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
                            child: const Icon(Icons.fast_forward_rounded, color: AppColors.accent, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Seek Duration',
                                  style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  'Double-tap and arrow keys jump ±${settings.seekDurationSeconds} seconds',
                                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.28),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.accentBright.withValues(alpha: 0.45)),
                            ),
                            child: Text(
                              '${settings.seekDurationSeconds}s',
                              style: const TextStyle(color: AppColors.accentBright, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Segmented Quick Buttons
                      Row(
                        children: [5, 10, 15, 30].map((dur) {
                          final isSelected = settings.seekDurationSeconds == dur;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  settings.setSeekDurationSeconds(dur);
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: isSelected ? AppColors.accent : Colors.white.withValues(alpha: 0.06),
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: isSelected ? AppColors.accent : Colors.white12,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '${dur}s',
                                    style: TextStyle(
                                      color: isSelected ? Colors.white : Colors.white70,
                                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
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
                      SliderTheme(
                        data: SliderThemeData(
                          activeTrackColor: AppColors.accent,
                          inactiveTrackColor: Colors.white12,
                          thumbColor: AppColors.accent,
                          overlayColor: AppColors.accent.withValues(alpha: 0.2),
                          trackHeight: 4,
                        ),
                        child: Slider(
                          value: settings.seekDurationSeconds.toDouble().clamp(5.0, 30.0),
                          min: 5,
                          max: 30,
                          divisions: 5,
                          onChanged: (val) => settings.setSeekDurationSeconds(val.round()),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // Section 2: HUD & Control Visibility
                _buildSectionHeader('HUD & Control Visibility'),
                const SizedBox(height: 10),
                LiquidGlassCard(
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
                            child: const Icon(Icons.timer_outlined, color: AppColors.accentBright, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Auto-Hide Controls',
                                  style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  settings.autoHideControlsSeconds > 0
                                      ? 'Controls fade after ${settings.autoHideControlsSeconds} seconds of inactivity'
                                      : 'Controls remain visible until tapped',
                                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.accent.withValues(alpha: 0.35)),
                            ),
                            child: Text(
                              settings.autoHideControlsSeconds > 0 ? '${settings.autoHideControlsSeconds}s' : 'Never',
                              style: const TextStyle(color: AppColors.accentBright, fontWeight: FontWeight.bold, fontSize: 12),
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
                      const Divider(color: Colors.white10, height: 1),
                      const SizedBox(height: 12),
                      const Row(
                        children: [
                          Icon(Icons.touch_app_rounded, color: Colors.white38, size: 16),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Background tap toggles controls immediately. Play/pause operates exclusively from the center and bottom-left buttons.',
                              style: TextStyle(color: Colors.white54, fontSize: 11.5, height: 1.3),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                // Section 3: Subtitles Styling & Preferences
                _buildSectionHeader('Subtitle Preferences & Appearance'),
                const SizedBox(height: 10),
                LiquidGlassCard(
                  borderRadius: 18,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildToggleRow(
                        icon: Icons.subtitles_rounded,
                        iconColor: Colors.amberAccent,
                        title: 'Subtitles by Default',
                        subtitle: 'Automatically attach multi-language subtitles when opening streams',
                        value: settings.subtitlesEnabled,
                        onChanged: (val) => settings.setSubtitlesEnabled(val),
                      ),
                      const Divider(color: Colors.white10, height: 16),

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
                _buildSectionHeader('Stream Quality & Data Saver'),
                const SizedBox(height: 10),
                LiquidGlassCard(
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
                            child: const Icon(Icons.high_quality_rounded, color: AppColors.accentBright, size: 20),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Default Stream Quality',
                                  style: TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  settings.defaultQuality == 'Auto'
                                      ? 'Adaptive highest quality when bandwidth allows'
                                      : 'Prefer ${settings.defaultQuality} (tune down to load faster or save data)',
                                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withValues(alpha: 0.28),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppColors.accentBright.withValues(alpha: 0.45)),
                            ),
                            child: Text(
                              settings.defaultQuality,
                              style: const TextStyle(color: AppColors.accentBright, fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final q in const ['Auto', '1080p', '720p', '480p', '360p'])
                            Builder(
                              builder: (context) {
                                final isSelected = settings.defaultQuality.toLowerCase() == q.toLowerCase();
                                return InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    settings.setDefaultQuality(q);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: isSelected ? AppColors.accent : Colors.white.withValues(alpha: 0.06),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: isSelected ? AppColors.accentBright : Colors.white12,
                                      ),
                                    ),
                                    child: Text(
                                      q,
                                      style: TextStyle(
                                        color: isSelected ? Colors.white : Colors.white70,
                                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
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

                // Section 4: Continuous Playback & Engine
                _buildSectionHeader('Continuous Playback & Engine'),
                const SizedBox(height: 10),
                LiquidGlassCard(
                  borderRadius: 18,
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      _buildToggleRow(
                        icon: Icons.playlist_play_rounded,
                        iconColor: Colors.greenAccent,
                        title: 'Auto-Play Next Episode',
                        subtitle: 'Automatically launch next TV episode when current video ends',
                        value: settings.autoPlayNextEpisode,
                        onChanged: (val) => settings.setAutoPlayNextEpisode(val),
                      ),
                      const Divider(color: Colors.white10, height: 1, indent: 56),
                      _buildToggleRow(
                        icon: Icons.sync_rounded,
                        iconColor: AppColors.accent,
                        title: 'Auto-Sync Watch Party',
                        subtitle: 'Micro-adjust playback clock drift within 150ms with party peers',
                        value: settings.autoSyncParty,
                        onChanged: (val) => settings.setAutoSyncParty(val),
                      ),
                      if (isDesktop) ...[
                        const Divider(color: Colors.white10, height: 1, indent: 56),
                        _buildToggleRow(
                          icon: Icons.speed_rounded,
                          iconColor: Colors.orangeAccent,
                          title: 'Hardware Acceleration (Direct3D 11)',
                          subtitle: 'Utilize dedicated GPU for stutter-free 1080p 60fps streaming',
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
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: const TextStyle(
          color: Colors.white70,
          fontSize: 13,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildHideOption(BuildContext context, SettingsService settings, double val, String label) {
    final isSelected = (settings.autoHideControlsSeconds - val).abs() < 0.05;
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
              color: isSelected ? AppColors.accent.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isSelected ? AppColors.accentBright : Colors.white12,
              ),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? AppColors.accentBright : Colors.white70,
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
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 14.5, fontWeight: FontWeight.bold)),
      subtitle: Text(subtitle, style: const TextStyle(color: AppColors.textSecondary, fontSize: 12, height: 1.3)),
      trailing: Switch(
        value: value,
        activeThumbColor: AppColors.accentBright,
        activeTrackColor: AppColors.accent,
        onChanged: (val) {
          HapticFeedback.selectionClick();
          onChanged(val);
        },
      ),
    );
  }
}
