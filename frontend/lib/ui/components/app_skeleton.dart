import 'package:flutter/material.dart';
import 'package:skeletonizer/skeletonizer.dart';
import '../../constants/theme.dart';

/// Shared `skeletonizer` wrapper configured with dark-magenta-tuned shimmer tones
/// so content loading matches both Dark Obsidian and Light Lavender themes without
/// spinner clutter.
class AppSkeletonizer extends StatelessWidget {
  final Widget child;
  final bool enabled;
  final bool forceDark;

  const AppSkeletonizer({
    super.key,
    required this.child,
    this.enabled = true,
    this.forceDark = false,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final isDark = forceDark || palette.isDark;
    return Skeletonizer(
      enabled: enabled,
      ignoreContainers: false,
      enableSwitchAnimation: true,
      effect: ShimmerEffect(
        baseColor: isDark ? const Color(0xFF1E0D15) : const Color(0xFFEEDBE3),
        highlightColor: isDark
            ? const Color(0xFF3C1B2A)
            : const Color(0xFFFCF4F7),
        duration: const Duration(milliseconds: 1450),
      ),
      child: child,
    );
  }
}

/// Home screen loading skeleton: horizontal category shelves mirroring the real poster cards,
/// dynamically filling tall desktop & mobile viewports vertically.
class HomeFeedSkeleton extends StatelessWidget {
  final bool isMobile;

  const HomeFeedSkeleton({super.key, required this.isMobile});

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final shelfHeight = isMobile ? 236.0 : 272.0;
    final shelfCount = ((screenHeight / shelfHeight).ceil()).clamp(3, 6);

    return AppSkeletonizer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int i = 0; i < shelfCount; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            CategoryShelfSkeleton(
              isMobile: isMobile,
              wrapInSkeletonizer: false,
            ),
          ],
        ],
      ),
    );
  }
}

/// Horizontal category shelf skeleton used on initial Home load and infinite bottom lazy-load.
/// Dynamically computes card count so ultra-wide and 1080p/1440p/4K desktops fill edge-to-edge.
class CategoryShelfSkeleton extends StatelessWidget {
  final bool isMobile;
  final bool wrapInSkeletonizer;

  const CategoryShelfSkeleton({
    super.key,
    required this.isMobile,
    this.wrapInSkeletonizer = true,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final screenWidth = MediaQuery.of(context).size.width;
    final hPad = isMobile ? 16.0 : 24.0;
    final cardWidth = isMobile ? 128.0 : 152.0;
    final shelfHeight = isMobile ? 236.0 : 272.0;
    final dynamicCardCount =
        (((screenWidth - hPad) / (cardWidth + 12.0)).ceil() + 1).clamp(5, 20);

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 18, hPad, 10),
          child: Row(
            children: [
              const Bone.text(words: 3, fontSize: 16),
              const Spacer(),
              const Bone.text(words: 1, fontSize: 12),
            ],
          ),
        ),
        SizedBox(
          height: shelfHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.symmetric(horizontal: hPad),
            itemCount: dynamicCardCount,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, __) => Container(
              width: cardWidth,
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(AppRadii.md),
                border: Border.all(color: palette.surfaceBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Bone(
                      width: double.infinity,
                      height: double.infinity,
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(AppRadii.md),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(9, 8, 9, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Bone.text(words: 2, fontSize: 12.5),
                        SizedBox(height: 5),
                        Bone.text(words: 1, fontSize: 10.5),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );

    if (!wrapInSkeletonizer) return body;
    return AppSkeletonizer(child: body);
  }
}

/// Poster grid skeleton for the Explore search and category screen.
class ExploreGridSkeleton extends StatelessWidget {
  final int crossAxisCount;
  final EdgeInsetsGeometry padding;

  const ExploreGridSkeleton({
    super.key,
    required this.crossAxisCount,
    this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 100),
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    final mqSize = MediaQuery.of(context).size;
    final cols = crossAxisCount.clamp(2, 14);
    final approxCardHeight = ((mqSize.width / cols) / 0.67) + 12.0;
    final fullRows = ((mqSize.height / approxCardHeight).ceil() + 1).clamp(
      3,
      8,
    );
    return AppSkeletonizer(
      child: GridView.builder(
        padding: padding,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          childAspectRatio: 0.67,
          crossAxisSpacing: 10,
          mainAxisSpacing: 12,
        ),
        itemCount: cols * fullRows,
        itemBuilder: (_, __) => Container(
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(AppRadii.md),
            border: Border.all(color: palette.surfaceBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Bone(
                  width: double.infinity,
                  height: double.infinity,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(AppRadii.md),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.all(8),
                child: Bone.text(words: 2, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Watch history card list skeleton matching 16:9 thumbnail cards.
class HistoryListSkeleton extends StatelessWidget {
  final bool isMobile;

  const HistoryListSkeleton({super.key, required this.isMobile});

  @override
  Widget build(BuildContext context) {
    final palette = AppColors.of(context);
    return AppSkeletonizer(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: isMobile ? 16 : 24,
          vertical: 8,
        ),
        child: Column(
          children: List.generate(
            5,
            (_) => Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: palette.surfaceBorder),
              ),
              child: Row(
                children: [
                  Bone(
                    width: isMobile ? 104 : 128,
                    height: isMobile ? 62 : 74,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Bone.text(words: 3, fontSize: 14),
                        SizedBox(height: 6),
                        Bone.text(words: 2, fontSize: 11.5),
                        SizedBox(height: 8),
                        Bone(
                          width: double.infinity,
                          height: 4,
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                        ),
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
}

/// Series episode rows skeleton used inside Overview modal and Player episodes drawer.
class EpisodeListSkeleton extends StatelessWidget {
  final int count;
  final bool forceDark;

  const EpisodeListSkeleton({
    super.key,
    this.count = 4,
    this.forceDark = false,
  });

  @override
  Widget build(BuildContext context) {
    return AppSkeletonizer(
      forceDark: forceDark,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(
          count,
          (i) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Bone.square(size: 34, borderRadius: BorderRadius.circular(8)),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Bone.text(words: 4, fontSize: 13),
                      SizedBox(height: 6),
                      Bone.text(words: 7, fontSize: 11),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                const Bone.circle(size: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Episode number grid skeleton used in Player details and series quick-switch grid.
class EpisodeGridSkeleton extends StatelessWidget {
  final int crossAxisCount;
  final int count;

  const EpisodeGridSkeleton({
    super.key,
    required this.crossAxisCount,
    this.count = 12,
  });

  @override
  Widget build(BuildContext context) {
    return AppSkeletonizer(
      forceDark: true,
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: crossAxisCount,
          childAspectRatio: crossAxisCount >= 6 ? 1.4 : 1.3,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: count,
        itemBuilder: (_, __) => Bone(
          width: double.infinity,
          height: double.infinity,
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }
}

/// Online subtitle search results skeleton in PlayerSettingsModal.
class SubtitleListSkeleton extends StatelessWidget {
  final int count;

  const SubtitleListSkeleton({super.key, this.count = 5});

  @override
  Widget build(BuildContext context) {
    return AppSkeletonizer(
      forceDark: true,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        physics: const NeverScrollableScrollPhysics(),
        itemCount: count,
        itemBuilder: (_, __) => Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white10),
          ),
          child: const Row(
            children: [
              Bone.square(
                size: 20,
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Bone.text(words: 3, fontSize: 13),
                    SizedBox(height: 5),
                    Bone.text(words: 5, fontSize: 11),
                  ],
                ),
              ),
              SizedBox(width: 12),
              Bone.square(
                size: 20,
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
