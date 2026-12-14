import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../constants/theme.dart';

bool get _isDesktopPlatform =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

/// Horizontal list with left / right arrow buttons for mouse users.
/// Touch, trackpad, wheel and drag scrolling keep working.
class ScrollableShelf extends StatefulWidget {
  final double height;
  final EdgeInsets padding;
  final int itemCount;
  final double gap;
  final IndexedWidgetBuilder itemBuilder;
  final bool alwaysShowArrows;

  const ScrollableShelf({
    super.key,
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
    this.padding = EdgeInsets.zero,
    this.gap = 10,
    this.alwaysShowArrows = false,
  });

  @override
  State<ScrollableShelf> createState() => _ScrollableShelfState();
}

class _ScrollableShelfState extends State<ScrollableShelf> {
  final ScrollController _controller = ScrollController();
  bool _canBack = false;
  bool _canForward = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncArrows);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncArrows());
  }

  @override
  void didUpdateWidget(covariant ScrollableShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncArrows());
  }

  void _syncArrows() {
    if (!mounted || !_controller.hasClients) return;
    final pos = _controller.position;
    final back = pos.pixels > 4;
    final fwd = pos.pixels < pos.maxScrollExtent - 4;
    if (back != _canBack || fwd != _canForward) {
      setState(() {
        _canBack = back;
        _canForward = fwd;
      });
    }
  }

  void _scrollBy(int dir) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    final step = pos.viewportDimension * 0.8 * dir;
    final target = (pos.pixels + step).clamp(0.0, pos.maxScrollExtent);
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final showArrows = widget.alwaysShowArrows || _isDesktopPlatform;
    return SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            Positioned.fill(
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: {
                    PointerDeviceKind.touch,
                    PointerDeviceKind.mouse,
                    PointerDeviceKind.trackpad,
                    PointerDeviceKind.stylus,
                  },
                ),
                child: ListView.separated(
                  controller: _controller,
                  scrollDirection: Axis.horizontal,
                  padding: widget.padding,
                  itemCount: widget.itemCount,
                  separatorBuilder: (_, __) => SizedBox(width: widget.gap),
                  itemBuilder: widget.itemBuilder,
                ),
              ),
            ),
            if (showArrows) ...[
              Positioned(
                left: 6,
                top: 0,
                bottom: 0,
                child: _ShelfArrow(
                  icon: Icons.chevron_left_rounded,
                  visible: _canBack,
                  onTap: () => _scrollBy(-1),
                ),
              ),
              Positioned(
                right: 6,
                top: 0,
                bottom: 0,
                child: _ShelfArrow(
                  icon: Icons.chevron_right_rounded,
                  visible: _canForward,
                  onTap: () => _scrollBy(1),
                ),
              ),
            ],
          ],
        ),
    );
  }
}

class _ShelfArrow extends StatelessWidget {
  final IconData icon;
  final bool visible;
  final VoidCallback onTap;

  const _ShelfArrow({required this.icon, required this.visible, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AnimatedScale(
        scale: visible ? 1.0 : 0.6,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutBack,
        child: AnimatedOpacity(
          opacity: visible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 220),
          child: IgnorePointer(
            ignoring: !visible,
            child: AnimatedPressable(
              pressedScale: 0.9,
              onTap: onTap,
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withValues(alpha: 0.62),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.28)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: Icon(icon, color: Colors.white, size: 24),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Category shelf: tap the title chevron to expand into a grid that flows downward.
class ExpandableShelf extends StatefulWidget {
  final String title;
  final int itemCount;
  final bool isMobile;
  final IndexedWidgetBuilder itemBuilder;

  const ExpandableShelf({
    super.key,
    required this.title,
    required this.itemCount,
    required this.itemBuilder,
    required this.isMobile,
  });

  @override
  State<ExpandableShelf> createState() => _ExpandableShelfState();
}

class _ExpandableShelfState extends State<ExpandableShelf> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final isMobile = widget.isMobile;
    final hPad = isMobile ? 14.0 : 20.0;
    final cardW = isMobile ? 132.0 : 154.0;
    final cardH = isMobile ? 216.0 : 246.0;
    const gap = 10.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 8),
          child: AnimatedPressable(
            pressedScale: 0.97,
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                AnimatedRotation(
                  turns: _expanded ? 0.25 : 0.0,
                  duration: const Duration(milliseconds: 420),
                  curve: Curves.easeOutBack,
                  child: const Icon(Icons.chevron_right_rounded, color: AppColors.accentBright, size: 22),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 560),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _expanded
              ? LayoutBuilder(
                  builder: (context, c) {
                    final avail = c.maxWidth - hPad * 2;
                    final cols = ((avail + gap) / (cardW + gap)).floor().clamp(2, 12);
                    final w = (avail - gap * (cols - 1)) / cols;
                    final h = w * (cardH / cardW);
                    return Padding(
                      padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
                      child: Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (int i = 0; i < widget.itemCount; i++)
                            StaggerIn(
                              key: ValueKey('${widget.title}-$i'),
                              delay: Duration(milliseconds: 70 * (i ~/ cols) + 35 * (i % cols)),
                              child: SizedBox(
                                width: w,
                                height: h,
                                child: widget.itemBuilder(context, i),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                )
              : ScrollableShelf(
                  height: cardH,
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  itemCount: widget.itemCount,
                  itemBuilder: (ctx, i) => SizedBox(
                    width: cardW,
                    child: widget.itemBuilder(ctx, i),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Fades and slides a child in from below after [delay].
class StaggerIn extends StatefulWidget {
  final Widget child;
  final Duration delay;
  final Duration duration;
  final double offsetY;

  const StaggerIn({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 560),
    this.offsetY = 28,
  });

  @override
  State<StaggerIn> createState() => _StaggerInState();
}

class _StaggerInState extends State<StaggerIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      Future.delayed(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _t,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: _t.value,
        child: Transform.translate(
          offset: Offset(0, (1 - _t.value) * widget.offsetY),
          child: child,
        ),
      ),
    );
  }
}
