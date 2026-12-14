import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../constants/theme.dart';
import '../../services/settings_service.dart';
import 'apple_controls.dart';

/// Shared subtitle typography, color, bottom margin, and sync offset controls
/// used in both [PlaybackSettingsScreen] and [PlayerSettingsModal].
class SubtitleAdjustmentControls extends StatelessWidget {
  final SettingsService settings;
  final Color accentColor;
  final bool showPreview;
  final bool forceDark;

  const SubtitleAdjustmentControls({
    super.key,
    required this.settings,
    this.accentColor = AppColors.accentBright,
    this.showPreview = true,
    this.forceDark = false,
  });

  static const List<({String name, int hex})> colorSwatches = [
    (name: 'White', hex: 0xFFFFFFFF),
    (name: 'Amber', hex: 0xFFFFD700),
    (name: 'Cyan', hex: 0xFF38BDF8),
    (name: 'Green', hex: 0xFF4ADE80),
    (name: 'Rose', hex: 0xFFFF6B9D),
  ];

  String _formatDelay(double delay) {
    if (delay.abs() < 0.05) return '0.0s';
    final sign = delay > 0 ? '+' : '';
    return '$sign${delay.toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    final palette = forceDark ? AppColors.darkPalette : AppColors.of(context);
    final labelColor = palette.textPrimary;
    final chipBg = (palette.isDark ? Colors.white : Colors.black).withValues(alpha: 0.05);
    final chipBorder = palette.isDark ? Colors.white12 : palette.surfaceBorder;
    final chipLabelColor = palette.textSecondary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Font Size
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Font Size',
              style: TextStyle(color: labelColor, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            Text(
              '${settings.subtitleFontSize.round()}px',
              style: TextStyle(color: accentColor, fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ],
        ),
        AppleSlider(
          value: settings.subtitleFontSize.clamp(14.0, 42.0),
          min: 14,
          max: 42,
          divisions: 14,
          activeColor: accentColor,
          onChanged: settings.setSubtitleFontSize,
        ),
        const SizedBox(height: 6),

        // Text Color Swatches
        Text(
          'Text Color',
          style: TextStyle(color: labelColor, fontSize: 13.5, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: colorSwatches.map((swatch) {
            final isSelected = settings.subtitleTextColor == swatch.hex;
            return InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () {
                HapticFeedback.selectionClick();
                settings.setSubtitleTextColor(swatch.hex);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: isSelected ? accentColor.withValues(alpha: 0.16) : chipBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isSelected ? accentColor : chipBorder,
                    width: isSelected ? 1.5 : 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: Color(swatch.hex),
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.black38, width: 1),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      swatch.name,
                      style: TextStyle(
                        color: isSelected ? labelColor : chipLabelColor,
                        fontSize: 11.5,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 14),

        // Background Opacity
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Background Box Opacity',
              style: TextStyle(color: labelColor, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            Text(
              '${(settings.subtitleBackgroundOpacity * 100).round()}%',
              style: TextStyle(color: accentColor, fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ],
        ),
        AppleSlider(
          value: settings.subtitleBackgroundOpacity.clamp(0.0, 1.0),
          min: 0.0,
          max: 1.0,
          divisions: 10,
          activeColor: accentColor,
          onChanged: settings.setSubtitleBackgroundOpacity,
        ),
        const SizedBox(height: 6),

        // Bottom Margin / Vertical Position
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Bottom Margin',
              style: TextStyle(color: labelColor, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            Text(
              '${settings.subtitleBottomPadding.round()}px',
              style: TextStyle(color: accentColor, fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ],
        ),
        AppleSlider(
          value: settings.subtitleBottomPadding.clamp(8.0, 80.0),
          min: 8.0,
          max: 80.0,
          divisions: 36,
          activeColor: accentColor,
          onChanged: settings.setSubtitleBottomPadding,
        ),
        const SizedBox(height: 6),

        // Timing / Sync Offset
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Subtitle Timing Offset',
              style: TextStyle(color: labelColor, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            Text(
              _formatDelay(settings.subtitleDelaySeconds),
              style: TextStyle(color: accentColor, fontWeight: FontWeight.bold, fontSize: 13),
            ),
          ],
        ),
        AppleSlider(
          value: settings.subtitleDelaySeconds.clamp(-5.0, 5.0),
          min: -5.0,
          max: 5.0,
          divisions: 100,
          activeColor: accentColor,
          onChanged: settings.setSubtitleDelaySeconds,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final step in const [-0.5, -0.1, 0.0, 0.1, 0.5])
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  HapticFeedback.selectionClick();
                  final next = step == 0.0 ? 0.0 : (settings.subtitleDelaySeconds + step);
                  settings.setSubtitleDelaySeconds(next);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: chipBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: chipBorder),
                  ),
                  child: Text(
                    step == 0.0 ? 'Reset 0s' : (step > 0 ? '+${step}s' : '${step}s'),
                    style: TextStyle(color: chipLabelColor, fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),

        if (showPreview) ...[
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 82),
            padding: EdgeInsets.fromLTRB(
              14,
              12,
              14,
              (settings.subtitleBottomPadding * 0.45).clamp(8.0, 36.0),
            ),
            decoration: BoxDecoration(
              color: const Color(0xFF0F111A),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white10),
            ),
            alignment: Alignment.bottomCenter,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: settings.subtitleBackgroundOpacity),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'Sample Subtitle Preview [CC]',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(settings.subtitleTextColor),
                  fontSize: settings.subtitleFontSize,
                  fontWeight: FontWeight.w600,
                  shadows: const [
                    Shadow(blurRadius: 3, color: Colors.black, offset: Offset(1, 1)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
