import "package:flutter/material.dart";
import "package:media_kit_video/media_kit_video.dart";
import "../../constants/theme.dart";
import "../../services/playback_service.dart";
import "../player/player_screen.dart";
import "liquid_glass.dart";

/// Sleek frosted mini-player bar floating cleanly above [FloatingNavBar],
/// with flush bezel-aligned 16:9 video preview, unified controls, and live progress indicator.
class FloatingMiniPlayer extends StatelessWidget {
  final PlaybackService playbackService;

  const FloatingMiniPlayer({
    super.key,
    required this.playbackService,
  });

  /// Exact docked geometry shared by [FloatingMiniPlayer] and [PlayerScreen]'s
  /// interactive YouTube-style minimize/restore morph animation.
  static ({Rect barRect, Rect videoRect, double thumbWidth, double barHeight, double bottomOffset, bool isNarrow}) computeTargetRects(
    Size screenSize,
    EdgeInsets padding,
  ) {
    final isNarrow = screenSize.width < 600;
    final bottomOffset = padding.bottom + (isNarrow ? 84.0 : 82.0);
    final barHeight = isNarrow ? 68.0 : 72.0;
    final thumbHeight = barHeight - 20.0;
    final thumbWidth = thumbHeight * (16.0 / 9.0);
    final double barTop = screenSize.height - bottomOffset - barHeight;
    final Rect barRect = isNarrow
        ? Rect.fromLTWH(14.0, barTop, (screenSize.width - 28.0).clamp(180.0, 600.0), barHeight)
        : Rect.fromLTWH(screenSize.width - 20.0 - 400.0, barTop, 400.0, barHeight);
    final Rect videoRect = Rect.fromLTWH(
      barRect.left + 14.0,
      barRect.top + 10.0,
      thumbWidth,
      thumbHeight,
    );
    return (
      barRect: barRect,
      videoRect: videoRect,
      thumbWidth: thumbWidth,
      barHeight: barHeight,
      bottomOffset: bottomOffset,
      isNarrow: isNarrow,
    );
  }

  static void restoreToPlayer(
    BuildContext context,
    PlaybackService playbackService, {
    bool startInFullscreen = false,
    Rect? startFromRect,
  }) {
    final player = playbackService.player;
    final controller = playbackService.controller;
    if (player == null || controller == null) return;
    final mediaId = playbackService.mediaId ?? "";
    final epId = playbackService.episodeId;
    final title = playbackService.title ?? "";
    final subtitle = playbackService.subtitle;
    final streamUrl = playbackService.streamUrl ?? "";
    final streamResult = playbackService.streamResult;
    final audioTrack = playbackService.audioTrack;

    playbackService.restore();

    Navigator.of(context).push(
      PlayerScreen.createRoute(
        title: title,
        subtitle: subtitle,
        streamUrl: streamUrl,
        mediaId: mediaId,
        episodeId: epId,
        streamResult: streamResult,
        existingPlayer: player,
        existingController: controller,
        initialAudioTrack: audioTrack,
        startInFullscreen: startInFullscreen,
        animateFromMiniPlayer: !startInFullscreen,
        startFromRect: startFromRect,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!playbackService.isFloating || playbackService.controller == null || playbackService.isInAndroidPip) {
      return const SizedBox.shrink();
    }

    final mq = MediaQuery.of(context);
    final palette = AppColors.of(context);
    final targets = computeTargetRects(mq.size, mq.padding);
    final isNarrow = targets.isNarrow;
    final bottomOffset = targets.bottomOffset;
    final barHeight = targets.barHeight;
    final thumbWidth = targets.thumbWidth;
    final fgShadows = palette.isDark ? AppColors.frostedTextShadows : null;

    final cardContent = Dismissible(
      key: const ValueKey('floating_mini_player_dismiss'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => playbackService.stopFloating(),
      child: LiquidGlassCard(
        borderRadius: barHeight / 2.0,
        blurBackdrop: true,
        interactiveFlex: true,
        height: barHeight,
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 12, 8),
                child: Row(
                  children: [
                    // Uncropped 16:9 video preview nested cleanly inside the capsule pill
                    GestureDetector(
                      onTap: () => restoreToPlayer(context, playbackService),
                      child: SizedBox(
                        width: thumbWidth,
                        height: barHeight - 20.0,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: ColoredBox(
                            color: Colors.black,
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: Video(
                                controller: playbackService.controller!,
                                controls: NoVideoControls,
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Title & secondary status
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => restoreToPlayer(context, playbackService),
                        child: StreamBuilder<bool>(
                          stream: playbackService.player?.stream.playing,
                          initialData: playbackService.player?.state.playing ?? true,
                          builder: (context, playingSnap) {
                            final isPlaying = playingSnap.data ?? true;
                            final subText = (playbackService.subtitle != null &&
                                    playbackService.subtitle!.trim().isNotEmpty)
                                ? playbackService.subtitle!
                                : (isPlaying ? 'Playing' : 'Paused');
                            return Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  playbackService.title ?? "Now Playing",
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: palette.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    shadows: fgShadows,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isPlaying ? palette.accentBright : palette.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    shadows: fgShadows,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),

                    // Play / Pause control
                    StreamBuilder<bool>(
                      stream: playbackService.player?.stream.playing,
                      initialData: playbackService.player?.state.playing ?? true,
                      builder: (context, snapshot) {
                        final isPlaying = snapshot.data ?? true;
                        return IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(6),
                          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                          icon: Icon(
                            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: palette.textPrimary,
                            size: 22,
                            shadows: fgShadows,
                          ),
                          tooltip: isPlaying ? 'Pause' : 'Play',
                          onPressed: () => playbackService.player?.playOrPause(),
                        );
                      },
                    ),

                    // Expand to Fullscreen
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: Icon(
                        Icons.open_in_full_rounded,
                        color: palette.textPrimary,
                        size: 17,
                        shadows: fgShadows,
                      ),
                      tooltip: 'Expand',
                      onPressed: () => restoreToPlayer(
                        context,
                        playbackService,
                        startInFullscreen: true,
                        startFromRect: targets.videoRect,
                      ),
                    ),

                    // Close mini-player
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: Icon(
                        Icons.close_rounded,
                        color: palette.iconMuted,
                        size: 19,
                        shadows: AppColors.frostedTextShadows,
                      ),
                      tooltip: 'Close',
                      onPressed: playbackService.stopFloating,
                    ),
                  ],
                ),
              ),
            ),

            // Bottom subtle playback progress indicator
            StreamBuilder<Duration>(
              stream: playbackService.player?.stream.position,
              initialData: playbackService.player?.state.position ?? Duration.zero,
              builder: (context, posSnap) {
                final pos = posSnap.data?.inMilliseconds ?? 0;
                final dur = playbackService.player?.state.duration.inMilliseconds ?? 0;
                final ratio = dur > 0 ? (pos / dur).clamp(0.0, 1.0) : 0.0;
                return SizedBox(
                  height: 2,
                  child: LinearProgressIndicator(
                    value: ratio,
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accentBright),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );

    if (isNarrow) {
      return Positioned(
        left: 14,
        right: 14,
        bottom: bottomOffset,
        child: cardContent,
      );
    }

    return Positioned(
      right: 20,
      bottom: bottomOffset,
      width: 390,
      child: cardContent,
    );
  }
}
