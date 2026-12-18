import '../components/app_toast.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../constants/theme.dart';
import '../../models/media_item.dart' hide SubtitleTrack;
import '../../services/settings_service.dart';
import '../components/liquid_glass.dart';
import 'player_settings_modal.dart';

class DesktopHUD extends StatefulWidget {
  final bool isPartySynced;
  final VoidCallback? onTogglePartySync;
  final bool isVisible;
  final bool isBuffering;
  final String title;
  final String? subtitle;
  final bool isPlaying;
  final Duration position;
  final Duration buffered;
  final Duration duration;
  final double volume;
  final bool isMuted;
  final bool isFullscreen;
  final bool isOffline;
  final bool isRoom;
  final String? roomCode;
  final int participantCount;
  final bool isChatOpen;
  final bool hasEpisodes;
  final bool isEpisodesOpen;
  final StreamResult? streamResult;
  final List<StreamSource>? qualitySources;
  final String currentQuality;
  final String currentAudioTrack;
  final String currentSubtitle;
  final List<String> availableAudioTracks;
  final List<String> availableSubtitles;
  final VoidCallback onPlayPause;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<double> onVolumeChange;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onToggleChat;
  final VoidCallback? onToggleEpisodes;
  final VoidCallback onBack;
  final VoidCallback? onCreateRoom;
  final ValueChanged<StreamSource>? onSelectQuality;
  final ValueChanged<String>? onSelectAudioTrack;
  final ValueChanged<String>? onSelectSubtitle;
  final VoidCallback? onBackgroundTap;
  final void Function(PlayerSettingsTab tab)? onOpenPlayerSettings;
  final VoidCallback? onCastPressed;
  final VoidCallback? onTogglePinOnTop;
  final bool isPinnedOnTop;
  final void Function(bool isLeft)? onDoubleTapSeek;
  final VoidCallback? onOpenVolumeHud;
  final VoidCallback? onVolumeSwipeStart;
  final ValueChanged<double>? onVolumeSwipeUpdate;
  final VoidCallback? onVolumeSwipeEnd;
  final VoidCallback? onZoomStart;
  final ValueChanged<double>? onZoomUpdate;
  final VoidCallback? onZoomEnd;
  final bool isZoomed;
  final ValueChanged<Offset>? onZoomPanUpdate;

  const DesktopHUD({
    super.key,
    required this.isVisible,
    required this.title,
    this.subtitle,
    required this.isPlaying,
    required this.position,
    this.buffered = Duration.zero,
    required this.duration,
    required this.volume,
    required this.isMuted,
    required this.isFullscreen,
    this.isOffline = false,
    required this.isRoom,
    this.roomCode,
    this.participantCount = 1,
    required this.isChatOpen,
    this.hasEpisodes = false,
    this.isEpisodesOpen = false,
    this.isBuffering = false,
    this.streamResult,
    this.qualitySources,
    this.currentQuality = 'Auto',
    this.currentAudioTrack = 'Default',
    this.currentSubtitle = 'Off',
    this.availableAudioTracks = const [],
    this.availableSubtitles = const ['Off'],
    required this.onPlayPause,
    required this.onSeek,
    required this.onVolumeChange,
    required this.onToggleMute,
    required this.onToggleFullscreen,
    required this.onToggleChat,
    this.onToggleEpisodes,
    required this.onBack,
    this.onCreateRoom,
    this.onSelectQuality,
    this.onSelectAudioTrack,
    this.onSelectSubtitle,
    this.isPartySynced = true,
    this.onTogglePartySync,
    this.onBackgroundTap,
    this.onOpenPlayerSettings,
    this.onCastPressed,
    this.onTogglePinOnTop,
    this.isPinnedOnTop = false,
    this.onDoubleTapSeek,
    this.onOpenVolumeHud,
    this.onVolumeSwipeStart,
    this.onVolumeSwipeUpdate,
    this.onVolumeSwipeEnd,
    this.onZoomStart,
    this.onZoomUpdate,
    this.onZoomEnd,
    this.isZoomed = false,
    this.onZoomPanUpdate,
  });

  @override
  State<DesktopHUD> createState() => _DesktopHUDState();
}

class _DesktopHUDState extends State<DesktopHUD> {
  double? _dragPercent;
  String? _seekIndicatorText;
  bool _showSeekIndicator = false;
  bool _seekIsLeft = false;
  int _seekStepSeconds = 10;
  Timer? _seekHideTimer;
  bool _isRightVolumeDrag = false;
  bool _isPinchZoom = false;
  bool _isZoomPan = false;

  @override
  void dispose() {
    _seekHideTimer?.cancel();
    super.dispose();
  }

  void _triggerSeekFeedback(String text, {required bool isLeft, required int stepSeconds}) {
    setState(() {
      _seekIndicatorText = text;
      _showSeekIndicator = true;
      _seekIsLeft = isLeft;
      _seekStepSeconds = stepSeconds;
    });
    _seekHideTimer?.cancel();
    _seekHideTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) {
        setState(() {
          _showSeekIndicator = false;
        });
      }
    });
  }

  IconData _seekIcon(bool isLeft, int step) {
    if (step == 5) {
      return isLeft ? Icons.replay_5_rounded : Icons.forward_5_rounded;
    }
    if (step == 10) {
      return isLeft ? Icons.replay_10_rounded : Icons.forward_10_rounded;
    }
    if (step == 30) {
      return isLeft ? Icons.replay_30_rounded : Icons.forward_30_rounded;
    }
    return isLeft ? Icons.fast_rewind_rounded : Icons.fast_forward_rounded;
  }

  String _formatDuration(Duration d) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    final seconds = d.inSeconds.remainder(60);
    if (hours > 0) {
      return '$hours:${twoDigits(minutes)}:${twoDigits(seconds)}';
    }
    return '${twoDigits(minutes)}:${twoDigits(seconds)}';
  }

  void _showMobileSettingsSheet(BuildContext context) {
    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      builder: (ctx) {
        final palette = AppColors.of(ctx);
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Quality tile
              if (widget.streamResult != null && widget.streamResult!.sources.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.tune_rounded, color: AppColors.accentBright),
                  title: Text('Video Quality', style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold)),
                  subtitle: Text(widget.currentQuality, style: TextStyle(color: palette.textSecondary, fontSize: 12)),
                  trailing: Icon(Icons.chevron_right_rounded, color: palette.iconMuted),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showQualitySubSheet(context);
                  },
                ),

              // Audio Dub tile
              ListTile(
                leading: const Icon(Icons.audiotrack_rounded, color: AppColors.accentBright),
                title: Text('Audio Dub / Language', style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold)),
                subtitle: Text(widget.currentAudioTrack, style: TextStyle(color: palette.textSecondary, fontSize: 12)),
                trailing: Icon(Icons.chevron_right_rounded, color: palette.iconMuted),
                onTap: () {
                  Navigator.pop(ctx);
                  _showAudioSubSheet(context);
                },
              ),

              // Subtitles tile
              ListTile(
                leading: const Icon(Icons.subtitles_rounded, color: AppColors.accentBright),
                title: Text('Subtitles / Captions', style: TextStyle(color: palette.textPrimary, fontWeight: FontWeight.bold)),
                subtitle: Text(widget.currentSubtitle, style: TextStyle(color: palette.textSecondary, fontSize: 12)),
                trailing: Icon(Icons.chevron_right_rounded, color: palette.iconMuted),
                onTap: () {
                  Navigator.pop(ctx);
                  _showSubtitleSubSheet(context);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  void _showQualitySubSheet(BuildContext context) {
    if (widget.streamResult == null || widget.streamResult!.sources.isEmpty) return;
    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      builder: (ctx) {
        final palette = AppColors.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text('Select Quality', style: TextStyle(color: palette.textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            ...widget.streamResult!.sources.map((src) {
              final isSelected = src.quality == widget.currentQuality || (widget.currentQuality == 'Auto' && src == widget.streamResult!.sources.first);
              return ListTile(
                leading: Icon(
                  isSelected ? Icons.check_circle_rounded : Icons.circle_outlined,
                  color: isSelected ? AppColors.accentBright : palette.iconMuted,
                ),
                title: Text(src.quality, style: TextStyle(color: isSelected ? AppColors.accentBright : palette.textPrimary, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onSelectQuality?.call(src);
                },
              );
            }),
          ],
        );
      },
    );
  }

  void _showAudioSubSheet(BuildContext context) {
    final tracks = widget.availableAudioTracks.isNotEmpty
        ? widget.availableAudioTracks
        : ['Audio 1: English (Stereo)', 'Audio 2: Multi-Audio'];
    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      builder: (ctx) {
        final palette = AppColors.of(ctx);
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text('Select Audio Track', style: TextStyle(color: palette.textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              ...tracks.map((track) {
                final isSelected = track == widget.currentAudioTrack || (widget.currentAudioTrack == 'Default' && track.contains('1'));
                return ListTile(
                  leading: Icon(
                    isSelected ? Icons.check_circle_rounded : Icons.circle_outlined,
                    color: isSelected ? AppColors.accentBright : palette.iconMuted,
                  ),
                  title: Text(track, style: TextStyle(color: isSelected ? AppColors.accentBright : palette.textPrimary, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onSelectAudioTrack?.call(track);
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  void _showSubtitleSubSheet(BuildContext context) {
    final subs = widget.availableSubtitles.isNotEmpty
        ? widget.availableSubtitles
        : ['Off', 'English [CC]', 'Spanish', 'French', 'German'];
    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      builder: (ctx) {
        final palette = AppColors.of(ctx);
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text('Select Subtitles', style: TextStyle(color: palette.textPrimary, fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              ...subs.map((s) {
                final isSelected = s == widget.currentSubtitle || (widget.currentSubtitle == 'Off' && s == 'Off');
                return ListTile(
                  leading: Icon(
                    isSelected ? Icons.check_circle_rounded : Icons.circle_outlined,
                    color: isSelected ? AppColors.accentBright : palette.iconMuted,
                  ),
                  title: Text(s, style: TextStyle(color: isSelected ? AppColors.accentBright : palette.textPrimary, fontWeight: isSelected ? FontWeight.bold : FontWeight.normal)),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onSelectSubtitle?.call(s);
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPartySynced = widget.isPartySynced;
    final onTogglePartySync = widget.onTogglePartySync;
    final isVisible = widget.isVisible;
    final title = widget.title;
    final subtitle = widget.subtitle;
    final isPlaying = widget.isPlaying;
    final position = widget.position;
    final duration = widget.duration;
    final volume = widget.volume;
    final isMuted = widget.isMuted;
    final isFullscreen = widget.isFullscreen;
    final isRoom = widget.isRoom;
    final roomCode = widget.roomCode;
    final participantCount = widget.participantCount;
    final isChatOpen = widget.isChatOpen;
    final hasEpisodes = widget.hasEpisodes;
    final isEpisodesOpen = widget.isEpisodesOpen;
    final streamResult = widget.streamResult;
    final availableAudioTracks = widget.availableAudioTracks;
    final availableSubtitles = widget.availableSubtitles;
    final onPlayPause = widget.onPlayPause;
    final onSeek = widget.onSeek;
    final onVolumeChange = widget.onVolumeChange;
    final onToggleMute = widget.onToggleMute;
    final onToggleFullscreen = widget.onToggleFullscreen;
    final onToggleChat = widget.onToggleChat;
    final onToggleEpisodes = widget.onToggleEpisodes;
    final onBack = widget.onBack;
    final onCreateRoom = widget.onCreateRoom;
    final onSelectQuality = widget.onSelectQuality;
    final onSelectAudioTrack = widget.onSelectAudioTrack;
    final onSelectSubtitle = widget.onSelectSubtitle;
    final onBackgroundTap = widget.onBackgroundTap;
    final isMobilePlatform = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = isMobilePlatform || screenWidth < 650;

    return AnimatedOpacity(
      opacity: isVisible ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 250),
      child: IgnorePointer(
        ignoring: !isVisible,
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withOpacity(0.85),
                Colors.transparent,
                Colors.transparent,
                Colors.black.withOpacity(0.92),
              ],
              stops: const [0.0, 0.22, 0.70, 1.0],
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Gesture Background (Tapping hides HUD immediately; double-tap seeks strictly left/right; right-edge drag adjusts volume)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth > 0 ? constraints.maxWidth : 360.0;
                    final height = constraints.maxHeight > 0 ? constraints.maxHeight : 260.0;
                    final bool hasVolumeSwipe = widget.onVolumeSwipeUpdate != null;
                    final bool hasZoom = widget.onZoomUpdate != null;
                    final bool hasScaleOrDrag = hasVolumeSwipe || hasZoom || widget.isZoomed;
                    return GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: () {
                        if (onBackgroundTap != null) {
                          onBackgroundTap();
                        }
                      },
                      onDoubleTapDown: (details) {
                        final dx = details.localPosition.dx;
                        final bool isLeft = dx < width * 0.40;
                        final bool isRight = dx > width * 0.60;
                        if (!isLeft && !isRight) return;
                        if (widget.onDoubleTapSeek != null) {
                          widget.onDoubleTapSeek!(isLeft);
                          return;
                        }
                        int seekSecs = 10;
                        try {
                          seekSecs = Provider.of<SettingsService>(context, listen: false).seekDurationSeconds;
                        } catch (_) {}
                        final seekDur = Duration(seconds: seekSecs);
                        if (isLeft) {
                          final newPos = position - seekDur;
                          onSeek(newPos < Duration.zero ? Duration.zero : newPos);
                          _triggerSeekFeedback('-${seekSecs}s', isLeft: true, stepSeconds: seekSecs);
                        } else {
                          final newPos = position + seekDur;
                          onSeek(newPos > duration ? duration : newPos);
                          _triggerSeekFeedback('+${seekSecs}s', isLeft: false, stepSeconds: seekSecs);
                        }
                      },
                      onScaleStart: hasScaleOrDrag
                          ? (details) {
                              _isPinchZoom = false;
                              _isZoomPan = false;
                              _isRightVolumeDrag = false;
                              if (hasZoom && details.pointerCount >= 2) {
                                _isPinchZoom = true;
                                widget.onZoomStart?.call();
                              } else if (widget.isZoomed && widget.onZoomPanUpdate != null) {
                                _isZoomPan = true;
                              } else if (hasVolumeSwipe && details.localFocalPoint.dx >= width * 0.72) {
                                _isRightVolumeDrag = true;
                                widget.onVolumeSwipeStart?.call();
                              }
                            }
                          : null,
                      onScaleUpdate: hasScaleOrDrag
                          ? (details) {
                              if (hasZoom && details.pointerCount >= 2) {
                                if (_isRightVolumeDrag) {
                                  _isRightVolumeDrag = false;
                                  widget.onVolumeSwipeEnd?.call();
                                }
                                _isZoomPan = false;
                                if (!_isPinchZoom) {
                                  _isPinchZoom = true;
                                  widget.onZoomStart?.call();
                                }
                                widget.onZoomUpdate?.call(details.scale);
                                return;
                              }
                              if (_isPinchZoom) return;
                              if (_isZoomPan) {
                                widget.onZoomPanUpdate?.call(details.focalPointDelta);
                                return;
                              }
                              if (_isRightVolumeDrag) {
                                widget.onVolumeSwipeUpdate?.call(
                                  -details.focalPointDelta.dy / (height * 0.65),
                                );
                              }
                            }
                          : null,
                      onScaleEnd: hasScaleOrDrag
                          ? (_) {
                              if (_isPinchZoom) {
                                _isPinchZoom = false;
                                widget.onZoomEnd?.call();
                              }
                              if (_isRightVolumeDrag) {
                                _isRightVolumeDrag = false;
                                widget.onVolumeSwipeEnd?.call();
                              }
                              _isZoomPan = false;
                            }
                          : null,
                      child: Container(color: Colors.transparent),
                    );
                  },
                ),
              ),

              // Animated Double-Tap Seek Feedback Indicators (strictly left or right, never centered)
              if (_showSeekIndicator && _seekIndicatorText != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Align(
                      alignment: _seekIsLeft ? const Alignment(-0.64, 0.0) : const Alignment(0.64, 0.0),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.75),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: AppColors.surfaceBorder),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.accent.withValues(alpha: 0.2),
                              blurRadius: 16,
                            ),
                          ],
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _seekIcon(_seekIsLeft, _seekStepSeconds),
                              color: AppColors.accentBright,
                              size: 22,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _seekIndicatorText!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              // Concentric Center Play/Pause & Buffering Spinner (Exact Screen & Viewport Center)
              Center(
                child: widget.isBuffering
                    ? Container(
                        width: 64,
                        height: 64,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                        ),
                        child: const CircularProgressIndicator(
                          color: AppColors.accent,
                          strokeWidth: 3.5,
                        ),
                      )
                    : Material(
                        color: Colors.black.withValues(alpha: 0.5),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onPlayPause,
                          child: Container(
                            width: 64,
                            height: 64,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
                            ),
                            child: Icon(
                              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                              size: 38,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
              ),

              // Top Bar
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  top: isMobile || isFullscreen,
                  bottom: false,
                  left: isMobile || isFullscreen,
                  right: isMobile || isFullscreen,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isMobile ? 8.0 : 16.0,
                    vertical: isMobile ? 2.0 : 6.0,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
                        onPressed: onBack,
                        tooltip: 'Back',
                        visualDensity: VisualDensity.compact,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: isMobile ? 14.5 : 16,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (subtitle != null) ...[
                              const SizedBox(height: 1),
                              Text(
                                subtitle!,
                                style: TextStyle(
                                  color: Colors.white.withOpacity(0.7),
                                  fontSize: isMobile ? 11 : 12,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                            if (widget.isOffline) ...[
                              const SizedBox(height: 3),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.greenAccent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: Colors.greenAccent.withValues(alpha: 0.45)),
                                ),
                                child: const Text(
                                  'OFFLINE',
                                  style: TextStyle(
                                    color: Colors.greenAccent,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      if (isMobilePlatform && widget.onOpenVolumeHud != null) ...[
                        GestureDetector(
                          onLongPress: onToggleMute,
                          child: IconButton(
                            icon: Icon(
                              isMuted || volume <= 0.01
                                  ? Icons.volume_off_rounded
                                  : (volume < 0.45 ? Icons.volume_down_rounded : Icons.volume_up_rounded),
                              color: Colors.white,
                              size: 20,
                            ),
                            tooltip: 'Volume',
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.onOpenVolumeHud,
                          ),
                        ),
                        const SizedBox(width: 2),
                      ],

                      // Room Mode or Create Watch Party
                      if (isRoom) ...[
                        if (isMobile) ...[
                          // Mobile compact room pill
                          InkWell(
                            onTap: () {
                              if (roomCode != null) {
                                Clipboard.setData(ClipboardData(text: roomCode!));
                                AppToast.show(context, 'Room code copied: $roomCode', type: ToastType.success, duration: const Duration(seconds: 2));
                              }
                            },
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceElevated.withOpacity(0.9),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: AppColors.surfaceBorder),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.people_alt_rounded, color: AppColors.accent, size: 14),
                                  const SizedBox(width: 4),
                                  Text(
                                    '$participantCount',
                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                  ),
                                  if (roomCode != null) ...[
                                    const SizedBox(width: 4),
                                    Text(
                                      '• $roomCode',
                                      style: const TextStyle(color: AppColors.accentBright, fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ] else ...[
                          // Desktop full room badge
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated.withOpacity(0.85),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppColors.surfaceBorder),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.people_alt_rounded, color: AppColors.accent, size: 16),
                                const SizedBox(width: 6),
                                Text(
                                  '$participantCount online',
                                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
                                ),
                                if (roomCode != null) ...[
                                  const SizedBox(width: 8),
                                  InkWell(
                                    onTap: () {
                                      Clipboard.setData(ClipboardData(text: roomCode!));
                                      AppToast.show(context, 'Room code copied: $roomCode', type: ToastType.success, duration: const Duration(seconds: 2));
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.accent.withOpacity(0.32),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Row(
                                        children: [
                                          Text(
                                            'ROOM: $roomCode',
                                            style: const TextStyle(
                                              color: AppColors.accentBright,
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              letterSpacing: 1,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          const Icon(Icons.copy_rounded, color: AppColors.accentBright, size: 12),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (onTogglePartySync != null) ...[
                                    const SizedBox(width: 6),
                                    InkWell(
                                      onTap: onTogglePartySync,
                                      borderRadius: BorderRadius.circular(4),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: isPartySynced ? Colors.green.withValues(alpha: 0.2) : Colors.orange.withValues(alpha: 0.2),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(color: isPartySynced ? Colors.greenAccent : Colors.orangeAccent, width: 0.8),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              isPartySynced ? Icons.sync_rounded : Icons.sync_disabled_rounded,
                                              color: isPartySynced ? Colors.greenAccent : Colors.orangeAccent,
                                              size: 13,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              isPartySynced ? 'SYNCED' : 'ALONE',
                                              style: TextStyle(
                                                color: isPartySynced ? Colors.greenAccent : Colors.orangeAccent,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.bold,
                                                letterSpacing: 0.5,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(width: 6),
                        // Chat Button
                        IconButton(
                          icon: Icon(
                            isChatOpen ? Icons.chat_bubble_rounded : Icons.chat_bubble_outline_rounded,
                            color: isChatOpen ? AppColors.accent : Colors.white,
                            size: 20,
                          ),
                          tooltip: isChatOpen ? 'Close Chat' : 'Open Chat',
                          visualDensity: VisualDensity.compact,
                          onPressed: onToggleChat,
                        ),
                      ] else if (isFullscreen) ...[
                        // Solo Mode: Button to initiate a room on demand
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent.withOpacity(0.30),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            side: const BorderSide(color: AppColors.accentMid),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            padding: EdgeInsets.symmetric(horizontal: isMobile ? 10 : 14, vertical: 6),
                          ),
                          icon: const Icon(Icons.group_add_rounded, size: 16),
                          label: Text(
                            isMobile ? 'Party' : 'Watch Party',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          onPressed: onCreateRoom,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

              // Bottom Bar (Progress Bar + Controls)
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: SafeArea(
                  top: false,
                  bottom: isMobile || isFullscreen,
                  left: isMobile || isFullscreen,
                  right: isMobile || isFullscreen,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isMobile ? 8.0 : 16.0,
                    vertical: isMobile ? 0.0 : 4.0,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Seek Bar Row
                      Row(
                        children: [
                          Text(
                            _formatDuration(_dragPercent != null && duration.inMilliseconds > 0
                                ? Duration(milliseconds: (_dragPercent! * duration.inMilliseconds).toInt())
                                : position),
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: isMobile ? 10.5 : 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Builder(
                              builder: (context) {
                                final totalMs = duration.inMilliseconds;
                                final playedRatio = _dragPercent ??
                                    (totalMs > 0
                                        ? (position.inMilliseconds / totalMs).clamp(0.0, 1.0)
                                        : 0.0);
                                final rawBufRatio = totalMs > 0
                                    ? (widget.buffered.inMilliseconds / totalMs).clamp(0.0, 1.0)
                                    : 0.0;
                                final bufferedRatio = rawBufRatio > playedRatio ? rawBufRatio : playedRatio;
                                return SliderTheme(
                                  data: SliderThemeData(
                                    trackHeight: 3.5,
                                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                                    activeTrackColor: AppColors.accentBright,
                                    secondaryActiveTrackColor: Colors.white.withValues(alpha: 0.36),
                                    inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
                                    thumbColor: Colors.white,
                                    overlayColor: AppColors.accentGlow,
                                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
                                    trackShape: const RoundedRectSliderTrackShape(),
                                  ),
                                  child: Slider(
                                    value: playedRatio,
                                    secondaryTrackValue: bufferedRatio,
                                    onChangeStart: (p) {
                                      setState(() => _dragPercent = p);
                                    },
                                    onChanged: (p) {
                                      setState(() => _dragPercent = p);
                                    },
                                    onChangeEnd: (percent) {
                                      final targetMs = (percent * duration.inMilliseconds).toInt();
                                      onSeek(Duration(milliseconds: targetMs));
                                      setState(() => _dragPercent = null);
                                    },
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            _formatDuration(duration),
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: isMobile ? 10.5 : 12,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 2),

                      // Controls Row - Responsive LayoutBuilder (Guarantees 0 Overflow)
                      LayoutBuilder(
                        builder: (ctx, constraints) {
                          final availW = constraints.maxWidth;
                          final showVolSlider = !isMobilePlatform && availW > 380;
                          final volSliderWidth = availW > 680 ? 104.0 : 72.0;
                          final showIndividualMenus = !isMobilePlatform && availW > 560;

                          return Row(
                            children: [
                              // Play/Pause
                              IconButton(
                                icon: Icon(
                                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 26,
                                ),
                                visualDensity: VisualDensity.compact,
                                onPressed: onPlayPause,
                              ),

                              // Rewind 5s
                              IconButton(
                                icon: const Icon(Icons.replay_5_rounded, color: Colors.white70, size: 20),
                                tooltip: 'Rewind 5s',
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  final target = position - const Duration(seconds: 5);
                                  onSeek(target < Duration.zero ? Duration.zero : target);
                                },
                              ),

                              // Fast Forward 5s
                              IconButton(
                                icon: const Icon(Icons.forward_5_rounded, color: Colors.white70, size: 20),
                                tooltip: 'Fast Forward 5s',
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  final target = position + const Duration(seconds: 5);
                                  onSeek(target > duration ? duration : target);
                                },
                              ),

                              // Desktop volume control beside seek buttons (unified 0%..250% with 100% magnetic snap & danger color)
                              if (!isMobilePlatform) ...[
                                Builder(
                                  builder: (_) {
                                    final double rawVol = isMuted ? 0.0 : volume.clamp(0.0, 2.5);
                                    final int pct = (rawVol * 100).round();
                                    final Color volColor = rawVol > 1.50
                                        ? const Color(0xFFFF3B30)
                                        : (rawVol > 1.005 ? const Color(0xFFFFB020) : AppColors.accentBright);
                                    final Color iconColor = rawVol > 1.005 ? volColor : Colors.white;
                                    final double sliderW = showVolSlider ? (availW > 740 ? 124.0 : 94.0) : 0.0;

                                    return Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          icon: Icon(
                                            isMuted || rawVol == 0
                                                ? Icons.volume_off_rounded
                                                : (rawVol < 0.45 ? Icons.volume_down_rounded : Icons.volume_up_rounded),
                                            color: iconColor,
                                            size: 20,
                                          ),
                                          tooltip: isMuted ? 'Unmute' : 'Mute ($pct%)',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: onToggleMute,
                                        ),
                                        if (showVolSlider) ...[
                                          SizedBox(
                                            width: sliderW,
                                            height: 28,
                                            child: Stack(
                                              alignment: Alignment.center,
                                              children: [
                                                // Subtle 100% snap marker notch along track
                                                Positioned(
                                                  left: ((sliderW - 18) * (1.0 / 2.5)) + 9,
                                                  child: IgnorePointer(
                                                    child: Container(
                                                      width: 2,
                                                      height: 10,
                                                      decoration: BoxDecoration(
                                                        color: Colors.white.withValues(alpha: 0.6),
                                                        borderRadius: BorderRadius.circular(1),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                SliderTheme(
                                                  data: SliderThemeData(
                                                    trackHeight: 3.5,
                                                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5.5),
                                                    overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                                                    activeTrackColor: volColor,
                                                    inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
                                                    thumbColor: rawVol > 1.005 ? volColor : Colors.white,
                                                    overlayColor: volColor.withValues(alpha: 0.26),
                                                    trackShape: const RoundedRectSliderTrackShape(),
                                                  ),
                                                  child: Slider(
                                                    min: 0.0,
                                                    max: 2.5,
                                                    value: rawVol,
                                                    onChanged: (v) {
                                                      // Magnetically snap to 100% (1.00) so users don't accidentally hit 101%
                                                      final snapped = (v - 1.0).abs() <= 0.06
                                                          ? 1.0
                                                          : ((v * 100).round() / 100.0);
                                                      onVolumeChange(snapped.clamp(0.0, 2.5));
                                                    },
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          SizedBox(
                                            width: 38,
                                            child: Text(
                                              '$pct%',
                                              style: TextStyle(
                                                color: rawVol > 1.005 ? volColor : Colors.white.withValues(alpha: 0.85),
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                fontFeatures: const [FontFeature.tabularFigures()],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    );
                                  },
                                ),
                              ],

                              const Spacer(),

                              // Seasons & Episodes Button (fullscreen series)
                              if (isFullscreen && hasEpisodes && onToggleEpisodes != null)
                                IconButton(
                                  icon: Icon(
                                    Icons.video_library_rounded,
                                    color: isEpisodesOpen ? AppColors.accent : Colors.white,
                                    size: 20,
                                  ),
                                  tooltip: isEpisodesOpen ? 'Close Episodes' : 'Seasons & Episodes',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: onToggleEpisodes,
                                ),

                              // Quick Settings Button (Mobile or constrained width)
                              if (!showIndividualMenus || widget.onOpenPlayerSettings != null) ...[
                                if (widget.onOpenPlayerSettings != null) ...[
                                  IconButton(
                                    icon: const Icon(Icons.subtitles_rounded, color: Colors.white, size: 20),
                                    tooltip: 'Subtitles & Captions',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => widget.onOpenPlayerSettings!(PlayerSettingsTab.subs),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.dns_rounded, color: Colors.white, size: 20),
                                    tooltip: 'Servers & Audio Dubs',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => widget.onOpenPlayerSettings!(PlayerSettingsTab.servers),
                                  ),
                                  if (widget.onTogglePinOnTop != null)
                                    IconButton(
                                      icon: Icon(
                                        widget.isPinnedOnTop ? Icons.push_pin_rounded : Icons.picture_in_picture_alt_rounded,
                                        color: widget.isPinnedOnTop ? AppColors.accent : Colors.white,
                                        size: 20,
                                      ),
                                      tooltip: widget.isPinnedOnTop ? 'Restore Window' : 'Detach & Pin on Top',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: widget.onTogglePinOnTop,
                                    ),
                                  if (widget.onCastPressed != null)
                                    IconButton(
                                      icon: const Icon(Icons.cast_rounded, color: Colors.white, size: 20),
                                      tooltip: 'Cast to TV',
                                      visualDensity: VisualDensity.compact,
                                      onPressed: widget.onCastPressed,
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.tune_rounded, color: Colors.white, size: 20),
                                    tooltip: 'Player Settings',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => widget.onOpenPlayerSettings!(PlayerSettingsTab.quality),
                                  ),
                                ] else
                                  IconButton(
                                    icon: const Icon(Icons.tune_rounded, color: Colors.white, size: 21),
                                    tooltip: 'Quality & Audio Settings',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => _showMobileSettingsSheet(context),
                                  ),
                              ] else ...[
                            // Desktop: Individual Upward Popup Menus
                            // Audio Dub / Track Selector
                            PopupMenuButton<String>(
                              tooltip: 'Audio Dub / Languages',
                              icon: const Icon(Icons.audiotrack_rounded, color: Colors.white, size: 20),
                              color: AppColors.surfaceElevated,
                              elevation: 8,
                              position: PopupMenuPosition.over,
                              offset: const Offset(0, -220),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: AppColors.surfaceBorder)),
                              constraints: const BoxConstraints(minWidth: 220, maxWidth: 360),
                              itemBuilder: (ctx) {
                                final tracks = availableAudioTracks.isNotEmpty
                                    ? availableAudioTracks
                                    : ['Audio 1: English (Stereo)', 'Audio 2: Multi-Audio'];
                                return tracks.map((track) {
                                  final isSelected = track == widget.currentAudioTrack || (widget.currentAudioTrack == 'Default' && track.contains('1'));
                                  return PopupMenuItem<String>(
                                    value: track,
                                    child: Row(
                                      children: [
                                        Icon(
                                          isSelected ? Icons.check : Icons.volume_up_outlined,
                                          size: 16,
                                          color: isSelected ? AppColors.accent : Colors.white54,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            track,
                                            style: TextStyle(
                                              color: isSelected ? AppColors.accent : Colors.white,
                                              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                              fontSize: 13,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList();
                              },
                              onSelected: onSelectAudioTrack,
                            ),

                            // Subtitle Track Selector
                            PopupMenuButton<String>(
                              tooltip: 'Subtitles / Captions',
                              icon: const Icon(Icons.subtitles_rounded, color: Colors.white, size: 20),
                              color: AppColors.surfaceElevated,
                              elevation: 8,
                              position: PopupMenuPosition.over,
                              offset: const Offset(0, -220),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: AppColors.surfaceBorder)),
                              constraints: const BoxConstraints(minWidth: 220, maxWidth: 360),
                              itemBuilder: (ctx) {
                                final subs = availableSubtitles.isNotEmpty
                                    ? availableSubtitles
                                    : ['Off', 'English [CC]', 'Spanish', 'French', 'German'];
                                return subs.map((s) {
                                  final isSelected = s == widget.currentSubtitle || (widget.currentSubtitle == 'Off' && s == 'Off');
                                  return PopupMenuItem<String>(
                                    value: s,
                                    child: Row(
                                      children: [
                                        Icon(
                                          isSelected ? Icons.check : Icons.subtitles_outlined,
                                          size: 16,
                                          color: isSelected ? AppColors.accent : Colors.white54,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            s,
                                            style: TextStyle(
                                              color: isSelected ? AppColors.accent : Colors.white,
                                              fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                              fontSize: 13,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList();
                              },
                              onSelected: onSelectSubtitle,
                            ),

                            // Dynamic Quality & Sources Selector
                            if ((widget.qualitySources ?? streamResult?.sources ?? const <StreamSource>[]).isNotEmpty)
                              PopupMenuButton<StreamSource>(
                                tooltip: 'Dynamic Sources & Quality',
                                icon: const Icon(Icons.tune_rounded, color: Colors.white, size: 20),
                                color: AppColors.surfaceElevated,
                                elevation: 8,
                                position: PopupMenuPosition.over,
                                offset: const Offset(0, -220),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: AppColors.surfaceBorder)),
                                constraints: const BoxConstraints(minWidth: 240, maxWidth: 380),
                                itemBuilder: (ctx) {
                                  final qSources = widget.qualitySources ?? streamResult!.sources;
                                  return qSources.map((src) {
                                    final isSelected = src.quality == widget.currentQuality ||
                                        (qSources.length == 1 && widget.currentQuality.isNotEmpty);
                                    return PopupMenuItem<StreamSource>(
                                      value: src,
                                      child: Row(
                                        children: [
                                          Icon(
                                            isSelected ? Icons.check : Icons.hd_outlined,
                                            size: 16,
                                            color: isSelected ? AppColors.accent : Colors.white54,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              src.quality,
                                              style: TextStyle(
                                                color: isSelected ? AppColors.accent : Colors.white,
                                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                                fontSize: 13,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }).toList();
                                },
                                onSelected: onSelectQuality,
                              ),
                          ],

                          // Fullscreen Toggle Button - ALWAYS VISIBLE
                          IconButton(
                            icon: Icon(
                              isFullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                            tooltip: isFullscreen ? 'Exit Fullscreen (F / Esc)' : 'Fullscreen (F)',
                            visualDensity: VisualDensity.compact,
                            onPressed: onToggleFullscreen,
                          ),
                        ],
                      );
                    },
                  ),
                    ],
                  ),
                ),
              ),
            ),
            ],
          ),
        ),
      ),
    );
  }
}
