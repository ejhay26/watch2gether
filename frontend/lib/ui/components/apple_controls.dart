import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../models/settings_model.dart';
import '../../services/settings_service.dart';

/// iOS-inspired fluid toggle pill that renders `LiquidGlassSwitch` in Liquid Glass mode
/// and the low-overhead custom spring switch in Solid / Frosted modes.
class AppleToggleSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeColor;

  const AppleToggleSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeColor,
  });

  @override
  State<AppleToggleSwitch> createState() => _AppleToggleSwitchState();
}

class _AppleToggleSwitchState extends State<AppleToggleSwitch> {
  bool _pressed = false;

  void _handleTap() {
    if (widget.onChanged == null) return;
    HapticFeedback.selectionClick();
    widget.onChanged!(!widget.value);
  }

  UiSurfaceStyle _resolveMode(BuildContext context) {
    try {
      return Provider.of<SettingsService>(context).surfaceStyle;
    } catch (_) {
      return UiSurfaceStyle.frosted;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final palette = AppColors.of(context);
    final activeTrack = widget.activeColor ?? AppColors.accentMid;
    final activeBorder = Color.lerp(activeTrack, Colors.white, 0.25) ?? AppColors.accentBright;

    if (enabled && _resolveMode(context) == UiSurfaceStyle.liquidGlass) {
      return Semantics(
        toggled: widget.value,
        enabled: true,
        child: LiquidGlassSwitch(
          value: widget.value,
          onChanged: (next) {
            HapticFeedback.selectionClick();
            widget.onChanged!(next);
          },
          activeColor: activeTrack,
          inactiveColor: palette.isDark
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.black.withValues(alpha: 0.14),
          width: 58,
          height: 30,
          pixelRatio: 0.75,
        ),
      );
    }

    return Semantics(
      toggled: widget.value,
      enabled: enabled,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? _handleTap : null,
        onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 220),
          opacity: enabled ? 1.0 : 0.45,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 380),
            curve: AppMotion.easeOut,
            width: 52,
            height: 31,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: widget.value
                  ? activeTrack.withValues(alpha: 0.92)
                  : (palette.isDark
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.12)),
              border: Border.all(
                color: widget.value
                    ? activeBorder.withValues(alpha: 0.65)
                    : (palette.isDark
                        ? Colors.white.withValues(alpha: 0.16)
                        : Colors.black.withValues(alpha: 0.14)),
                width: 1.0,
              ),
              boxShadow: widget.value
                  ? [
                      BoxShadow(
                        color: activeTrack.withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
            child: AnimatedAlign(
              duration: const Duration(milliseconds: 380),
              curve: AppMotion.easeOut,
              alignment: widget.value ? Alignment.centerRight : Alignment.centerLeft,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: AppMotion.easeOut,
                width: _pressed ? 29 : 25,
                height: 25,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: palette.isDark ? 0.32 : 0.22),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Removes Android Material overscroll glow/stretch and enables Apple-style bounce on mobile & macOS.
class AppleScrollBehavior extends MaterialScrollBehavior {
  const AppleScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    final platform = getPlatform(context);
    if (platform == TargetPlatform.iOS ||
        platform == TargetPlatform.android ||
        platform == TargetPlatform.macOS) {
      return const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
    }
    return const ClampingScrollPhysics();
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}
