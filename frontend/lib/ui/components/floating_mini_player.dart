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

  static void restoreToPlayer(
    BuildContext context,
    PlaybackService playbackService, {
    bool startInFullscreen = false,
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
      MaterialPageRoute(
        builder: (_) => PlayerScreen(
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
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!playbackService.isFloating || playbackService.controller == null) {
      return const SizedBox.shrink();
    }

    final screenWidth = MediaQuery.of(context).size.width;
    final isNarrow = screenWidth < 600;
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final double bottomOffset = bottomPadding + (isNarrow ? 84.0 : 82.0);
    final double barHeight = isNarrow ? 66.0 : 70.0;
    final double thumbWidth = isNarrow ? 108.0 : 116.0;

    final cardContent = Dismissible(
      key: const ValueKey('floating_mini_player_dismiss'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => playbackService.stopFloating(),
      child: LiquidGlassCard(
        borderRadius: 18,
        blurSigma: 20,
        height: barHeight,
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 6, 3),
                child: Row(
                  children: [
                    // Bezel-matched flush 16:9 video preview (tap to restore)
                    GestureDetector(
                      onTap: () => restoreToPlayer(context, playbackService),
                      child: Container(
                        width: thumbWidth,
                        height: double.infinity,
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(13),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Video(
                          controller: playbackService.controller!,
                          controls: NoVideoControls,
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
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    shadows: AppColors.frostedTextShadows,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  subText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: isPlaying ? AppColors.accentBright : AppColors.textSecondary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    shadows: AppColors.frostedTextShadows,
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
                            color: Colors.white,
                            size: 22,
                            shadows: AppColors.frostedTextShadows,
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
                      icon: const Icon(
                        Icons.open_in_full_rounded,
                        color: Colors.white,
                        size: 17,
                        shadows: AppColors.frostedTextShadows,
                      ),
                      tooltip: 'Expand',
                      onPressed: () => restoreToPlayer(
                        context,
                        playbackService,
                        startInFullscreen: true,
                      ),
                    ),

                    // Close mini-player
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.all(6),
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      icon: Icon(
                        Icons.close_rounded,
                        color: Colors.white.withValues(alpha: 0.78),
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
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accent),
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
