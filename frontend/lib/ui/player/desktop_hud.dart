import '../components/app_toast.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' show FontFeature, ImageFilter, lerpDouble;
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
  /// Snaps desktop volume slider output within +/-3% of 100% cleanly to 1.0
  /// without trapping drags below 100%.
  static double snapDesktopVolume(double raw) {
    final clamped = raw.clamp(0.0, 2.5);
    if ((clamped - 1.0).abs() <= 0.03) return 1.0;
    return (clamped * 100).round() / 100.0;
  }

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
  final int unreadChatCount;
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
  final List<SkipSegment> skipSegments;
  final SkipSegment? activeSkipSegment;
  final VoidCallback? onSkipActiveSegment;
  final List<MediaChapter> chapters;
  final ValueChanged<MediaChapter>? onSelectChapter;
  final VoidCallback? onScrubStart;
  final VoidCallback? onScrubEnd;
  final VoidCallback? onLongPressSpeedStart;
  final VoidCallback? onLongPressSpeedEnd;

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
    this.unreadChatCount = 0,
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
    this.skipSegments = const [],
    this.activeSkipSegment,
    this.onSkipActiveSegment,
    this.chapters = const [],
    this.onSelectChapter,
    this.onScrubStart,
    this.onScrubEnd,
    this.onLongPressSpeedStart,
    this.onLongPressSpeedEnd,
  });

  @override
  State<DesktopHUD> createState() => _DesktopHUDState();
}

class _DesktopHUDState extends State<DesktopHUD> with TickerProviderStateMixin {
  final GlobalKey _hudStackKey = GlobalKey();
  final GlobalKey _seekSlotKey = GlobalKey();
  late final AnimationController _hudMorphController;
  late final Animation<double> _hudMorphCurve;
  late final AnimationController _scrubHintBounceController;
  Rect? _measuredSeekSlot;
  Size? _measuredHudSize;

  double? _dragPercent;
  bool _isFineScrubbing = false;
  double _fineAnchorPercent = 0.0;
  double _fineAnchorDragDx = 0.0;
  double _fineHalfWindowSec = 90.0;
  double _lastDragLocalDx = 0.0;
  double _dragStartLocalDy = 0.0;
  Timer? _fineHoldTimer;
  String? _seekIndicatorText;
  bool _showSeekIndicator = false;
  bool _seekIsLeft = false;
  int _seekStepSeconds = 10;
  Timer? _seekHideTimer;
  bool _isRightVolumeDrag = false;
  bool _isPinchZoom = false;
  bool _isZoomPan = false;
  bool _showRemainingTime = false;

  @override
  void initState() {
    super.initState();
    _hudMorphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 260),
      value: widget.isVisible ? 1.0 : 0.0,
    );
    _hudMorphCurve = CurvedAnimation(
      parent: _hudMorphController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    _scrubHintBounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _scheduleMeasureSeekSlot();
  }

  @override
  void didUpdateWidget(covariant DesktopHUD oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isVisible != oldWidget.isVisible) {
      if (widget.isVisible) {
        _hudMorphController.forward();
      } else {
        _hudMorphController.reverse();
      }
      _scheduleMeasureSeekSlot();
    } else if (widget.isFullscreen != oldWidget.isFullscreen ||
        widget.duration != oldWidget.duration ||
        widget.chapters.length != oldWidget.chapters.length) {
      _scheduleMeasureSeekSlot();
    }
  }

  void _scheduleMeasureSeekSlot() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final hudRo = _hudStackKey.currentContext?.findRenderObject();
      final slotRo = _seekSlotKey.currentContext?.findRenderObject();
      if (hudRo is RenderBox &&
          slotRo is RenderBox &&
          hudRo.hasSize &&
          slotRo.hasSize &&
          hudRo.size.width > 0 &&
          slotRo.size.height > 0 &&
          slotRo.size.width > 0) {
        final topLeft = slotRo.localToGlobal(Offset.zero, ancestor: hudRo);
        final rect = topLeft & slotRo.size;
        if (_measuredSeekSlot != rect || _measuredHudSize != hudRo.size) {
          setState(() {
            _measuredSeekSlot = rect;
            _measuredHudSize = hudRo.size;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _fineHoldTimer?.cancel();
    _scrubHintBounceController.dispose();
    _hudMorphController.dispose();
    _seekHideTimer?.cancel();
    super.dispose();
  }

  double _computeFineHalfWindowSec(double durSec) {
    if (durSec <= 0) return 60.0;
    return (durSec * 0.10).clamp(45.0, 180.0);
  }

  String _formatFineWindowLabel(double halfWindowSec) {
    final total = (halfWindowSec * 2).round();
    if (total >= 120) {
      final mins = (total / 60).round();
      return '${mins}m zoom';
    }
    return '${total}s zoom';
  }

  void _enterFineScrub(double currentDx, double durSec) {
    if (_isFineScrubbing || durSec <= 0) return;
    _fineHoldTimer?.cancel();
    HapticFeedback.selectionClick();
    setState(() {
      _isFineScrubbing = true;
      _fineAnchorPercent = _dragPercent ?? 0.0;
      _fineAnchorDragDx = currentDx;
      _fineHalfWindowSec = _computeFineHalfWindowSec(durSec);
    });
  }

  void _exitFineScrub() {
    if (!_isFineScrubbing) return;
    HapticFeedback.selectionClick();
    setState(() {
      _isFineScrubbing = false;
    });
  }

  void _armFineHoldTimer(double dx, double durSec) {
    _fineHoldTimer?.cancel();
    if (_isFineScrubbing || durSec <= 0) return;
    _fineHoldTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted && _dragPercent != null && !_isFineScrubbing) {
        _enterFineScrub(dx, durSec);
      }
    });
  }

  void _finishScrub({required bool commitSeek}) {
    _fineHoldTimer?.cancel();
    _scrubHintBounceController.stop();
    final p = _dragPercent;
    if (commitSeek && p != null && widget.duration.inMilliseconds > 0) {
      widget.onSeek(
        Duration(milliseconds: (p * widget.duration.inMilliseconds).round()),
      );
    }
    if (mounted) {
      setState(() {
        _dragPercent = null;
        _isFineScrubbing = false;
      });
    }
    widget.onScrubEnd?.call();
  }

  void _triggerSeekFeedback(
    String text, {
    required bool isLeft,
    required int stepSeconds,
  }) {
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

  Widget _buildHudChatButton({
    required bool isChatOpen,
    required int unreadCount,
    required VoidCallback onPressed,
  }) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          icon: Icon(
            isChatOpen
                ? Icons.chat_bubble_rounded
                : Icons.chat_bubble_outline_rounded,
            color: isChatOpen ? AppColors.accentBright : Colors.white,
            size: 20,
          ),
          tooltip: isChatOpen ? 'Close Chat' : 'Open Chat',
          visualDensity: VisualDensity.compact,
          onPressed: onPressed,
        ),
        if (!isChatOpen && unreadCount > 0)
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
              decoration: BoxDecoration(
                color: AppColors.accentBright,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.black, width: 1),
              ),
              alignment: Alignment.center,
              child: Text(
                unreadCount > 9 ? '9+' : '$unreadCount',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
      ],
    );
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

  MediaChapter? _currentChapterAt(Duration pos) {
    if (widget.chapters.isEmpty) return null;
    final sec = pos.inMilliseconds / 1000.0;
    for (final ch in widget.chapters) {
      if (ch.containsPosition(sec)) return ch;
    }
    return widget.chapters.first;
  }

  void _showChaptersSheet(BuildContext context) {
    if (widget.chapters.isEmpty) return;
    final currentCh = _currentChapterAt(widget.position);
    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      builder: (ctx) {
        final palette = AppColors.of(ctx);
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.56,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  'Chapters (${widget.chapters.length})',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: widget.chapters.length,
                  itemBuilder: (itemCtx, idx) {
                    final ch = widget.chapters[idx];
                    final isCurrent = currentCh == ch;
                    final stamp = _formatDuration(
                      Duration(milliseconds: (ch.startSeconds * 1000).round()),
                    );
                    return ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      tileColor: isCurrent
                          ? AppColors.accent.withValues(alpha: 0.20)
                          : Colors.transparent,
                      leading: Text(
                        stamp,
                        style: TextStyle(
                          color: isCurrent
                              ? AppColors.accentBright
                              : palette.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      title: Text(
                        ch.title.isNotEmpty ? ch.title : 'Chapter ${idx + 1}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: isCurrent ? Colors.white : palette.textPrimary,
                          fontWeight: isCurrent
                              ? FontWeight.bold
                              : FontWeight.w500,
                          fontSize: 13.5,
                        ),
                      ),
                      trailing: isCurrent
                          ? const Icon(
                              Icons.play_arrow_rounded,
                              color: AppColors.accentBright,
                              size: 18,
                            )
                          : null,
                      onTap: () {
                        Navigator.pop(ctx);
                        if (widget.onSelectChapter != null) {
                          widget.onSelectChapter!(ch);
                        } else {
                          widget.onSeek(
                            Duration(
                              milliseconds: (ch.startSeconds * 1000).round(),
                            ),
                          );
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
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
              if (widget.streamResult != null &&
                  widget.streamResult!.sources.isNotEmpty)
                ListTile(
                  leading: const Icon(
                    Icons.tune_rounded,
                    color: AppColors.accentBright,
                  ),
                  title: Text(
                    'Video Quality',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    widget.currentQuality,
                    style: TextStyle(
                      color: palette.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    color: palette.iconMuted,
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showQualitySubSheet(context);
                  },
                ),

              // Audio Dub tile
              ListTile(
                leading: const Icon(
                  Icons.audiotrack_rounded,
                  color: AppColors.accentBright,
                ),
                title: Text(
                  'Audio Dub / Language',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  widget.currentAudioTrack,
                  style: TextStyle(color: palette.textSecondary, fontSize: 12),
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: palette.iconMuted,
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showAudioSubSheet(context);
                },
              ),

              // Subtitles tile
              ListTile(
                leading: const Icon(
                  Icons.subtitles_rounded,
                  color: AppColors.accentBright,
                ),
                title: Text(
                  'Subtitles / Captions',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  widget.currentSubtitle,
                  style: TextStyle(color: palette.textSecondary, fontSize: 12),
                ),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: palette.iconMuted,
                ),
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
    if (widget.streamResult == null || widget.streamResult!.sources.isEmpty)
      return;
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
              child: Text(
                'Select Quality',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ...widget.streamResult!.sources.map((src) {
              final isSelected =
                  src.quality == widget.currentQuality ||
                  (widget.currentQuality == 'Auto' &&
                      src == widget.streamResult!.sources.first);
              return ListTile(
                leading: Icon(
                  isSelected
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  color: isSelected
                      ? AppColors.accentBright
                      : palette.iconMuted,
                ),
                title: Text(
                  src.quality,
                  style: TextStyle(
                    color: isSelected
                        ? AppColors.accentBright
                        : palette.textPrimary,
                    fontWeight: isSelected
                        ? FontWeight.bold
                        : FontWeight.normal,
                  ),
                ),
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
                child: Text(
                  'Select Audio Track',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ...tracks.map((track) {
                final isSelected =
                    track == widget.currentAudioTrack ||
                    (widget.currentAudioTrack == 'Default' &&
                        track.contains('1'));
                return ListTile(
                  leading: Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    color: isSelected
                        ? AppColors.accentBright
                        : palette.iconMuted,
                  ),
                  title: Text(
                    track,
                    style: TextStyle(
                      color: isSelected
                          ? AppColors.accentBright
                          : palette.textPrimary,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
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
                child: Text(
                  'Select Subtitles',
                  style: TextStyle(
                    color: palette.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ...subs.map((s) {
                final isSelected =
                    s == widget.currentSubtitle ||
                    (widget.currentSubtitle == 'Off' && s == 'Off');
                return ListTile(
                  leading: Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.circle_outlined,
                    color: isSelected
                        ? AppColors.accentBright
                        : palette.iconMuted,
                  ),
                  title: Text(
                    s,
                    style: TextStyle(
                      color: isSelected
                          ? AppColors.accentBright
                          : palette.textPrimary,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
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
    final totalMs = duration.inMilliseconds;
    final double playedRatio =
        _dragPercent ??
        (totalMs > 0
            ? (position.inMilliseconds / totalMs).clamp(0.0, 1.0)
            : 0.0);
    final double rawBufRatio = totalMs > 0
        ? (widget.buffered.inMilliseconds / totalMs).clamp(0.0, 1.0)
        : 0.0;
    final double bufferedRatio = rawBufRatio > playedRatio
        ? rawBufRatio
        : playedRatio;
    final activeChapter = _currentChapterAt(position);

    return LayoutBuilder(
      builder: (ctx, hudConstraints) {
        final double hudW = hudConstraints.maxWidth > 0
            ? hudConstraints.maxWidth
            : MediaQuery.of(ctx).size.width;
        final double hudH = hudConstraints.maxHeight > 0
            ? hudConstraints.maxHeight
            : 240.0;
        if (_measuredHudSize != Size(hudW, hudH)) {
          _scheduleMeasureSeekSlot();
        }
        final pad = MediaQuery.of(ctx).padding;
        final double fallbackSafeLeft = (isMobile || isFullscreen)
            ? pad.left
            : 0.0;
        final double fallbackSafeRight = (isMobile || isFullscreen)
            ? pad.right
            : 0.0;
        final double fallbackSafeBottom = (isMobile || isFullscreen)
            ? pad.bottom
            : 0.0;
        final double fallbackLeft = fallbackSafeLeft + (isMobile ? 54.0 : 72.0);
        final double fallbackRight =
            fallbackSafeRight + (isMobile ? 54.0 : 72.0);
        final double fallbackTargetW = (hudW - fallbackLeft - fallbackRight)
            .clamp(60.0, hudW);
        final double fallbackBottom =
            fallbackSafeBottom + (isMobile ? 42.0 : 48.0);

        final bool hasMeasured =
            _measuredSeekSlot != null &&
            _measuredHudSize != null &&
            (_measuredHudSize!.width - hudW).abs() < 4.0 &&
            (_measuredHudSize!.height - hudH).abs() < 4.0;
        final double targetLeft = hasMeasured
            ? _measuredSeekSlot!.left
            : fallbackLeft;
        final double targetW = hasMeasured
            ? _measuredSeekSlot!.width
            : fallbackTargetW;
        final double targetBottom = hasMeasured
            ? (hudH - _measuredSeekSlot!.bottom).clamp(0.0, hudH)
            : fallbackBottom;
        final double targetH = hasMeasured ? _measuredSeekSlot!.height : 28.0;

        return Stack(
          key: _hudStackKey,
          fit: StackFit.expand,
          children: [
            AnimatedOpacity(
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
                            final width = constraints.maxWidth > 0
                                ? constraints.maxWidth
                                : 360.0;
                            final height = constraints.maxHeight > 0
                                ? constraints.maxHeight
                                : 260.0;
                            final bool hasVolumeSwipe =
                                widget.onVolumeSwipeUpdate != null;
                            final bool hasZoom = widget.onZoomUpdate != null;
                            final bool hasScaleOrDrag =
                                hasVolumeSwipe || hasZoom || widget.isZoomed;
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
                                  seekSecs = Provider.of<SettingsService>(
                                    context,
                                    listen: false,
                                  ).seekDurationSeconds;
                                } catch (_) {}
                                final seekDur = Duration(seconds: seekSecs);
                                if (isLeft) {
                                  final newPos = position - seekDur;
                                  onSeek(
                                    newPos < Duration.zero
                                        ? Duration.zero
                                        : newPos,
                                  );
                                  _triggerSeekFeedback(
                                    '-${seekSecs}s',
                                    isLeft: true,
                                    stepSeconds: seekSecs,
                                  );
                                } else {
                                  final newPos = position + seekDur;
                                  onSeek(newPos > duration ? duration : newPos);
                                  _triggerSeekFeedback(
                                    '+${seekSecs}s',
                                    isLeft: false,
                                    stepSeconds: seekSecs,
                                  );
                                }
                              },
                              onLongPressStart:
                                  widget.onLongPressSpeedStart != null
                                  ? (_) => widget.onLongPressSpeedStart!()
                                  : null,
                              onLongPressEnd: widget.onLongPressSpeedEnd != null
                                  ? (_) => widget.onLongPressSpeedEnd!()
                                  : null,
                              onLongPressUp: widget.onLongPressSpeedEnd != null
                                  ? () => widget.onLongPressSpeedEnd!()
                                  : null,
                              onLongPressCancel:
                                  widget.onLongPressSpeedEnd != null
                                  ? () => widget.onLongPressSpeedEnd!()
                                  : null,
                              onScaleStart: hasScaleOrDrag
                                  ? (details) {
                                      _isPinchZoom = false;
                                      _isZoomPan = false;
                                      _isRightVolumeDrag = false;
                                      if (hasZoom &&
                                          details.pointerCount >= 2) {
                                        _isPinchZoom = true;
                                        widget.onZoomStart?.call();
                                      } else if (widget.isZoomed &&
                                          widget.onZoomPanUpdate != null) {
                                        _isZoomPan = true;
                                      } else if (hasVolumeSwipe &&
                                          details.localFocalPoint.dx >=
                                              width * 0.72) {
                                        _isRightVolumeDrag = true;
                                        widget.onVolumeSwipeStart?.call();
                                      }
                                    }
                                  : null,
                              onScaleUpdate: hasScaleOrDrag
                                  ? (details) {
                                      if (hasZoom &&
                                          details.pointerCount >= 2) {
                                        if (_isRightVolumeDrag) {
                                          _isRightVolumeDrag = false;
                                          widget.onVolumeSwipeEnd?.call();
                                        }
                                        _isZoomPan = false;
                                        if (!_isPinchZoom) {
                                          _isPinchZoom = true;
                                          widget.onZoomStart?.call();
                                        }
                                        widget.onZoomUpdate?.call(
                                          details.scale,
                                        );
                                        return;
                                      }
                                      if (_isPinchZoom) return;
                                      if (_isZoomPan) {
                                        widget.onZoomPanUpdate?.call(
                                          details.focalPointDelta,
                                        );
                                        return;
                                      }
                                      if (_isRightVolumeDrag) {
                                        widget.onVolumeSwipeUpdate?.call(
                                          -details.focalPointDelta.dy /
                                              (height * 0.65),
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
                              alignment: _seekIsLeft
                                  ? const Alignment(-0.64, 0.0)
                                  : const Alignment(0.64, 0.0),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 18,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  borderRadius: BorderRadius.circular(24),
                                  border: Border.all(
                                    color: AppColors.surfaceBorder,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppColors.accent.withValues(
                                        alpha: 0.2,
                                      ),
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
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.15),
                                  ),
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
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.2,
                                        ),
                                      ),
                                    ),
                                    child: Icon(
                                      isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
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
                                  icon: const Icon(
                                    Icons.arrow_back_ios_new_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                  onPressed: onBack,
                                  tooltip: 'Back',
                                  visualDensity: VisualDensity.compact,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                            color: Colors.white.withOpacity(
                                              0.7,
                                            ),
                                            fontSize: isMobile ? 11 : 12,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                      if (widget.isOffline) ...[
                                        const SizedBox(height: 3),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.greenAccent
                                                .withValues(alpha: 0.16),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            border: Border.all(
                                              color: Colors.greenAccent
                                                  .withValues(alpha: 0.45),
                                            ),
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

                                if (isMobilePlatform &&
                                    widget.onOpenVolumeHud != null) ...[
                                  GestureDetector(
                                    onLongPress: onToggleMute,
                                    child: IconButton(
                                      icon: Icon(
                                        isMuted || volume <= 0.01
                                            ? Icons.volume_off_rounded
                                            : (volume < 0.45
                                                  ? Icons.volume_down_rounded
                                                  : Icons.volume_up_rounded),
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
                                          Clipboard.setData(
                                            ClipboardData(text: roomCode!),
                                          );
                                          AppToast.show(
                                            context,
                                            'Room code copied: $roomCode',
                                            type: ToastType.success,
                                            duration: const Duration(
                                              seconds: 2,
                                            ),
                                          );
                                        }
                                      },
                                      borderRadius: BorderRadius.circular(16),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceElevated
                                              .withOpacity(0.9),
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          border: Border.all(
                                            color: AppColors.surfaceBorder,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.people_alt_rounded,
                                              color: AppColors.accent,
                                              size: 14,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              '$participantCount',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            if (roomCode != null) ...[
                                              const SizedBox(width: 4),
                                              Text(
                                                '• $roomCode',
                                                style: const TextStyle(
                                                  color: AppColors.accentBright,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                    ),
                                  ] else ...[
                                    // Desktop full room badge
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.surfaceElevated
                                            .withOpacity(0.85),
                                        borderRadius: BorderRadius.circular(20),
                                        border: Border.all(
                                          color: AppColors.surfaceBorder,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.people_alt_rounded,
                                            color: AppColors.accent,
                                            size: 16,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            '$participantCount online',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          if (roomCode != null) ...[
                                            const SizedBox(width: 8),
                                            InkWell(
                                              onTap: () {
                                                Clipboard.setData(
                                                  ClipboardData(
                                                    text: roomCode!,
                                                  ),
                                                );
                                                AppToast.show(
                                                  context,
                                                  'Room code copied: $roomCode',
                                                  type: ToastType.success,
                                                  duration: const Duration(
                                                    seconds: 2,
                                                  ),
                                                );
                                              },
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: AppColors.accent
                                                      .withOpacity(0.32),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Text(
                                                      'ROOM: $roomCode',
                                                      style: const TextStyle(
                                                        color: AppColors
                                                            .accentBright,
                                                        fontSize: 12,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        letterSpacing: 1,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    const Icon(
                                                      Icons.copy_rounded,
                                                      color: AppColors
                                                          .accentBright,
                                                      size: 12,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            if (onTogglePartySync != null) ...[
                                              const SizedBox(width: 6),
                                              InkWell(
                                                onTap: onTogglePartySync,
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                child: Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: isPartySynced
                                                        ? Colors.green
                                                              .withValues(
                                                                alpha: 0.2,
                                                              )
                                                        : Colors.orange
                                                              .withValues(
                                                                alpha: 0.2,
                                                              ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          4,
                                                        ),
                                                    border: Border.all(
                                                      color: isPartySynced
                                                          ? Colors.greenAccent
                                                          : Colors.orangeAccent,
                                                      width: 0.8,
                                                    ),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        isPartySynced
                                                            ? Icons.sync_rounded
                                                            : Icons
                                                                  .sync_disabled_rounded,
                                                        color: isPartySynced
                                                            ? Colors.greenAccent
                                                            : Colors
                                                                  .orangeAccent,
                                                        size: 13,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        isPartySynced
                                                            ? 'SYNCED'
                                                            : 'ALONE',
                                                        style: TextStyle(
                                                          color: isPartySynced
                                                              ? Colors
                                                                    .greenAccent
                                                              : Colors
                                                                    .orangeAccent,
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.bold,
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
                                  // Chat Button with unread badge
                                  _buildHudChatButton(
                                    isChatOpen: isChatOpen,
                                    unreadCount: widget.unreadChatCount,
                                    onPressed: onToggleChat,
                                  ),
                                ] else if (isFullscreen) ...[
                                  // Solo Mode: Always keep Chat accessible + Party button
                                  _buildHudChatButton(
                                    isChatOpen: isChatOpen,
                                    unreadCount: widget.unreadChatCount,
                                    onPressed: onToggleChat,
                                  ),
                                  const SizedBox(width: 4),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.accent
                                          .withOpacity(0.30),
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      side: const BorderSide(
                                        color: AppColors.accentMid,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(16),
                                      ),
                                      padding: EdgeInsets.symmetric(
                                        horizontal: isMobile ? 10 : 14,
                                        vertical: 6,
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.group_add_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      isMobile ? 'Party' : 'Watch Party',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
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
                                // Interactive Seek Bar Slot (visual bar + animated thumb rendered in persistent morph layer)
                                Row(
                                  children: [
                                    Builder(
                                      builder: (_) {
                                        final displayedPos =
                                            _dragPercent != null &&
                                                duration.inMilliseconds > 0
                                            ? Duration(
                                                milliseconds:
                                                    (_dragPercent! *
                                                            duration
                                                                .inMilliseconds)
                                                        .toInt(),
                                              )
                                            : position;
                                        final hasValidDuration =
                                            duration.inMilliseconds > 0;
                                        final remaining = hasValidDuration
                                            ? (duration > displayedPos
                                                  ? duration - displayedPos
                                                  : Duration.zero)
                                            : Duration.zero;
                                        final leftTimeLabel =
                                            _showRemainingTime &&
                                                hasValidDuration
                                            ? '-${_formatDuration(remaining)}'
                                            : _formatDuration(displayedPos);
                                        return MouseRegion(
                                          cursor: hasValidDuration
                                              ? SystemMouseCursors.click
                                              : SystemMouseCursors.basic,
                                          child: GestureDetector(
                                            key: const Key(
                                              'player_left_time_toggle',
                                            ),
                                            behavior: HitTestBehavior.opaque,
                                            onTap: hasValidDuration
                                                ? () => setState(
                                                    () => _showRemainingTime =
                                                        !_showRemainingTime,
                                                  )
                                                : null,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 2,
                                                    vertical: 4,
                                                  ),
                                              child: Text(
                                                leftTimeLabel,
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: isMobile
                                                      ? 10.5
                                                      : 12,
                                                  fontWeight: FontWeight.bold,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: LayoutBuilder(
                                        key: _seekSlotKey,
                                        builder: (slotCtx, slotConstraints) {
                                          final slotW =
                                              slotConstraints.maxWidth > 0
                                              ? slotConstraints.maxWidth
                                              : 1.0;
                                          final double durSec =
                                              duration.inMilliseconds / 1000.0;
                                          double ratioForDx(double dx) =>
                                              (dx / slotW).clamp(0.0, 1.0);
                                          return MouseRegion(
                                            cursor: SystemMouseCursors.click,
                                            child: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTapUp: (details) {
                                                if (duration.inMilliseconds <=
                                                    0) {
                                                  return;
                                                }
                                                final pct = ratioForDx(
                                                  details.localPosition.dx,
                                                );
                                                onSeek(
                                                  Duration(
                                                    milliseconds:
                                                        (pct *
                                                                duration
                                                                    .inMilliseconds)
                                                            .round(),
                                                  ),
                                                );
                                              },
                                              onHorizontalDragStart: (details) {
                                                if (duration.inMilliseconds <=
                                                    0) {
                                                  return;
                                                }
                                                final dx =
                                                    details.localPosition.dx;
                                                _lastDragLocalDx = dx;
                                                _dragStartLocalDy =
                                                    details.localPosition.dy;
                                                widget.onScrubStart?.call();
                                                _scrubHintBounceController
                                                    .repeat(reverse: true);
                                                setState(() {
                                                  _isFineScrubbing = false;
                                                  _dragPercent = ratioForDx(dx);
                                                });
                                                _armFineHoldTimer(dx, durSec);
                                              },
                                              onHorizontalDragUpdate: (details) {
                                                if (duration.inMilliseconds <=
                                                    0) {
                                                  return;
                                                }
                                                final dx =
                                                    details.localPosition.dx;
                                                final dy =
                                                    details.localPosition.dy -
                                                    _dragStartLocalDy;

                                                if (!_isFineScrubbing &&
                                                    dy <= -32.0) {
                                                  _enterFineScrub(dx, durSec);
                                                } else if (_isFineScrubbing &&
                                                    dy >= 18.0) {
                                                  _exitFineScrub();
                                                }

                                                if (_isFineScrubbing &&
                                                    durSec > 0) {
                                                  final anchorSec =
                                                      _fineAnchorPercent *
                                                      durSec;
                                                  final winStart =
                                                      (anchorSec -
                                                              _fineHalfWindowSec)
                                                          .clamp(0.0, durSec);
                                                  final winEnd =
                                                      (anchorSec +
                                                              _fineHalfWindowSec)
                                                          .clamp(
                                                            winStart + 1.0,
                                                            durSec,
                                                          );
                                                  final relDx =
                                                      ((dx - _fineAnchorDragDx) /
                                                              slotW)
                                                          .clamp(-1.0, 1.0);
                                                  final nextSec =
                                                      (anchorSec +
                                                              relDx *
                                                                  _fineHalfWindowSec *
                                                                  2.0)
                                                          .clamp(
                                                            winStart,
                                                            winEnd,
                                                          );
                                                  setState(() {
                                                    _dragPercent =
                                                        (nextSec / durSec)
                                                            .clamp(0.0, 1.0);
                                                  });
                                                } else {
                                                  if ((dx - _lastDragLocalDx)
                                                          .abs() >
                                                      14.0) {
                                                    _lastDragLocalDx = dx;
                                                    _armFineHoldTimer(
                                                      dx,
                                                      durSec,
                                                    );
                                                  }
                                                  setState(
                                                    () => _dragPercent =
                                                        ratioForDx(dx),
                                                  );
                                                }
                                              },
                                              onHorizontalDragEnd: (_) =>
                                                  _finishScrub(
                                                    commitSeek: true,
                                                  ),
                                              onHorizontalDragCancel: () =>
                                                  _finishScrub(
                                                    commitSeek: false,
                                                  ),
                                              child: const SizedBox(height: 28),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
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
                                    final showVolSlider =
                                        !isMobilePlatform && availW > 380;
                                    final volSliderWidth = availW > 680
                                        ? 104.0
                                        : 72.0;
                                    final showIndividualMenus =
                                        !isMobilePlatform && availW > 560;

                                    return Row(
                                      children: [
                                        // Play/Pause
                                        IconButton(
                                          icon: Icon(
                                            isPlaying
                                                ? Icons.pause_rounded
                                                : Icons.play_arrow_rounded,
                                            color: Colors.white,
                                            size: 26,
                                          ),
                                          visualDensity: VisualDensity.compact,
                                          onPressed: onPlayPause,
                                        ),

                                        // Rewind 5s
                                        IconButton(
                                          icon: const Icon(
                                            Icons.replay_5_rounded,
                                            color: Colors.white70,
                                            size: 20,
                                          ),
                                          tooltip: 'Rewind 5s',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () {
                                            final target =
                                                position -
                                                const Duration(seconds: 5);
                                            onSeek(
                                              target < Duration.zero
                                                  ? Duration.zero
                                                  : target,
                                            );
                                          },
                                        ),

                                        // Fast Forward 5s
                                        IconButton(
                                          icon: const Icon(
                                            Icons.forward_5_rounded,
                                            color: Colors.white70,
                                            size: 20,
                                          ),
                                          tooltip: 'Fast Forward 5s',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () {
                                            final target =
                                                position +
                                                const Duration(seconds: 5);
                                            onSeek(
                                              target > duration
                                                  ? duration
                                                  : target,
                                            );
                                          },
                                        ),

                                        // Desktop volume control beside seek buttons (unified 0%..250% with 100% magnetic snap & danger color)
                                        if (!isMobilePlatform) ...[
                                          Builder(
                                            builder: (_) {
                                              final double rawVol = isMuted
                                                  ? 0.0
                                                  : volume.clamp(0.0, 2.5);
                                              final int pct = (rawVol * 100)
                                                  .round();
                                              final Color volColor =
                                                  rawVol > 1.50
                                                  ? const Color(0xFFFF3B30)
                                                  : (rawVol > 1.005
                                                        ? const Color(
                                                            0xFFFFB020,
                                                          )
                                                        : AppColors
                                                              .accentBright);
                                              final Color iconColor =
                                                  rawVol > 1.005
                                                  ? volColor
                                                  : Colors.white;
                                              final double sliderW =
                                                  showVolSlider
                                                  ? (availW > 740
                                                        ? 124.0
                                                        : 94.0)
                                                  : 0.0;

                                              return Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  IconButton(
                                                    icon: Icon(
                                                      isMuted || rawVol == 0
                                                          ? Icons
                                                                .volume_off_rounded
                                                          : (rawVol < 0.45
                                                                ? Icons
                                                                      .volume_down_rounded
                                                                : Icons
                                                                      .volume_up_rounded),
                                                      color: iconColor,
                                                      size: 20,
                                                    ),
                                                    tooltip: isMuted
                                                        ? 'Unmute'
                                                        : 'Mute ($pct%)',
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    onPressed: onToggleMute,
                                                  ),
                                                  if (showVolSlider) ...[
                                                    SizedBox(
                                                      width: sliderW,
                                                      height: 28,
                                                      child: Stack(
                                                        alignment:
                                                            Alignment.center,
                                                        children: [
                                                          // Subtle 100% snap marker notch along track
                                                          Positioned(
                                                            left:
                                                                ((sliderW -
                                                                        18) *
                                                                    (1.0 /
                                                                        2.5)) +
                                                                9,
                                                            child: IgnorePointer(
                                                              child: Container(
                                                                width: 2,
                                                                height: 10,
                                                                decoration: BoxDecoration(
                                                                  color: Colors
                                                                      .white
                                                                      .withValues(
                                                                        alpha:
                                                                            0.6,
                                                                      ),
                                                                  borderRadius:
                                                                      BorderRadius.circular(
                                                                        1,
                                                                      ),
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                          SliderTheme(
                                                            data: SliderThemeData(
                                                              trackHeight: 3.5,
                                                              thumbShape:
                                                                  const RoundSliderThumbShape(
                                                                    enabledThumbRadius:
                                                                        5.5,
                                                                  ),
                                                              overlayShape:
                                                                  const RoundSliderOverlayShape(
                                                                    overlayRadius:
                                                                        10,
                                                                  ),
                                                              activeTrackColor:
                                                                  volColor,
                                                              inactiveTrackColor:
                                                                  Colors.white
                                                                      .withValues(
                                                                        alpha:
                                                                            0.24,
                                                                      ),
                                                              thumbColor:
                                                                  rawVol > 1.005
                                                                  ? volColor
                                                                  : Colors
                                                                        .white,
                                                              overlayColor:
                                                                  volColor
                                                                      .withValues(
                                                                        alpha:
                                                                            0.26,
                                                                      ),
                                                              trackShape:
                                                                  const RoundedRectSliderTrackShape(),
                                                            ),
                                                            child: Slider(
                                                              min: 0.0,
                                                              max: 2.5,
                                                              value: rawVol,
                                                              onChanged: (v) {
                                                                onVolumeChange(
                                                                  DesktopHUD.snapDesktopVolume(
                                                                    v,
                                                                  ),
                                                                );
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
                                                          color: rawVol > 1.005
                                                              ? volColor
                                                              : Colors.white
                                                                    .withValues(
                                                                      alpha:
                                                                          0.85,
                                                                    ),
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          fontFeatures: const [
                                                            FontFeature.tabularFigures(),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              );
                                            },
                                          ),
                                        ],

                                        if (widget.chapters.isNotEmpty) ...[
                                          const SizedBox(width: 6),
                                          Tooltip(
                                            message: 'Chapters',
                                            child: InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              onTap: () =>
                                                  _showChaptersSheet(context),
                                              child: Container(
                                                constraints: BoxConstraints(
                                                  maxWidth: availW > 520
                                                      ? 150
                                                      : 40,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 4,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.10),
                                                  borderRadius:
                                                      BorderRadius.circular(14),
                                                  border: Border.all(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.16,
                                                        ),
                                                  ),
                                                ),
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    const Icon(
                                                      Icons.view_list_rounded,
                                                      color: Colors.white70,
                                                      size: 15,
                                                    ),
                                                    if (availW > 520) ...[
                                                      const SizedBox(width: 5),
                                                      Flexible(
                                                        child: Text(
                                                          activeChapter
                                                                      ?.title
                                                                      .isNotEmpty ==
                                                                  true
                                                              ? activeChapter!
                                                                    .title
                                                              : '${widget.chapters.length} Chapters',
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              const TextStyle(
                                                                color: Colors
                                                                    .white,
                                                                fontSize: 11.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],

                                        const Spacer(),

                                        // Seasons & Episodes Button (fullscreen series)
                                        if (isFullscreen &&
                                            hasEpisodes &&
                                            onToggleEpisodes != null)
                                          IconButton(
                                            icon: Icon(
                                              Icons.video_library_rounded,
                                              color: isEpisodesOpen
                                                  ? AppColors.accent
                                                  : Colors.white,
                                              size: 20,
                                            ),
                                            tooltip: isEpisodesOpen
                                                ? 'Close Episodes'
                                                : 'Seasons & Episodes',
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: onToggleEpisodes,
                                          ),

                                        // Quick Settings Button (Mobile or constrained width)
                                        if (!showIndividualMenus ||
                                            widget.onOpenPlayerSettings !=
                                                null) ...[
                                          if (widget.onOpenPlayerSettings !=
                                              null) ...[
                                            IconButton(
                                              icon: const Icon(
                                                Icons.subtitles_rounded,
                                                color: Colors.white,
                                                size: 20,
                                              ),
                                              tooltip: 'Subtitles & Captions',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () =>
                                                  widget.onOpenPlayerSettings!(
                                                    PlayerSettingsTab.subs,
                                                  ),
                                            ),
                                            IconButton(
                                              icon: const Icon(
                                                Icons.dns_rounded,
                                                color: Colors.white,
                                                size: 20,
                                              ),
                                              tooltip: 'Servers & Audio Dubs',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () =>
                                                  widget.onOpenPlayerSettings!(
                                                    PlayerSettingsTab.servers,
                                                  ),
                                            ),
                                            if (widget.onTogglePinOnTop != null)
                                              IconButton(
                                                icon: Icon(
                                                  widget.isPinnedOnTop
                                                      ? Icons.push_pin_rounded
                                                      : Icons
                                                            .picture_in_picture_alt_rounded,
                                                  color: widget.isPinnedOnTop
                                                      ? AppColors.accent
                                                      : Colors.white,
                                                  size: 20,
                                                ),
                                                tooltip: widget.isPinnedOnTop
                                                    ? 'Restore Window'
                                                    : 'Detach & Pin on Top',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed:
                                                    widget.onTogglePinOnTop,
                                              ),
                                            if (widget.onCastPressed != null)
                                              IconButton(
                                                icon: const Icon(
                                                  Icons.cast_rounded,
                                                  color: Colors.white,
                                                  size: 20,
                                                ),
                                                tooltip: 'Cast to TV',
                                                visualDensity:
                                                    VisualDensity.compact,
                                                onPressed: widget.onCastPressed,
                                              ),
                                            IconButton(
                                              icon: const Icon(
                                                Icons.tune_rounded,
                                                color: Colors.white,
                                                size: 20,
                                              ),
                                              tooltip: 'Player Settings',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () =>
                                                  widget.onOpenPlayerSettings!(
                                                    PlayerSettingsTab.quality,
                                                  ),
                                            ),
                                          ] else
                                            IconButton(
                                              icon: const Icon(
                                                Icons.tune_rounded,
                                                color: Colors.white,
                                                size: 21,
                                              ),
                                              tooltip:
                                                  'Quality & Audio Settings',
                                              visualDensity:
                                                  VisualDensity.compact,
                                              onPressed: () =>
                                                  _showMobileSettingsSheet(
                                                    context,
                                                  ),
                                            ),
                                        ] else ...[
                                          // Desktop: Individual Upward Popup Menus
                                          // Audio Dub / Track Selector
                                          PopupMenuButton<String>(
                                            tooltip: 'Audio Dub / Languages',
                                            icon: const Icon(
                                              Icons.audiotrack_rounded,
                                              color: Colors.white,
                                              size: 20,
                                            ),
                                            color: AppColors.surfaceElevated,
                                            elevation: 8,
                                            position: PopupMenuPosition.over,
                                            offset: const Offset(0, -220),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              side: const BorderSide(
                                                color: AppColors.surfaceBorder,
                                              ),
                                            ),
                                            constraints: const BoxConstraints(
                                              minWidth: 220,
                                              maxWidth: 360,
                                            ),
                                            itemBuilder: (ctx) {
                                              final tracks =
                                                  availableAudioTracks
                                                      .isNotEmpty
                                                  ? availableAudioTracks
                                                  : [
                                                      'Audio 1: English (Stereo)',
                                                      'Audio 2: Multi-Audio',
                                                    ];
                                              return tracks.map((track) {
                                                final isSelected =
                                                    track ==
                                                        widget
                                                            .currentAudioTrack ||
                                                    (widget.currentAudioTrack ==
                                                            'Default' &&
                                                        track.contains('1'));
                                                return PopupMenuItem<String>(
                                                  value: track,
                                                  child: Row(
                                                    children: [
                                                      Icon(
                                                        isSelected
                                                            ? Icons.check
                                                            : Icons
                                                                  .volume_up_outlined,
                                                        size: 16,
                                                        color: isSelected
                                                            ? AppColors.accent
                                                            : Colors.white54,
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Expanded(
                                                        child: Text(
                                                          track,
                                                          style: TextStyle(
                                                            color: isSelected
                                                                ? AppColors
                                                                      .accent
                                                                : Colors.white,
                                                            fontWeight:
                                                                isSelected
                                                                ? FontWeight
                                                                      .bold
                                                                : FontWeight
                                                                      .normal,
                                                            fontSize: 13,
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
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
                                            icon: const Icon(
                                              Icons.subtitles_rounded,
                                              color: Colors.white,
                                              size: 20,
                                            ),
                                            color: AppColors.surfaceElevated,
                                            elevation: 8,
                                            position: PopupMenuPosition.over,
                                            offset: const Offset(0, -220),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              side: const BorderSide(
                                                color: AppColors.surfaceBorder,
                                              ),
                                            ),
                                            constraints: const BoxConstraints(
                                              minWidth: 220,
                                              maxWidth: 360,
                                            ),
                                            itemBuilder: (ctx) {
                                              final subs =
                                                  availableSubtitles.isNotEmpty
                                                  ? availableSubtitles
                                                  : [
                                                      'Off',
                                                      'English [CC]',
                                                      'Spanish',
                                                      'French',
                                                      'German',
                                                    ];
                                              return subs.map((s) {
                                                final isSelected =
                                                    s ==
                                                        widget
                                                            .currentSubtitle ||
                                                    (widget.currentSubtitle ==
                                                            'Off' &&
                                                        s == 'Off');
                                                return PopupMenuItem<String>(
                                                  value: s,
                                                  child: Row(
                                                    children: [
                                                      Icon(
                                                        isSelected
                                                            ? Icons.check
                                                            : Icons
                                                                  .subtitles_outlined,
                                                        size: 16,
                                                        color: isSelected
                                                            ? AppColors.accent
                                                            : Colors.white54,
                                                      ),
                                                      const SizedBox(width: 8),
                                                      Expanded(
                                                        child: Text(
                                                          s,
                                                          style: TextStyle(
                                                            color: isSelected
                                                                ? AppColors
                                                                      .accent
                                                                : Colors.white,
                                                            fontWeight:
                                                                isSelected
                                                                ? FontWeight
                                                                      .bold
                                                                : FontWeight
                                                                      .normal,
                                                            fontSize: 13,
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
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
                                          if ((widget.qualitySources ??
                                                  streamResult?.sources ??
                                                  const <StreamSource>[])
                                              .isNotEmpty)
                                            PopupMenuButton<StreamSource>(
                                              tooltip:
                                                  'Dynamic Sources & Quality',
                                              icon: const Icon(
                                                Icons.tune_rounded,
                                                color: Colors.white,
                                                size: 20,
                                              ),
                                              color: AppColors.surfaceElevated,
                                              elevation: 8,
                                              position: PopupMenuPosition.over,
                                              offset: const Offset(0, -220),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                side: const BorderSide(
                                                  color:
                                                      AppColors.surfaceBorder,
                                                ),
                                              ),
                                              constraints: const BoxConstraints(
                                                minWidth: 240,
                                                maxWidth: 380,
                                              ),
                                              itemBuilder: (ctx) {
                                                final qSources =
                                                    widget.qualitySources ??
                                                    streamResult!.sources;
                                                return qSources.map((src) {
                                                  final isSelected =
                                                      src.quality ==
                                                          widget
                                                              .currentQuality ||
                                                      (qSources.length == 1 &&
                                                          widget
                                                              .currentQuality
                                                              .isNotEmpty);
                                                  return PopupMenuItem<
                                                    StreamSource
                                                  >(
                                                    value: src,
                                                    child: Row(
                                                      children: [
                                                        Icon(
                                                          isSelected
                                                              ? Icons.check
                                                              : Icons
                                                                    .hd_outlined,
                                                          size: 16,
                                                          color: isSelected
                                                              ? AppColors.accent
                                                              : Colors.white54,
                                                        ),
                                                        const SizedBox(
                                                          width: 8,
                                                        ),
                                                        Expanded(
                                                          child: Text(
                                                            src.quality,
                                                            style: TextStyle(
                                                              color: isSelected
                                                                  ? AppColors
                                                                        .accent
                                                                  : Colors
                                                                        .white,
                                                              fontWeight:
                                                                  isSelected
                                                                  ? FontWeight
                                                                        .bold
                                                                  : FontWeight
                                                                        .normal,
                                                              fontSize: 13,
                                                            ),
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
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
                                            isFullscreen
                                                ? Icons.fullscreen_exit_rounded
                                                : Icons.fullscreen_rounded,
                                            color: Colors.white,
                                            size: 24,
                                          ),
                                          tooltip: isFullscreen
                                              ? 'Exit Fullscreen (F / Esc)'
                                              : 'Fullscreen (F)',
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
            ),

            // Persistent Morphing Seekbar Track:
            // When controls hide, smoothly animates down to bottom=0 edge-to-edge with no thumb circle.
            if (duration > Duration.zero || isVisible)
              AnimatedBuilder(
                animation: _hudMorphCurve,
                builder: (context, _) {
                  final double t = _hudMorphCurve.value.clamp(0.0, 1.0);
                  final double curLeft = lerpDouble(0.0, targetLeft, t)!;
                  final double curWidth = lerpDouble(
                    hudW,
                    targetW,
                    t,
                  )!.clamp(1.0, hudW);
                  final double curBottom = lerpDouble(0.0, targetBottom, t)!;
                  final double baseTrackH = _isFineScrubbing ? 6.0 : 4.0;
                  final double curTrackH = lerpDouble(2.5, baseTrackH, t)!;
                  final double curBoxH = lerpDouble(curTrackH, targetH, t)!;
                  final double activeThumbR = _dragPercent != null
                      ? (_isFineScrubbing ? 8.0 : 7.5)
                      : 5.5;
                  final double curThumbR = lerpDouble(0.0, activeThumbR, t)!;
                  final double durSec = duration.inMilliseconds / 1000.0;
                  double displayedRatio = playedRatio;
                  if (_isFineScrubbing && durSec > 0) {
                    final anchorSec = _fineAnchorPercent * durSec;
                    final winStart = (anchorSec - _fineHalfWindowSec).clamp(
                      0.0,
                      durSec,
                    );
                    final winEnd = (anchorSec + _fineHalfWindowSec).clamp(
                      winStart + 1.0,
                      durSec,
                    );
                    final curSec = playedRatio * durSec;
                    displayedRatio = ((curSec - winStart) / (winEnd - winStart))
                        .clamp(0.0, 1.0);
                  }

                  return Positioned(
                    left: curLeft,
                    bottom: curBottom,
                    width: curWidth,
                    height: curBoxH,
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _SeekbarProgressPainter(
                          playedRatio: displayedRatio,
                          bufferedRatio: bufferedRatio,
                          trackHeight: curTrackH,
                          thumbRadius: curThumbR,
                          morphT: t,
                          isDragging: _dragPercent != null,
                          isFineScrubbing: _isFineScrubbing,
                          accentColor: AppColors.accentBright,
                          durationSec: durSec,
                          skipSegments: widget.skipSegments,
                          chapters: widget.chapters,
                        ),
                      ),
                    ),
                  );
                },
              ),

            // Animated Scrub Preview & Precise-Seek Hint Pill (shown while holding/dragging seekbar)
            if (_dragPercent != null && duration.inMilliseconds > 0)
              Positioned(
                left: 16,
                right: 16,
                bottom: targetBottom + targetH + (isMobile ? 16.0 : 20.0),
                child: IgnorePointer(
                  child: Center(
                    child: AnimatedBuilder(
                      animation: _scrubHintBounceController,
                      builder: (context, _) {
                        final bounce =
                            (_scrubHintBounceController.value - 0.5) * 7.0;
                        final previewDur = Duration(
                          milliseconds:
                              (_dragPercent! * duration.inMilliseconds).round(),
                        );
                        final fineLabel = _formatFineWindowLabel(
                          _fineHalfWindowSec,
                        );
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.78),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _isFineScrubbing
                                  ? AppColors.accentBright.withValues(
                                      alpha: 0.90,
                                    )
                                  : Colors.white.withValues(alpha: 0.22),
                              width: _isFineScrubbing ? 1.2 : 0.9,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: _isFineScrubbing
                                    ? AppColors.accent.withValues(alpha: 0.42)
                                    : Colors.black.withValues(alpha: 0.45),
                                blurRadius: 18,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _formatDuration(previewDur),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  if (_isFineScrubbing) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.accent.withValues(
                                          alpha: 0.65,
                                        ),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Text(
                                        'Precise • $fineLabel',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Transform.translate(
                                    offset: Offset(
                                      0,
                                      _isFineScrubbing
                                          ? bounce.abs()
                                          : -bounce.abs(),
                                    ),
                                    child: Icon(
                                      _isFineScrubbing
                                          ? Icons.keyboard_arrow_down_rounded
                                          : Icons.keyboard_arrow_up_rounded,
                                      color: _isFineScrubbing
                                          ? AppColors.accentBright
                                          : Colors.white70,
                                      size: 16,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _isFineScrubbing
                                        ? 'Swipe down for normal seek'
                                        : 'Hold or swipe up for precise seek',
                                    style: TextStyle(
                                      color: _isFineScrubbing
                                          ? AppColors.accentBright
                                          : Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),

            // Floating Skip Intro / Recap / Outro / Credits Pill (interactive even when HUD is hidden)
            if (widget.activeSkipSegment != null &&
                widget.onSkipActiveSegment != null)
              AnimatedBuilder(
                animation: _hudMorphCurve,
                builder: (context, _) {
                  final double t = _hudMorphCurve.value.clamp(0.0, 1.0);
                  final double bottomOffset = lerpDouble(
                    12.0 +
                        ((isMobile || isFullscreen) ? pad.bottom * 0.45 : 0.0),
                    targetBottom + (isMobile ? 52.0 : 58.0),
                    t,
                  )!;
                  final double rightOffset =
                      fallbackSafeRight + (isMobile ? 14.0 : 22.0);
                  final seg = widget.activeSkipSegment!;
                  return Positioned(
                    right: rightOffset,
                    bottom: bottomOffset,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 14.0, sigmaY: 14.0),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              widget.onSkipActiveSegment?.call();
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.68),
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(
                                  color: AppColors.accentBright.withValues(
                                    alpha: 0.72,
                                  ),
                                  width: 1.1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppColors.accent.withValues(
                                      alpha: 0.28,
                                    ),
                                    blurRadius: 16,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    seg.isOutroLike
                                        ? Icons.skip_next_rounded
                                        : Icons.fast_forward_rounded,
                                    color: AppColors.accentBright,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    seg.label,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.2,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

class _SeekbarProgressPainter extends CustomPainter {
  final double playedRatio;
  final double bufferedRatio;
  final double trackHeight;
  final double thumbRadius;
  final double morphT;
  final bool isDragging;
  final bool isFineScrubbing;
  final Color accentColor;
  final double durationSec;
  final List<SkipSegment> skipSegments;
  final List<MediaChapter> chapters;

  const _SeekbarProgressPainter({
    required this.playedRatio,
    required this.bufferedRatio,
    required this.trackHeight,
    required this.thumbRadius,
    required this.morphT,
    required this.isDragging,
    this.isFineScrubbing = false,
    required this.accentColor,
    required this.durationSec,
    required this.skipSegments,
    required this.chapters,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final double trackCenterY = lerpDouble(
      size.height - trackHeight / 2.0,
      size.height / 2.0,
      morphT,
    )!;
    final double top = trackCenterY - trackHeight / 2.0;
    final Radius barRadius = morphT > 0.12
        ? Radius.circular(trackHeight / 2.0)
        : Radius.zero;

    final Rect trackRect = Rect.fromLTWH(0.0, top, size.width, trackHeight);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(trackRect, barRadius));

    // Base inactive track
    canvas.drawRect(
      trackRect,
      Paint()
        ..color = Colors.white.withValues(
          alpha: lerpDouble(0.18, 0.22, morphT)!,
        ),
    );

    // Buffered bar (hidden during zoomed fine scrub to avoid misleading scale)
    if (!isFineScrubbing) {
      final double bufW = (size.width * bufferedRatio.clamp(0.0, 1.0));
      if (bufW > 0) {
        canvas.drawRect(
          Rect.fromLTWH(0.0, top, bufW, trackHeight),
          Paint()
            ..color = Colors.white.withValues(
              alpha: lerpDouble(0.30, 0.38, morphT)!,
            ),
        );
      }
    }

    // Subtle intro/outro chapter span highlights when HUD is active (full timeline)
    if (!isFineScrubbing && durationSec > 0 && morphT > 0.2) {
      for (final seg in skipSegments) {
        final double startX =
            ((seg.startSeconds / durationSec).clamp(0.0, 1.0)) * size.width;
        final double endSec = seg.endSeconds > seg.startSeconds
            ? seg.endSeconds
            : durationSec;
        final double endX =
            ((endSec / durationSec).clamp(0.0, 1.0)) * size.width;
        if (endX > startX + 1.0) {
          final Color tint = seg.isOutroLike
              ? const Color(0xFFE879A0).withValues(alpha: 0.42 * morphT)
              : const Color(0xFFFFB020).withValues(alpha: 0.45 * morphT);
          canvas.drawRect(
            Rect.fromLTWH(startX, top, endX - startX, trackHeight),
            Paint()..color = tint,
          );
        }
      }
    }

    // Played bar
    final double playedX = size.width * playedRatio.clamp(0.0, 1.0);
    if (playedX > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0.0, top, playedX, trackHeight),
        Paint()..color = accentColor,
      );
    }

    // Zoomed precision ruler ticks during fine scrubbing
    if (isFineScrubbing) {
      final minorPaint = Paint()..color = Colors.white.withValues(alpha: 0.34);
      final majorPaint = Paint()..color = Colors.white.withValues(alpha: 0.72);
      const ticks = 24;
      for (int i = 1; i < ticks; i++) {
        final tx = (i / ticks) * size.width;
        final isMajor = i % 4 == 0;
        final th = isMajor ? trackHeight : trackHeight * 0.55;
        canvas.drawRect(
          Rect.fromLTWH(tx - 0.6, trackCenterY - th / 2.0, 1.2, th),
          isMajor ? majorPaint : minorPaint,
        );
      }
    } else if (durationSec > 0 && chapters.length > 1 && morphT > 0.2) {
      // Chapter notch ticks
      final tickPaint = Paint()
        ..color = Colors.black.withValues(alpha: 0.78 * morphT);
      for (final ch in chapters) {
        if (ch.startSeconds <= 0.5) continue;
        final double cx =
            ((ch.startSeconds / durationSec).clamp(0.0, 1.0)) * size.width;
        canvas.drawRect(
          Rect.fromLTWH(cx - 1.0, top, 2.0, trackHeight),
          tickPaint,
        );
      }
    }

    canvas.restore();

    // Thumb circle (completely absent when collapsed at morphT == 0.0)
    if (thumbRadius > 0.25) {
      final Offset center = Offset(
        playedX.clamp(
          thumbRadius,
          (size.width - thumbRadius).clamp(thumbRadius, size.width),
        ),
        trackCenterY,
      );
      if (isDragging) {
        canvas.drawCircle(
          center,
          thumbRadius + 5.5,
          Paint()..color = accentColor.withValues(alpha: 0.28 * morphT),
        );
      }
      canvas.drawCircle(
        center,
        thumbRadius + 1.0,
        Paint()..color = Colors.black.withValues(alpha: 0.35 * morphT),
      );
      canvas.drawCircle(
        center,
        thumbRadius,
        Paint()..color = Colors.white.withValues(alpha: morphT),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SeekbarProgressPainter old) {
    return old.playedRatio != playedRatio ||
        old.bufferedRatio != bufferedRatio ||
        old.trackHeight != trackHeight ||
        old.thumbRadius != thumbRadius ||
        old.morphT != morphT ||
        old.isDragging != isDragging ||
        old.isFineScrubbing != isFineScrubbing ||
        old.durationSec != durationSec ||
        old.skipSegments != skipSegments ||
        old.chapters != chapters;
  }
}
