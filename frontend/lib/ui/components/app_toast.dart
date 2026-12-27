import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../constants/theme.dart';
import '../../models/settings_model.dart';
import 'liquid_glass.dart';

enum ToastType { info, success, error, warning }

/// Apple/JakiFlix-inspired floating toast notification with theme-harmonized dark magenta
/// frosted styling, smooth slide-and-scale lifecycle, and swipe-to-dismiss.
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
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final mq = MediaQuery.of(context);
    final screenWidth = mq.size.width;
    final isDesktop = screenWidth > 640;
    final isNarrow = screenWidth < 520;
    final horizontalMargin = isDesktop ? (screenWidth - 460) / 2 : 16.0;
    final surfaceStyle = resolveAppSurfaceStyle(context);

    late OverlayEntry entry;
    void safeRemove() {
      if (entry.mounted) {
        entry.remove();
      }
    }

    entry = OverlayEntry(
      builder: (ctx) => Positioned(
        bottom: MediaQuery.of(ctx).padding.bottom + 24,
        left: horizontalMargin,
        right: horizontalMargin,
        child: _AnimatedToastBanner(
          message: message,
          type: type,
          duration: duration,
          isNarrow: isNarrow,
          surfaceStyle: surfaceStyle,
          actionLabel: actionLabel,
          onAction: onAction,
          onDismissed: safeRemove,
        ),
      ),
    );

    overlay.insert(entry);
  }
}

class _AnimatedToastBanner extends StatefulWidget {
  final String message;
  final ToastType type;
  final Duration duration;
  final bool isNarrow;
  final UiSurfaceStyle surfaceStyle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onDismissed;

  const _AnimatedToastBanner({
    required this.message,
    required this.type,
    required this.duration,
    required this.isNarrow,
    required this.surfaceStyle,
    required this.onDismissed,
    this.actionLabel,
    this.onAction,
  });

  @override
  State<_AnimatedToastBanner> createState() => _AnimatedToastBannerState();
}

class _AnimatedToastBannerState extends State<_AnimatedToastBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacityAnim;
  late final Animation<Offset> _slideAnim;
  late final Animation<double> _scaleAnim;
  Timer? _dismissTimer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      reverseDuration: const Duration(milliseconds: 220),
    );
    final curvedIn = CurvedAnimation(
      parent: _controller,
      curve: AppMotion.easeOut,
      reverseCurve: AppMotion.easeInOut,
    );
    _opacityAnim = Tween<double>(begin: 0.0, end: 1.0).animate(curvedIn);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.28),
      end: Offset.zero,
    ).animate(curvedIn);
    _scaleAnim = Tween<double>(begin: 0.94, end: 1.0).animate(curvedIn);

    _controller.forward();
    _dismissTimer = Timer(widget.duration, _beginDismiss);
  }

  void _beginDismiss() {
    if (_closing || !mounted) return;
    _closing = true;
    _dismissTimer?.cancel();
    _controller.reverse().whenComplete(() {
      if (mounted) {
        widget.onDismissed();
      }
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final useLiquidGlass = widget.surfaceStyle == UiSurfaceStyle.liquidGlass;
    final isFrosted = widget.surfaceStyle == UiSurfaceStyle.frosted;

    final (Color toneColor, IconData iconData) = switch (widget.type) {
      ToastType.success => (
        palette.isDark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A),
        Icons.check_rounded,
      ),
      ToastType.error => (
        palette.isDark ? const Color(0xFFFB7185) : const Color(0xFFE11D48),
        Icons.close_rounded,
      ),
      ToastType.warning => (
        palette.isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706),
        Icons.priority_high_rounded,
      ),
      ToastType.info => (palette.accentBright, Icons.info_outline_rounded),
    };

    final innerRow = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 3,
              height: 22,
              decoration: BoxDecoration(
                color: toneColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: toneColor.withValues(
                  alpha: palette.isDark ? 0.18 : 0.14,
                ),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: toneColor.withValues(alpha: 0.35),
                  width: 0.8,
                ),
              ),
              alignment: Alignment.center,
              child: Icon(iconData, color: toneColor, size: 17),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160),
                child: SingleChildScrollView(
                  child: Text(
                    widget.message,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 13,
                      height: 1.38,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
              ),
            ),
            if (!widget.isNarrow &&
                widget.actionLabel != null &&
                widget.onAction != null) ...[
              const SizedBox(width: 8),
              TextButton(
                onPressed: () {
                  _dismissTimer?.cancel();
                  widget.onDismissed();
                  widget.onAction!();
                },
                style: TextButton.styleFrom(
                  foregroundColor: palette.accentBright,
                  backgroundColor: AppColors.accent.withValues(alpha: 0.18),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadii.pill),
                  ),
                ),
                child: Text(
                  widget.actionLabel!,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _beginDismiss,
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.close_rounded,
                  color: palette.textMuted,
                  size: 15,
                ),
              ),
            ),
          ],
        ),
        if (widget.isNarrow &&
            widget.actionLabel != null &&
            widget.onAction != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () {
                _dismissTimer?.cancel();
                widget.onDismissed();
                widget.onAction!();
              },
              style: TextButton.styleFrom(
                foregroundColor: palette.accentBright,
                backgroundColor: AppColors.accent.withValues(alpha: 0.18),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadii.pill),
                ),
              ),
              child: Text(
                widget.actionLabel!,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ],
      ],
    );

    Widget surface;
    if (useLiquidGlass) {
      surface = LiquidGlassCard(
        borderRadius: 20,
        blurBackdrop: true,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        child: innerRow,
      );
    } else if (isFrosted) {
      surface = ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 22.0, sigmaY: 22.0),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              color: palette.isDark
                  ? const Color(0xBA1D0A12)
                  : const Color(0xD8FDF4F8),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: palette.isDark
                    ? Colors.white.withValues(alpha: 0.16)
                    : Colors.white.withValues(alpha: 0.85),
                width: 0.9,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: palette.isDark ? 0.50 : 0.14,
                  ),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: innerRow,
          ),
        ),
      );
    } else {
      surface = Container(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: AppColors.accentMid.withValues(
              alpha: palette.isDark ? 0.36 : 0.26,
            ),
            width: 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(
                alpha: palette.isDark ? 0.58 : 0.14,
              ),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: innerRow,
      );
    }

    final animatedSurface = SlideTransition(
      position: _slideAnim,
      child: ScaleTransition(
        scale: _scaleAnim,
        child: useLiquidGlass
            ? surface
            : FadeTransition(opacity: _opacityAnim, child: surface),
      ),
    );

    return Dismissible(
      key: UniqueKey(),
      direction: DismissDirection.horizontal,
      onDismissed: (_) {
        _dismissTimer?.cancel();
        widget.onDismissed();
      },
      child: Material(color: Colors.transparent, child: animatedSurface),
    );
  }
}
