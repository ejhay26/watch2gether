import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../constants/theme.dart';
import '../../models/settings_model.dart';
import 'liquid_glass.dart';

/// Compact selector that opens a glass popover anchored to the button.
/// The popover scales out of the anchor corner with a springy overshoot.
class GlassDropdown<T> extends StatefulWidget {
  final T value;
  final List<T> items;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;
  final bool frostedTrigger;

  const GlassDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.labelOf,
    required this.onChanged,
    this.frostedTrigger = true,
  });

  @override
  State<GlassDropdown<T>> createState() => _GlassDropdownState<T>();
}

class _GlassDropdownState<T> extends State<GlassDropdown<T>> {
  bool _open = false;

  Future<void> _openMenu() async {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    HapticFeedback.selectionClick();
    final topLeft = box.localToGlobal(Offset.zero);
    final anchor = topLeft & box.size;
    setState(() => _open = true);

    final picked = await showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.black.withValues(alpha: 0.16),
      transitionDuration: const Duration(milliseconds: 460),
      pageBuilder: (ctx, a, b) => _GlassMenu<T>(
        anchor: anchor,
        value: widget.value,
        items: widget.items,
        labelOf: widget.labelOf,
      ),
      transitionBuilder: (ctx, anim, sec, child) {
        final spring = CurvedAnimation(
          parent: anim,
          curve: Curves.easeOutBack,
          reverseCurve: Curves.easeInCubic,
        );
        final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut);
        return FadeTransition(
          opacity: fade,
          child: ScaleTransition(
            alignment: Alignment.topRight,
            scale: Tween<double>(begin: 0.5, end: 1.0).animate(spring),
            child: child,
          ),
        );
      },
    );

    if (mounted) setState(() => _open = false);
    if (picked != null) widget.onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final isFrosted = widget.frostedTrigger && resolveAppSurfaceStyle(context) == UiSurfaceStyle.frosted;
    final triggerCard = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: isFrosted
            ? (palette.isDark ? const Color(0x9E160B1E) : const Color(0xB8FFFFFF))
            : palette.surfaceElevated.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(
          color: isFrosted
              ? (palette.isDark ? Colors.white.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.85))
              : palette.glassBorder.withValues(alpha: 0.5),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.labelOf(widget.value),
            style: TextStyle(
              color: palette.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(width: 4),
          AnimatedRotation(
            turns: _open ? 0.5 : 0.0,
            duration: const Duration(milliseconds: 360),
            curve: Curves.easeOutBack,
            child: const Icon(Icons.expand_more_rounded, color: AppColors.accentBright, size: 20),
          ),
        ],
      ),
    );
    return AnimatedPressable(
      pressedScale: 0.95,
      onTap: _openMenu,
      child: isFrosted
          ? ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 14.0, sigmaY: 14.0),
                child: triggerCard,
              ),
            )
          : triggerCard,
    );
  }
}

class _GlassMenu<T> extends StatelessWidget {
  final Rect anchor;
  final T value;
  final List<T> items;
  final String Function(T) labelOf;

  const _GlassMenu({
    required this.anchor,
    required this.value,
    required this.items,
    required this.labelOf,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final size = MediaQuery.of(context).size;
    final width = anchor.width < 168 ? 168.0 : anchor.width;
    final maxH = (size.height * 0.4).clamp(120.0, 320.0);
    final rowH = 46.0;
    final contentH = (items.length * rowH + 12).clamp(60.0, maxH);
    final left = (anchor.right - width).clamp(12.0, size.width - width - 12.0);
    var top = anchor.bottom + 8;
    if (top + contentH > size.height - 16) {
      top = (anchor.top - contentH - 8).clamp(12.0, size.height - contentH - 12.0);
    }

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          child: Material(
            type: MaterialType.transparency,
            child: LiquidGlassCard(
              borderRadius: 22,
              blurBackdrop: true,
              height: contentH,
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: items.length,
                itemBuilder: (ctx, i) {
                  final item = items[i];
                  final selected = item == value;
                  return AnimatedPressable(
                    pressedScale: 0.97,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(ctx).pop(item);
                    },
                    child: Container(
                      height: rowH - 6,
                      margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.accent.withValues(alpha: 0.7)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              labelOf(item),
                              style: TextStyle(
                                color: selected ? Colors.white : palette.textPrimary,
                                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          if (selected)
                            const Icon(Icons.check_rounded, color: Colors.white, size: 18),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
