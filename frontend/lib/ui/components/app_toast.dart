import "package:flutter/material.dart";
import "../../constants/theme.dart";

enum ToastType { info, success, error, warning }

class AppToast {
  static void show(
    BuildContext context,
    String message, {
    ToastType type = ToastType.info,
    Duration duration = const Duration(seconds: 3),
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
        borderColor = const Color(0xFFFF4757).withValues(alpha: 0.4);
        break;
      case ToastType.warning:
        iconColor = const Color(0xFFFFA502);
        iconData = Icons.warning_rounded;
        borderColor = const Color(0xFFFFA502).withValues(alpha: 0.4);
        break;
      case ToastType.info:
        iconColor = AppColors.accent;
        iconData = Icons.info_rounded;
        borderColor = AppColors.accent.withValues(alpha: 0.4);
        break;
    }

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth > 640;
    final horizontalMargin = isDesktop ? (screenWidth - 480) / 2 : 16.0;

    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (ctx) => Positioned(
        bottom: MediaQuery.of(ctx).padding.bottom + 24,
        left: horizontalMargin,
        right: horizontalMargin,
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xF516151A),
              borderRadius: BorderRadius.circular(AppRadii.md),
              border: Border.all(color: borderColor, width: 1.2),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.6),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(iconData, color: iconColor, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () {
                      if (entry.mounted) entry.remove();
                      onAction();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.accentBright,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadii.pill)),
                    ),
                    child: Text(actionLabel, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                ] else ...[
                  const SizedBox(width: 4),
                  GestureDetector(
                    onTap: () {
                      if (entry.mounted) entry.remove();
                    },
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.close_rounded, color: Colors.white38, size: 16),
                    ),
                  ),
                ],
              ],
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
