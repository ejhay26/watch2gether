import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../services/settings_service.dart';
import '../../utils/audio_dsp.dart';
import 'apple_controls.dart';

enum AudioDspSection { volumeBoost, tone, surround, equalizer }

/// Reusable Audio DSP control panel offering Volume Boost, Bass/Mid/Treble tone
/// sliders, Surround Virtualization presets, and a 10- or 15-band Equalizer built
/// with [AppleSlider] and [AppleToggleSwitch].
class AudioEqualizerControls extends StatelessWidget {
  final bool compact;
  final AudioDspSection? section;

  const AudioEqualizerControls({
    super.key,
    this.compact = false,
    this.section,
  });

  String _formatDb(double db) {
    if (db.abs() < 0.05) return '0.0 dB';
    final prefix = db > 0 ? '+' : '';
    return '$prefix${db.toStringAsFixed(1)} dB';
  }

  @override
  Widget build(BuildContext context) {
    final settings = Provider.of<SettingsService>(context);
    final palette = AppColors.of(context);
    final freqs = AudioDsp.frequenciesFor(settings.eqBandCount);
    final bands = AudioDsp.resampleEqBands(settings.eqBandGains, freqs.length);

    final showAll = section == null;
    final showVolume = showAll || section == AudioDspSection.volumeBoost;
    final showTone = showAll || section == AudioDspSection.tone;
    final showSurround = showAll || section == AudioDspSection.surround;
    final showEq = showAll || section == AudioDspSection.equalizer;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showVolume) ...[
        // 1. Volume Boost (100% - 250% with soft limiter)
        _buildHeaderRow(
          context,
          icon: Icons.volume_up_rounded,
          iconColor: palette.accentBright,
          title: 'Volume Boost',
          subtitle: 'Pre-amp loudness gain with soft limiter protection',
          badgeText: '${settings.volumeBoostPercent}%',
        ),
        const SizedBox(height: 10),
        Row(
          children: [100, 125, 150, 200].map((pct) {
            final selected = settings.volumeBoostPercent == pct;
            return Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: _buildChoiceChip(
                  context,
                  label: '$pct%',
                  selected: selected,
                  onTap: () => settings.setVolumeBoostPercent(pct),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),
        AppleSlider(
          value: settings.volumeBoostPercent.toDouble().clamp(100.0, 250.0),
          min: 100,
          max: 250,
          divisions: 30,
          onChanged: (v) => settings.setVolumeBoostPercent(v.round()),
        ),
        if (!AudioDsp.supportsAndroidHardwareAudioFx &&
            !AudioDsp.supportsFullLavfiAudioFilters) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: palette.accentBright.withValues(alpha: 0.28)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, color: palette.accentBright, size: 15),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Volume Boost runs natively on desktop. Multi-band EQ and Surround use Android AudioFX hardware DSP.',
                    style: TextStyle(color: palette.textSecondary, fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (showAll) ...[
          SizedBox(height: compact ? 12 : 16),
          Divider(color: palette.divider, height: 1),
          SizedBox(height: compact ? 12 : 16),
        ],
        ],

        if (showTone) ...[
        // 2. Bass / Mid / Treble Tone Boost & Cut
        _buildHeaderRow(
          context,
          icon: Icons.tune_rounded,
          iconColor: palette.accentBright,
          title: 'Bass, Mid & Treble',
          subtitle: 'Boost or cut low punch, dialog clarity, and sparkle',
          trailing: TextButton(
            onPressed: () {
              HapticFeedback.selectionClick();
              settings.setBassGainDb(0.0);
              settings.setMidGainDb(0.0);
              settings.setTrebleGainDb(0.0);
            },
            style: TextButton.styleFrom(
              foregroundColor: palette.accentBright,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Reset Tone', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          ),
        ),
        const SizedBox(height: 10),
        _buildToneSlider(
          context,
          label: 'Bass',
          value: settings.bassGainDb,
          onChanged: settings.setBassGainDb,
        ),
        _buildToneSlider(
          context,
          label: 'Mid',
          value: settings.midGainDb,
          onChanged: settings.setMidGainDb,
        ),
        _buildToneSlider(
          context,
          label: 'Treble',
          value: settings.trebleGainDb,
          onChanged: settings.setTrebleGainDb,
        ),
        if (showAll) ...[
          SizedBox(height: compact ? 12 : 16),
          Divider(color: palette.divider, height: 1),
          SizedBox(height: compact ? 12 : 16),
        ],
        ],

        if (showSurround) ...[
        // 3. Surround & Spatial Virtualization
        _buildHeaderRow(
          context,
          icon: Icons.surround_sound_rounded,
          iconColor: palette.accentBright,
          title: 'Surround Virtualizer',
          subtitle: AudioDsp.surroundModes
              .firstWhere(
                (m) => m.id == settings.surroundMode,
                orElse: () => AudioDsp.surroundModes.first,
              )
              .description,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: AudioDsp.surroundModes.map((m) {
            final selected = settings.surroundMode == m.id;
            return _buildChoiceChip(
              context,
              label: m.label,
              selected: selected,
              onTap: () => settings.setSurroundMode(m.id),
            );
          }).toList(),
        ),
        if (settings.surroundMode != 'off') ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Virtualization Depth',
                style: TextStyle(color: palette.textSecondary, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              Text(
                '${(settings.surroundStrength * 100).round()}%',
                style: TextStyle(color: palette.accentBright, fontSize: 12.5, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 6),
          AppleSlider(
            value: settings.surroundStrength.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            divisions: 20,
            onChanged: settings.setSurroundStrength,
          ),
        ],
        if (showAll) ...[
          SizedBox(height: compact ? 12 : 16),
          Divider(color: palette.divider, height: 1),
          SizedBox(height: compact ? 12 : 16),
        ],
        ],

        if (showEq) ...[
        // 4. Multi-Band Graphic Equalizer (10 or 15 Bands + Presets)
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: palette.accentBright.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(Icons.graphic_eq_rounded, color: palette.accentBright, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Sound Equalizer',
                    style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '${settings.eqBandCount}-band precision boost & cut (${settings.eqPreset})',
                    style: TextStyle(color: palette.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            AppleToggleSwitch(
              value: settings.eqEnabled,
              onChanged: (v) => settings.setEqEnabled(v),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Band Count Toggle (10 vs 15 Bands) & Reset
        Row(
          children: [
            Expanded(
              child: _buildChoiceChip(
                context,
                label: '10 Bands',
                selected: settings.eqBandCount == 10,
                onTap: () => settings.setEqBandCount(10),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildChoiceChip(
                context,
                label: '15 Bands',
                selected: settings.eqBandCount == 15,
                onTap: () => settings.setEqBandCount(15),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                HapticFeedback.selectionClick();
                settings.resetAudioEq();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: palette.surfaceBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.refresh_rounded, color: palette.textSecondary, size: 15),
                    const SizedBox(width: 4),
                    Text(
                      'Reset',
                      style: TextStyle(color: palette.textSecondary, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Equalizer Presets
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: AudioDsp.eqPresets10.keys.map((preset) {
            final selected = settings.eqPreset == preset && settings.eqEnabled;
            return _buildChoiceChip(
              context,
              label: preset,
              selected: selected,
              onTap: () => settings.applyEqPreset(preset),
            );
          }).toList(),
        ),
        if (settings.eqPreset == 'Custom') ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.accentBright.withValues(alpha: 0.4)),
            ),
            child: Text(
              'Custom Curve Active',
              style: TextStyle(color: palette.accentBright, fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
        const SizedBox(height: 12),

        // Per-Band Sliders (-12 dB to +12 dB) — keep smooth iOS Cupertino sliders on dense 10/15 rows
        Column(
          children: List.generate(freqs.length, (i) {
            final hzLabel = AudioDsp.formatFreqLabel(freqs[i]);
            final val = bands[i];
            final mutedScale = settings.eqEnabled ? 1.0 : 0.52;
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 44,
                    child: Text(
                      hzLabel,
                      style: TextStyle(
                        color: palette.textSecondary.withValues(alpha: palette.textSecondary.a * mutedScale),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: AppleSlider(
                      value: val.clamp(AudioDsp.minGainDb, AudioDsp.maxGainDb),
                      min: AudioDsp.minGainDb,
                      max: AudioDsp.maxGainDb,
                      divisions: 48,
                      useLiquidGlassThumb: false,
                      activeColor: settings.eqEnabled
                          ? null
                          : palette.accentBright.withValues(alpha: 0.45),
                      onChanged: (next) => settings.setEqBandGain(i, next),
                    ),
                  ),
                  SizedBox(
                    width: 54,
                    child: Text(
                      _formatDb(val),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: (val.abs() < 0.05
                                ? palette.textMuted
                                : (val > 0 ? palette.accentBright : palette.textSecondary))
                            .withValues(alpha: mutedScale),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ),
        ],
      ],
    );
  }

  Widget _buildHeaderRow(
    BuildContext context, {
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    String? badgeText,
    Widget? trailing,
  }) {
    final palette = AppColors.of(context);
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: iconColor, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(color: palette.textPrimary, fontSize: 14.5, fontWeight: FontWeight.bold),
              ),
              Text(
                subtitle,
                style: TextStyle(color: palette.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
        if (badgeText != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: palette.accentBright.withValues(alpha: 0.45)),
            ),
            child: Text(
              badgeText,
              style: TextStyle(color: palette.accentBright, fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ),
        if (trailing != null) trailing,
      ],
    );
  }

  Widget _buildToneSlider(
    BuildContext context, {
    required String label,
    required double value,
    required ValueChanged<double> onChanged,
  }) {
    final palette = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Text(
              label,
              style: TextStyle(color: palette.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: AppleSlider(
              value: value.clamp(AudioDsp.minGainDb, AudioDsp.maxGainDb),
              min: AudioDsp.minGainDb,
              max: AudioDsp.maxGainDb,
              divisions: 48,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 56,
            child: Text(
              _formatDb(value),
              textAlign: TextAlign.right,
              style: TextStyle(
                color: value.abs() < 0.05 ? palette.textSecondary : palette.accentBright,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChoiceChip(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final palette = AppColors.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accent
              : (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? AppColors.accentBright : palette.surfaceBorder,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: selected ? Colors.white : palette.textSecondary,
            fontWeight: selected ? FontWeight.bold : FontWeight.w600,
            fontSize: 12.5,
          ),
        ),
      ),
    );
  }
}
