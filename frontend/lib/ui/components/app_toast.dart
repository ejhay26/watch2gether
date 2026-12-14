import "package:flutter/material.dart";
import "../../constants/theme.dart";
import "../../models/settings_model.dart";
import "liquid_glass.dart";

enum ToastType { info, success, error, warning }

class AppToast {
  static void show(
    BuildContext context,
    String message, {
    ToastType type = ToastType.info,
    Duration duration = const Duration(seconds: 4),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!context.mounted) return;

    Color iconColor;
    IconData iconData;
    Color borderColor;

    switch (type) {
      case ToastType.success:
        iconColor = const Color(0xFF2ED573);
        iconData = Icons.check_circle_rounded;
        borderColor = const Color(0xFF2ED573).withValues(alpha: 0.4);
        break;
      case ToastType.error:
        iconColor = const Color(0xFFFF4757);
        iconData = Icons.error_rounded;
        borderColor = const Color(0xFFFF4757).withValues(alpha: 0.45);
        break;
      case ToastType.warning:
        iconColor = const Color(0xFFFFA502);
        iconData = Icons.warning_rounded;
        borderColor = const Color(0xFFFFA502).withValues(alpha: 0.4);
        break;
      case ToastType.info:
        iconColor = AppColors.accentBright;
        iconData = Icons.info_rounded;
        borderColor = AppColors.accentMid.withValues(alpha: 0.55);
        break;
    }

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth > 640;
    final isNarrow = screenWidth < 520;
    final horizontalMargin = isDesktop ? (screenWidth - 520) / 2 : 14.0;
    final surfaceStyle = resolveAppSurfaceStyle(context);
    final useLiquidGlass = surfaceStyle == UiSurfaceStyle.liquidGlass;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => Positioned(
        bottom: MediaQuery.of(ctx).padding.bottom + 24,
        left: horizontalMargin,
        right: horizontalMargin,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 420),
          curve: AppMotion.easeOut,
          builder: (context, t, child) => useLiquidGlass
              ? Transform.translate(
                  offset: Offset(0, (1.0 - t) * 18),
                  child: Transform.scale(
                    scale: 0.94 + (0.06 * t),
                    child: child,
                  ),
                )
              : Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(0, (1.0 - t) * 18),
                    child: Transform.scale(
                      scale: 0.96 + (0.04 * t),
                      child: child,
                    ),
                  ),
                ),
          child: Material(
            color: Colors.transparent,
            child: Builder(
              builder: (ctx) {
                final palette = AppColors.of(ctx);
                final toastBody = Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: iconColor.withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(iconData, color: iconColor, size: 19),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 160),
                            child: SingleChildScrollView(
                              child: Text(
                                message,
                                style: TextStyle(
                                  color: palette.textPrimary,
                                  fontSize: 13,
                                  height: 1.4,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: 0.1,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (!isNarrow && actionLabel != null && onAction != null) ...[
                          const SizedBox(width: 8),
                          TextButton(
                            onPressed: () {
                              if (entry.mounted) entry.remove();
                              onAction();
                            },
                            style: TextButton.styleFrom(
                              foregroundColor: palette.accentBright,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.pill)),
                            ),
                            child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                          ),
                        ],
                        const SizedBox(width: 4),
                        GestureDetector(
                          onTap: () {
                            if (entry.mounted) entry.remove();
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.close_rounded, color: palette.textMuted, size: 16),
                          ),
                        ),
                      ],
                    ),
                    if (isNarrow && actionLabel != null && onAction != null) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton(
                          onPressed: () {
                            if (entry.mounted) entry.remove();
                            onAction();
                          },
                          style: TextButton.styleFrom(
                            foregroundColor: palette.accentBright,
                            backgroundColor: AppColors.accent.withValues(alpha: 0.14),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.pill)),
                          ),
                          child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                        ),
                      ),
                    ],
                  ],
                );

                if (useLiquidGlass) {
                  return LiquidGlassCard(
                    borderRadius: AppRadii.lg,
                    blurBackdrop: true,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: toastBody,
                  );
                }

                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: palette.isDark ? const Color(0xF5140F1C) : const Color(0xF5FFFFFF),
                    borderRadius: BorderRadius.circular(AppRadii.md),
                    border: Border.all(color: borderColor, width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: palette.isDark ? 0.65 : 0.16),
                        blurRadius: 22,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: toastBody,
                );
              },
            ),
          ),
        ),
      ),
    );

    overlay.insert(entry);
    Future.delayed(duration, () {
      if (entry.mounted) {
        entry.remove();
      }
    });
  }
}
