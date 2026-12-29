import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;
import 'package:dio/dio.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../constants/theme.dart';
import '../../models/download_model.dart';
import '../../models/history_model.dart';
import '../../models/media_item.dart' hide SubtitleTrack;
import '../../models/media_item.dart' as models show SubtitleTrack;
import '../../models/room_models.dart';
import '../../services/api_service.dart';
import '../../services/audio_fx_service.dart';
import '../../services/auth_service.dart';
import '../../services/detached_player_service.dart';
import '../../services/download_service.dart';
import '../../services/local_store_service.dart';
import '../../services/room_service.dart';
import '../../services/playback_service.dart';
import '../../services/settings_service.dart';
import '../../services/volume_control_service.dart';
import '../../utils/audio_dsp.dart';
import '../../utils/video_zoom_controller.dart';
import '../auth/auth_guard.dart';
import 'desktop_hud.dart';
import 'episodes_drawer.dart';
import 'mobile_gestures.dart';
import 'player_settings_modal.dart';
import 'room_chat_drawer.dart';
import '../components/ambient_video_backdrop.dart';
import '../components/app_skeleton.dart';
import '../components/app_toast.dart';
import '../components/floating_mini_player.dart';
import '../components/liquid_glass.dart';

class PlayerScreen extends StatefulWidget {
  /// Formats a decoded video frame height (e.g. `1080`, `720`) into a clean display badge.
  static String formatResolutionHeight(int height) {
    if (height >= 2000) return '2160p 4K';
    if (height >= 1350) return '1440p QHD';
    if (height >= 960) return '1080p HD';
    if (height >= 640) return '720p HD';
    if (height >= 420) return '480p SD';
    if (height >= 280) return '360p SD';
    return '${height}p';
  }

  final String title;
  final String? subtitle;
  final String streamUrl;
  final String mediaId;
  final String? poster;
  final String? episodeId;
  final String? initialRoomCode;
  final StreamResult? streamResult;
  final Player? existingPlayer;
  final VideoController? existingController;
  final bool isPartySynced;
  final String? initialAudioTrack;
  final String? initialServerId;
  final Server? selectedServer;
  final bool launchedViaAuto;
  final String? originalLanguage;
  final String? mediaType;
  final bool startInFullscreen;
  final bool animateFromMiniPlayer;
  final Rect? startFromRect;
  final String? localSubtitlePath;
  final int initialPositionSeconds;
  final String? initialSubtitleTrack;
  final String? initialSubtitleUrl;

  const PlayerScreen({
    super.key,
    required this.title,
    this.subtitle,
    required this.streamUrl,
    required this.mediaId,
    this.poster,
    this.episodeId,
    this.initialRoomCode,
    this.streamResult,
    this.existingPlayer,
    this.existingController,
    this.isPartySynced = true,
    this.initialAudioTrack,
    this.initialServerId,
    this.selectedServer,
    this.launchedViaAuto = false,
    this.originalLanguage,
    this.mediaType,
    this.startInFullscreen = false,
    this.animateFromMiniPlayer = false,
    this.startFromRect,
    this.localSubtitlePath,
    this.initialPositionSeconds = 0,
    this.initialSubtitleTrack,
    this.initialSubtitleUrl,
  });

  /// Builds a transparent transition route so [PlayerScreen] can animate smoothly
  /// from/to [FloatingMiniPlayer] and morph continuously into fullscreen like iOS YouTube.
  static Route<void> createRoute({
    required String title,
    String? subtitle,
    required String streamUrl,
    required String mediaId,
    String? poster,
    String? episodeId,
    String? initialRoomCode,
    StreamResult? streamResult,
    Player? existingPlayer,
    VideoController? existingController,
    bool isPartySynced = true,
    String? initialAudioTrack,
    String? initialServerId,
    Server? selectedServer,
    bool launchedViaAuto = false,
    String? originalLanguage,
    String? mediaType,
    bool startInFullscreen = false,
    bool animateFromMiniPlayer = false,
    Rect? startFromRect,
    String? localSubtitlePath,
    int initialPositionSeconds = 0,
    String? initialSubtitleTrack,
    String? initialSubtitleUrl,
  }) {
    return PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (ctx, animation, secondaryAnimation) => PlayerScreen(
        title: title,
        subtitle: subtitle,
        streamUrl: streamUrl,
        mediaId: mediaId,
        poster: poster,
        episodeId: episodeId,
        initialRoomCode: initialRoomCode,
        streamResult: streamResult,
        existingPlayer: existingPlayer,
        existingController: existingController,
        isPartySynced: isPartySynced,
        initialAudioTrack: initialAudioTrack,
        initialServerId: initialServerId,
        selectedServer: selectedServer,
        launchedViaAuto: launchedViaAuto,
        originalLanguage: originalLanguage,
        mediaType: mediaType,
        startInFullscreen: startInFullscreen,
        animateFromMiniPlayer: animateFromMiniPlayer,
        startFromRect: startFromRect,
        localSubtitlePath: localSubtitlePath,
        initialPositionSeconds: initialPositionSeconds,
        initialSubtitleTrack: initialSubtitleTrack,
        initialSubtitleUrl: initialSubtitleUrl,
      ),
      transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
        if (animateFromMiniPlayer || startFromRect != null) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: AppMotion.easeOut,
        );
        return FadeTransition(opacity: curved, child: child);
      },
    );
  }

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  static const _pipChannel = MethodChannel('watch2gether/pip');
  late final Player _player;
  late final VideoController _controller;
  late final AnimationController _fullscreenAnimController;
  late final AnimationController _minimizeController;
  late final AnimationController _settingsDrawerController;
  late final AnimationController _detachMorphController;
  final GlobalKey _videoWidgetKey = GlobalKey();
  final GlobalKey _videoBoundsKey = GlobalKey();
  final GlobalKey _videoSurfaceHostKey = GlobalKey();
  SettingsService? _settingsService;
  PlaybackService? _playbackService;
  double _lastAppliedSubDelay = 0.0;
  String _lastAppliedAudioFilter = '';
  bool _lastAppliedHardwareAccel = true;
  double _baseVolume = 1.0;
  bool _hasPlayedCurrentSource = false;
  bool _isSwitchingSource = false;
  bool _userPickedAudioTrack = false;
  String? _lockedNativeAudioTrackId;
  String? _lockedNativeAudioTrackLang;
  String? _lockedNativeAudioTrackTitle;
  bool _failoverDispatchedForLoad = false;
  bool _isApplyingRemoteMediaChange = false;
  int _serverLoadToken = 0;
  Duration _lastKnownPlaybackPosition = Duration.zero;
  bool _wasInAndroidPip = false;
  bool _isFullscreenMorphActive = false;
  bool _fullscreenMorphEntering = true;
  bool _isMinimizing = false;
  bool _readyToPop = false;
  Rect? _savedPortraitVideoRect;
  Rect? _savedDesktopVideoRect;
  Rect? _morphStartRect;
  Rect? _minimizeStartRect;
  double _minimizeDragAccum = 0.0;
  bool _settingsDrawerMounted = false;
  bool _isPortraitSettingsSheetOpen = false;
  bool _wasFullscreenBeforePip = false;
  bool _isDetachingMorph = false;
  Rect? _preDetachWindowBounds;
  Duration _buffered = Duration.zero;
  List<SkipSegment> _remoteSkipSegments = [];
  List<MediaChapter> _nativeChapters = [];
  List<MediaChapter> _chapters = [];
  List<SkipSegment> _mergedSkipSegments = [];
  final Set<String> _autoSkippedSegmentKeys = {};
  int _skipLoadToken = 0;
  int _pendingResumeSeconds = 0;
  bool _appliedInitialResumeSeek = false;
  bool _resumeRetryScheduled = false;
  String? _pendingResumeSubtitleTrack;
  String? _pendingResumeSubtitleUrl;
  bool _appliedInitialResumeSubtitle = false;
  bool _resumeSubtitleInFlight = false;

  // Per-film transient playback session state (preserved on server switches, reset on film change)
  double _playbackSpeed = 1.0;
  bool _isSpeedBoostActive = false;
  double _preBoostPlaybackSpeed = 1.0;
  models.SubtitleTrack? _activeOnlineSubtitle;
  String? _uploadedSubName;
  String? _uploadedSubContent;

  late String _currentStreamUrl;
  late String _currentTitle;
  late String _currentMediaId;
  late String _currentPoster;
  String? _currentSubtitle;
  String? _currentEpisodeId;

  String get _effectivePoster {
    if (_currentPoster.trim().isNotEmpty) return _currentPoster.trim();
    final d = _details?.poster.trim() ?? '';
    if (d.isNotEmpty) return d;
    return (widget.poster ?? '').trim();
  }

  String? _currentRoomCode;
  String _currentQuality = 'Auto';
  int? _detectedVideoHeight;
  String _currentAudioTrack = 'Default';
  String _currentSubtitleTrack = 'Off';
  List<String> _availableAudioTracks = [];
  List<Server> _availableServers = [];
  List<String> _availableSubtitles = ['Off'];
  bool _isPlayerSettingsOpen = false;
  PlayerSettingsTab _playerSettingsTab = PlayerSettingsTab.subs;
  final Map<String, ServerStateStatus> _serverStatuses = {};
  final Set<String> _favoriteServers = {};
  Server? _currentServer;
  bool _isAutoServerMode = false;
  final TextEditingController _episodeGridSearchCtrl = TextEditingController();
  String _episodeGridQuery = '';
  final Map<String, AudioTrack> _nativeAudioTrackMap = {};
  final Map<String, Server> _serverAudioTrackMap = {};
  final Map<String, SubtitleTrack> _nativeSubtitleTrackMap = {};
  final Map<String, String> _externalSubtitleUrlMap = {};
  String? _lastActiveSubtitleTrack;
  List<StreamSource> _resolvedQualityOptions = [];
  final Map<String, VideoTrack> _nativeVideoTrackMap = {};
  final Map<String, int> _hlsBitrateTierMap = {};
  final VideoZoomController _zoomController = VideoZoomController();
  String? _zoomBadgeText;
  Timer? _zoomBadgeTimer;
  bool _showZoomMinimap = false;
  Timer? _zoomMinimapTimer;
  int _lastAutoSavedPositionSeconds = 0;
  Timer? _peerBufferingDebounceTimer;
  final List<DateTime> _recentBufferStalls = [];
  bool _wasPlayingBeforeBufferHold = false;
  VoidCallback? _prevOnKickedFromRoom;
  Function(ActiveMemberStream)? _prevOnJoinMemberStreamRequested;
  Offset? _lastPointerPosition;
  StreamResult? _currentStreamResult;
  MediaItem? _details;
  bool _disposedForPiP = false;
  bool _isPartySynced = true;
  bool _nativePlayerConfigured = false;
  bool _offlinePlaybackErrorShown = false;
  DateTime? _lastOfflineErrorAt;
  String? _lastResolveError;

  bool get _isAnime {
    if (widget.mediaId.startsWith('anime-')) return true;
    final genres = _details?.genres ?? [];
    if (genres.any((g) => g.toLowerCase().contains('anime'))) return true;
    final yr = _details?.year ?? '';
    return yr.toLowerCase().contains('anime');
  }

  Timer? _hideControlsTimer;
  Timer? _historyTimer;
  Timer? _syncCheckTimer;
  Timer? _bufferingWatchdog;
  Timer? _seekFeedbackTimer;
  bool _showSeekFeedback = false;
  bool _seekFeedbackIsLeft = false;
  int _seekFeedbackTotalSeconds = 0;
  int _seekFeedbackStepSeconds = 10;
  VolumeControlService? _volumeService;
  bool _controlsVisible = true;
  bool _isScrubbingSeekbar = false;
  bool _isFullscreen = false;
  bool _isPinnedOnTop = false;
  bool _windowCover = false;
  DetachedPlayerSession? _detachedSession;
  bool _wasMaximizedBeforeFullscreen = false;
  bool _isChatOpen = false;
  bool _isEpisodesOpen = false;
  // Keeps the last open fullscreen sidebar mounted during its slide-out transition.
  String _lastFullscreenSidebar = 'episodes';
  bool _isNativeMobileLandscape = false;
  static const bool _useHybridOsLandscape = true;
  bool _isBuffering = false;

  // Episodes & Recommended State
  List<Episode> _episodes = [];
  bool _loadingEpisodes = false;
  int _selectedSeason = 1;
  List<int> _availableSeasons = [1];
  List<MediaItem> _recommended = [];
  int _selectedRightTab = 0; // 0: Episodes/Up Next, 1: Recommended, 2: Chat

  bool get _isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
  bool get _isOffline =>
      _isLocalFilePath(_currentStreamUrl) ||
      LocalOfflineMediaServer.isLoopbackOfflineUrl(_currentStreamUrl);
  bool get _isSeries {
    final explicit = (_details?.type ?? widget.mediaType ?? '').toLowerCase();
    if (explicit == 'movie') return false;
    if (explicit == 'tv') return true;
    if (widget.mediaId.startsWith('dm-') || widget.mediaId.contains('movie'))
      return false;
    if (widget.mediaId.contains('tv')) return true;
    if (widget.mediaId.startsWith('anime-')) {
      if (_details != null &&
          (_details!.seasons == null || _details!.seasons!.isEmpty) &&
          _episodes.length <= 1) {
        return false;
      }
      return true;
    }
    return false;
  }

  static bool _isLocalFilePath(String path) {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return false;
    if (trimmed.startsWith('file://') || trimmed.startsWith('/')) return true;
    if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(trimmed)) return true;
    return !trimmed.startsWith('http://') && !trimmed.startsWith('https://');
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fullscreenAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
      reverseDuration: const Duration(milliseconds: 320),
      value: 0.0,
    );
    _minimizeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 290),
      value: widget.animateFromMiniPlayer ? 1.0 : 0.0,
    );
    _settingsDrawerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _detachMorphController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
    _currentStreamUrl = widget.streamUrl;
    _currentTitle = widget.title;
    _currentMediaId = widget.mediaId;
    _currentPoster = (widget.poster ?? '').trim();
    _currentSubtitle = widget.subtitle;
    _currentEpisodeId = widget.episodeId;
    _currentRoomCode = widget.initialRoomCode;
    _currentStreamResult = widget.streamResult;
    _isPartySynced = widget.isPartySynced;
    _isAutoServerMode = widget.launchedViaAuto;
    _currentServer = widget.selectedServer;
    if (_currentServer != null) {
      _serverStatuses[_currentServer!.id] = ServerStateStatus.active;
    }
    if (_currentStreamResult != null &&
        _currentStreamResult!.sources.isNotEmpty) {
      final matchedSource = _currentStreamResult!.sources.firstWhere(
        (s) => s.url == _currentStreamUrl,
        orElse: () => _currentStreamResult!.sources.first,
      );
      _currentQuality = matchedSource.quality;
    }
    if (widget.initialAudioTrack != null &&
        widget.initialAudioTrack!.isNotEmpty) {
      _currentAudioTrack = widget.initialAudioTrack!;
    }

    _settingsService = Provider.of<SettingsService>(context, listen: false);
    _playbackService = Provider.of<PlaybackService>(context, listen: false);
    _lastAppliedSubDelay = _settingsService!.subtitleDelaySeconds;
    _lastAppliedHardwareAccel = _settingsService!.hardwareAccel;
    _wasInAndroidPip = _playbackService!.isInAndroidPip;

    if (widget.existingPlayer != null && widget.existingController != null) {
      _player = widget.existingPlayer!;
      _controller = widget.existingController!;
      _playbackSpeed = _player.state.rate;
      _onVideoHeightDetected(
        _player.state.height ?? _player.state.track.video.h,
      );
    } else {
      final hwEnabled = _settingsService?.hardwareAccel ?? true;
      _pendingResumeSeconds = widget.initialPositionSeconds > 3
          ? widget.initialPositionSeconds
          : 0;
      _pendingResumeSubtitleTrack = widget.initialSubtitleTrack?.trim();
      _pendingResumeSubtitleUrl = widget.initialSubtitleUrl?.trim();
      if (_pendingResumeSeconds > 0) {
        _lastKnownPlaybackPosition = Duration(seconds: _pendingResumeSeconds);
      }
      _player = Player();
      _controller = VideoController(
        _player,
        configuration: VideoControllerConfiguration(
          enableHardwareAcceleration: hwEnabled,
          hwdec: hwEnabled ? 'auto-safe' : 'no',
        ),
      );
      _openMedia(
        _currentStreamUrl,
        headers: widget.streamResult?.headers,
        start: _pendingResumeSeconds > 0
            ? Duration(seconds: _pendingResumeSeconds)
            : null,
      );
    }

    _settingsService!.addListener(_onSettingsChanged);
    _playbackService!.addListener(_onPlaybackPipChanged);
    _playbackService!.registerPipVideoController(_controller);
    _playbackService!.onPipPlayPauseRequested = _togglePlayPause;
    _syncAutoPip();
    _playbackService!.syncAndroidPipPlaybackState(_player.state.playing);
    _applySubtitleDelay(_lastAppliedSubDelay);
    WidgetsBinding.instance.addPostFrameCallback((_) => _reportPipSourceRect());

    _buffered = _player.state.buffer;

    if (widget.animateFromMiniPlayer) {
      _isMinimizing = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _minimizeController
            .animateTo(
              0.0,
              duration: const Duration(milliseconds: 290),
              curve: const Cubic(0.22, 1.0, 0.36, 1.0),
            )
            .whenComplete(() {
              if (mounted) {
                setState(() => _isMinimizing = false);
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _reportPipSourceRect(),
                );
              }
            });
      });
    }

    if (widget.localSubtitlePath != null &&
        widget.localSubtitlePath!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          final subFile = File(widget.localSubtitlePath!);
          if (await subFile.exists()) {
            final content = await subFile.readAsString();
            if (content.trim().isNotEmpty && mounted) {
              await _applyUploadedSubtitle(
                'Offline Subtitles',
                content,
                silent: true,
              );
            }
          }
        } catch (_) {}
      });
    }

    if (widget.startInFullscreen) {
      if (widget.startFromRect != null) {
        _morphStartRect = widget.startFromRect;
        _fullscreenMorphEntering = true;
        _isFullscreenMorphActive = true;
        _controlsVisible = false;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_isFullscreen) {
          _setFullscreenAnimated(
            true,
            customStartRect: widget.startFromRect,
            forceStart: widget.startFromRect != null,
          );
        }
      });
    }

    _player.stream.buffer.listen((buf) {
      if (mounted &&
          (buf - _buffered).abs() >= const Duration(milliseconds: 400)) {
        setState(() => _buffered = buf);
      }
    });

    _player.stream.duration.listen((dur) {
      if (!mounted || dur <= Duration.zero) return;
      _tryApplyPendingResumeSeek(dur);
      _tryApplyPendingResumeSubtitle();
      _refreshNativeChapters();
      if (_nativeChapters.isEmpty && _remoteSkipSegments.isNotEmpty) {
        setState(_rebuildSkipSegmentsAndChapters);
      }
    });

    _player.stream.buffering.listen((buffering) {
      if (mounted) setState(() => _isBuffering = buffering);
      final rs = Provider.of<RoomService>(context, listen: false);

      if (buffering) {
        if (_hasPlayedCurrentSource && !_isSwitchingSource && !_isOffline) {
          _peerBufferingDebounceTimer?.cancel();
          _peerBufferingDebounceTimer = Timer(
            const Duration(milliseconds: 1500),
            () {
              if (!mounted || !_isBuffering) return;
              if (rs.isInParty && _isPartySynced) {
                rs.reportPeerBuffering(
                  isBuffering: true,
                  position: _player.state.position.inMilliseconds / 1000.0,
                );
              }
              // Track repeated stalls within 45s to offer 1-tap local quality step-down
              final now = DateTime.now();
              _recentBufferStalls.removeWhere(
                (t) => now.difference(t).inSeconds > 45,
              );
              _recentBufferStalls.add(now);
              if (_recentBufferStalls.length >= 2 &&
                  (_detectedVideoHeight ?? 1080) >= 720 &&
                  _resolvedQualityOptions.length > 1) {
                _recentBufferStalls.clear();
                final lowOpt = _resolvedQualityOptions.lastWhere(
                  (s) =>
                      s.quality.contains('480') ||
                      s.quality.contains('360') ||
                      s.quality.toLowerCase().contains('saver'),
                  orElse: () => _resolvedQualityOptions.last,
                );
                if (lowOpt.quality != _currentQuality) {
                  AppToast.show(
                    context,
                    'Slow network detected — lower your local quality?',
                    type: ToastType.warning,
                    duration: const Duration(seconds: 5),
                    actionLabel: 'Use ${lowOpt.quality}',
                    onAction: () => _switchSource(lowOpt),
                  );
                }
              }
            },
          );
        }
      } else {
        _peerBufferingDebounceTimer?.cancel();
        if (rs.isInParty && _isPartySynced) {
          rs.reportPeerBuffering(
            isBuffering: false,
            position: _player.state.position.inMilliseconds / 1000.0,
          );
          if (_hasPlayedCurrentSource) {
            rs.reportLocalStreamReady();
          }
        }
      }

      if (buffering &&
          !_isOffline &&
          !_isSwitchingSource &&
          !_hasPlayedCurrentSource) {
        _bufferingWatchdog?.cancel();
        final timeoutSec = (rs.isInParty && _isPartySynced) ? 14 : 35;
        _bufferingWatchdog = Timer(Duration(seconds: timeoutSec), () {
          if (mounted &&
              !_isSwitchingSource &&
              !_hasPlayedCurrentSource &&
              _isBuffering &&
              _player.state.position == Duration.zero) {
            if (_currentServer != null) {
              setState(() {
                _serverStatuses[_currentServer!.id] = ServerStateStatus.failed;
              });
              if (rs.isInParty) {
                rs.updateMyActivityStatus('Switching backup mirror...');
              }
              AppToast.show(
                context,
                'Stream stalled on ${_currentServer!.name}. Trying backup mirror...',
                type: ToastType.warning,
              );
              _autoFetchNextSource(_currentServer!);
            }
          }
        });
      } else {
        _bufferingWatchdog?.cancel();
      }
    });

    _player.stream.position.listen((pos) {
      if (_isSwitchingSource) return;
      if (pos > Duration.zero) {
        _bufferingWatchdog?.cancel();
        if (!_hasPlayedCurrentSource) {
          _hasPlayedCurrentSource = true;
          final rs = Provider.of<RoomService>(context, listen: false);
          if (rs.isInParty && _isPartySynced) {
            rs.reportLocalStreamReady();
          }
        }
        _lastKnownPlaybackPosition = pos;
        // Crash-safe 2-second throttled disk autosave (updates History & Home live!)
        if ((pos.inSeconds - _lastAutoSavedPositionSeconds).abs() >= 2) {
          _lastAutoSavedPositionSeconds = pos.inSeconds;
          _saveWatchHistorySnapshot(overridePositionSeconds: pos.inSeconds);
        }
        _maybeAutoSkipAt(pos, _player.state.duration);
      }
    });

    _player.stream.error.listen((error) {
      if (!mounted || error.isEmpty) return;
      final errLower = error.toLowerCase();
      // Ignore non-fatal audio filter/property/subtitle warnings so active playback never loops sources
      if (errLower.contains('lavfi') ||
          errLower.contains('option') ||
          errLower.contains("expected '='") ||
          errLower.contains('property') ||
          errLower.contains('filter') ||
          errLower.contains('subtitle')) {
        return;
      }
      if (_isOffline) {
        final now = DateTime.now();
        if (_offlinePlaybackErrorShown ||
            (_lastOfflineErrorAt != null &&
                now.difference(_lastOfflineErrorAt!) <
                    const Duration(seconds: 3))) {
          return;
        }
        _offlinePlaybackErrorShown = true;
        _lastOfflineErrorAt = now;
        if (!_hasPlayedCurrentSource &&
            (errLower.contains('failed to recognize file format') ||
                errLower.contains('failed to open'))) {
          unawaited(_player.stop());
        }
        AppToast.show(
          context,
          'Offline playback error: $error',
          type: ToastType.error,
        );
        return;
      }
      if (_isSwitchingSource) return;
      if (_hasPlayedCurrentSource &&
          (_player.state.playing ||
              _player.state.position > const Duration(seconds: 2))) {
        return;
      }
      if (_currentServer != null) {
        setState(() {
          _serverStatuses[_currentServer!.id] = ServerStateStatus.failed;
        });
        AppToast.show(
          context,
          'Playback error on ${_currentServer!.name}. Switching server...',
          type: ToastType.warning,
        );
        _autoFetchNextSource(_currentServer!);
      }
    });

    _player.stream.playing.listen((playing) {
      if (mounted) {
        if (playing) {
          _hasPlayedCurrentSource = true;
          _tryApplyPendingResumeSeek(_player.state.duration);
          _tryApplyPendingResumeSubtitle();
        } else if (_hasPlayedCurrentSource) {
          _saveWatchHistorySnapshot();
        }
        _syncAutoPip();
        _playbackService?.syncAndroidPipPlaybackState(playing);
        _reportPipSourceRect();
        if (playing) {
          if (_controlsVisible) {
            _startHideControlsTimer();
          }
        } else {
          _hideControlsTimer?.cancel();
        }
      }
    });

    _player.stream.tracks.listen((tracks) {
      if (mounted) {
        _onVideoHeightDetected(
          _player.state.track.video.h ?? _player.state.height,
        );
        _refreshAudioTracks();
        _refreshQualityOptions();
        _refreshNativeChapters();
      }
    });
    _player.stream.track.listen((track) {
      if (!mounted) return;
      _onVideoHeightDetected(track.video.h ?? _player.state.height);
      final activeAudio = track.audio;
      if (activeAudio.id == 'no' || activeAudio.id == 'auto') return;
      if (_userPickedAudioTrack &&
          _lockedNativeAudioTrackId != null &&
          activeAudio.id != _lockedNativeAudioTrackId) {
        final match = _findLockedNativeAudioTrack();
        if (match != null) {
          _applyLockedNativeAudio(match);
          return;
        }
      }
      if (_nativeAudioTrackMap.isNotEmpty &&
          !(_currentServer?.id.toLowerCase().contains('-srv-dub-') ?? false)) {
        for (final entry in _nativeAudioTrackMap.entries) {
          if (entry.value.id == activeAudio.id) {
            if (_currentAudioTrack != entry.key) {
              setState(() => _currentAudioTrack = entry.key);
            }
            break;
          }
        }
      }
    });
    _player.stream.height.listen((h) {
      if (mounted) {
        _onVideoHeightDetected(h);
      }
    });
    _refreshQualityOptions();

    if (_isDesktop) {
      windowManager.isFullScreen().then((f) {
        if (mounted) setState(() => _isFullscreen = f);
      });
    }

    final playback = Provider.of<PlaybackService>(context, listen: false);
    if (playback.isFloating && playback.player != null) {
      if (playback.streamUrl != widget.streamUrl) {
        playback.stopFloating();
      }
    }

    // Register global hardware key listener (independent of widget focus)
    HardwareKeyboard.instance.addHandler(_handleGlobalKeyEvent);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final boostScale = ((_settingsService?.volumeBoostPercent ?? 100) / 100.0)
          .clamp(1.0, 2.5);
      _baseVolume = ((_player.state.volume / 100.0) / boostScale).clamp(
        0.0,
        1.0,
      );
      _volumeService = _tryVolumeService(context);
      _volumeService?.attachPlayerVolumeHandler((vol) {
        final clamped = vol.clamp(0.0, 1.0);
        if (mounted) {
          setState(() => _baseVolume = clamped);
        } else {
          _baseVolume = clamped;
        }
        _syncPlayerEffectiveVolume();
      }, initialVolume: _baseVolume);
      _syncPlayerEffectiveVolume();
    });

    _startHideControlsTimer();
    _initRoomAndSync();
    _startHistorySaving();
    _loadSeriesData();
    _loadRecommended();
    _loadAvailableServers();
    _loadSkipTimes();
    _refreshNativeChapters();
  }

  bool _isPlayableMediaUrl(String url) {
    if (url.trim().isEmpty) return false;
    if (_isLocalFilePath(url)) return true;
    final clean = url.trim().toLowerCase();
    if (clean.contains('.m3u8') ||
        clean.contains('.mp4') ||
        clean.contains('/hls/')) {
      return true;
    }
    if (clean.endsWith('.html') ||
        clean.endsWith('.htm') ||
        clean.contains('/embed/') ||
        clean.contains('player.php') ||
        clean.contains('iframe')) {
      return false;
    }
    return true;
  }

  Future<void> _configureNativePlayer() async {
    if (_nativePlayerConfigured) return;
    if (_player.platform is NativePlayer) {
      try {
        final np = _player.platform as NativePlayer;
        await np.setProperty('demuxer-lavf-o', 'allowed_extensions=ALL');
        await np.setProperty('volume-max', '${AudioDsp.maxVolumeBoostPercent}');
        final hwEnabled = _settingsService?.hardwareAccel ?? true;
        _lastAppliedHardwareAccel = hwEnabled;
        await np.setProperty('hwdec', hwEnabled ? 'auto-safe' : 'no');
        if (!kIsWeb && Platform.isMacOS) {
          await np.setProperty('video-sync', 'audio');
          await np.setProperty('framedrop', 'vo');
        }
        final audioLower = _currentAudioTrack.toLowerCase();
        final serverIdLower = (_currentServer?.id ?? _currentEpisodeId ?? '')
            .toLowerCase();
        if (!audioLower.contains('japanese') &&
            !serverIdLower.contains('-srv-dub-')) {
          final origLang =
              (widget.originalLanguage ?? _details?.originalLanguage ?? '')
                  .trim()
                  .toLowerCase();
          final alangOrder = <String>[
            if (origLang.isNotEmpty && origLang != 'en') origLang,
            'en',
            'eng',
            'english',
          ];
          await np.setProperty('alang', alangOrder.join(','));
        }
        _nativePlayerConfigured = true;
        await _applyAudioDsp(force: true);
      } catch (_) {}
    }
  }

  Future<void> _syncPlayerEffectiveVolume() async {
    final boost =
        _settingsService?.volumeBoostPercent ?? AudioDsp.minVolumeBoostPercent;
    final effectiveVol = AudioDsp.effectiveMpvVolume(
      baseVolume: _baseVolume,
      volumeBoostPercent: boost,
    );
    try {
      await _player.setVolume(effectiveVol);
    } catch (_) {}
  }

  Future<void> _applyAudioDsp({bool force = false}) async {
    final svc = _settingsService;
    if (svc == null) return;
    await _syncPlayerEffectiveVolume();
    if (AudioDsp.supportsAndroidHardwareAudioFx) {
      await AudioFxService.instance.applyFromSettings(svc);
    }
    if (_player.platform is! NativePlayer) return;
    final filter = AudioDsp.buildSafeMpvAudioFilter(
      volumeBoostPercent: svc.volumeBoostPercent,
      eqEnabled: svc.eqEnabled,
      eqBandCount: svc.eqBandCount,
      eqBandGains: svc.eqBandGains,
      bassGainDb: svc.bassGainDb,
      midGainDb: svc.midGainDb,
      trebleGainDb: svc.trebleGainDb,
      surroundMode: svc.surroundMode,
      surroundStrength: svc.surroundStrength,
    );
    if (!force && filter == _lastAppliedAudioFilter) return;
    if (filter.isEmpty && _lastAppliedAudioFilter.isEmpty) return;
    _lastAppliedAudioFilter = filter;
    try {
      final np = _player.platform as NativePlayer;
      await np.setProperty('af', filter);
    } catch (_) {}
  }

  void _onVideoHeightDetected(int? height) {
    if (!mounted || height == null || height < 144) return;
    if (_detectedVideoHeight != height) {
      setState(() => _detectedVideoHeight = height);
    }
  }

  String? get _actualPlayingQualityLabel {
    final h = _detectedVideoHeight;
    if (h == null || h < 144) return null;
    return PlayerScreen.formatResolutionHeight(h);
  }

  String get _effectiveQualityDisplay {
    final actual = _actualPlayingQualityLabel;
    if (actual == null) return _currentQuality;
    final lower = _currentQuality.toLowerCase().trim();
    if (lower.isEmpty ||
        lower == 'best' ||
        lower == 'hls' ||
        lower.startsWith('auto')) {
      return lower.startsWith('auto') ? 'Auto ($actual)' : actual;
    }
    return _currentQuality;
  }

  String get _activeSourceLabel {
    final resolved =
        (_currentStreamResult?.provider ?? _currentServer?.name ?? '').trim();
    if (_isAutoServerMode) {
      return resolved.isNotEmpty ? 'Auto • $resolved' : 'Auto';
    }
    return resolved.isNotEmpty ? resolved : 'Default';
  }

  Future<void> _openMedia(
    String url, {
    Map<String, String>? headers,
    bool play = true,
    Duration? start,
    bool stopFirst = true,
  }) async {
    if (!_isPlayableMediaUrl(url)) {
      if (mounted) {
        AppToast.show(
          context,
          'Direct video stream is unavailable for this mirror. Please select another source.',
          type: ToastType.warning,
        );
      }
      return;
    }
    _bufferingWatchdog?.cancel();
    _offlinePlaybackErrorShown = false;
    _hasPlayedCurrentSource = false;
    if (_detectedVideoHeight != null) {
      setState(() => _detectedVideoHeight = null);
    }
    await _configureNativePlayer();
    if (stopFirst) {
      await _player.stop();
    }
    final isLocal = _isLocalFilePath(url);
    String openTarget = url;
    if (isLocal && url.trim().toLowerCase().endsWith('.m3u8')) {
      openTarget = await LocalOfflineMediaServer.instance.registerPlaylistFile(
        url.trim(),
      );
    }
    await _player.open(
      Media(
        openTarget,
        httpHeaders: isLocal ? null : headers,
        start: (start != null && start > Duration.zero) ? start : null,
      ),
      play: play,
    );
    _onVideoHeightDetected(_player.state.height ?? _player.state.track.video.h);
    await _syncPlayerEffectiveVolume();
    await _applySubtitleDelay(_settingsService?.subtitleDelaySeconds ?? 0.0);

    if (!mounted) return;
    final roomService = Provider.of<RoomService>(context, listen: false);
    if (!_isApplyingRemoteMediaChange &&
        roomService.isInParty &&
        _isPartySynced &&
        roomService.isHost) {
      roomService.sendChangeMedia(
        widget.mediaId,
        _currentTitle,
        url,
        _currentEpisodeId ?? widget.episodeId ?? '',
        headers: headers,
        serverId: _currentServer?.id ?? widget.initialServerId,
        serverName: _currentStreamResult?.provider ?? _currentServer?.name,
        position:
            (start?.inMilliseconds ?? _player.state.position.inMilliseconds) /
            1000.0,
      );
    }
  }

  void _onSettingsChanged() {
    final svc = _settingsService;
    if (!mounted || svc == null) return;
    if ((svc.subtitleDelaySeconds - _lastAppliedSubDelay).abs() > 0.01) {
      _lastAppliedSubDelay = svc.subtitleDelaySeconds;
      _applySubtitleDelay(svc.subtitleDelaySeconds);
    }
    if (svc.hardwareAccel != _lastAppliedHardwareAccel) {
      _lastAppliedHardwareAccel = svc.hardwareAccel;
      if (_player.platform is NativePlayer) {
        try {
          (_player.platform as NativePlayer).setProperty(
            'hwdec',
            svc.hardwareAccel ? 'auto-safe' : 'no',
          );
        } catch (_) {}
      }
    }
    _applyAudioDsp();
    _syncAutoPip();
  }

  void _dismissOverlaysForPip() {
    if (_isPortraitSettingsSheetOpen) {
      _isPortraitSettingsSheetOpen = false;
      try {
        Navigator.of(context, rootNavigator: false).maybePop();
      } catch (_) {}
    }
    if (_isPlayerSettingsOpen || _settingsDrawerMounted) {
      _settingsDrawerController.value = 0.0;
      _settingsDrawerMounted = false;
      _isPlayerSettingsOpen = false;
    }
    _isChatOpen = false;
    _isEpisodesOpen = false;
    _controlsVisible = false;
  }

  void _onPlaybackPipChanged() {
    final pSvc = _playbackService;
    if (!mounted || pSvc == null) return;
    final nowInPip = pSvc.isInAndroidPip;
    final wasInPip = _wasInAndroidPip;
    _wasInAndroidPip = nowInPip;

    if (wasInPip != nowInPip) {
      if (!wasInPip && nowInPip) {
        _wasFullscreenBeforePip = _isFullscreen;
        _zoomController.reset();
        _zoomBadgeText = null;
        _dismissOverlaysForPip();
      }
      setState(() {});
      // Expand back into fullscreen ONLY if playback entered PiP from fullscreen;
      // portrait PiP returns to portrait mode with title & suggested films intact.
      if (wasInPip &&
          !nowInPip &&
          _wasFullscreenBeforePip &&
          !_isFullscreen &&
          (_player.state.playing || _isBuffering)) {
        _wasFullscreenBeforePip = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_isFullscreen) {
            _setFullscreenAnimated(true);
          }
        });
      } else if (wasInPip && !nowInPip) {
        _wasFullscreenBeforePip = false;
      }
    }
  }

  void _syncAutoPip() {
    final autoOn = _settingsService?.autoPipEnabled ?? true;
    final active = _player.state.playing || _isBuffering;
    _playbackService?.syncAndroidAutoPip(autoOn && active);
  }

  void _reportPipSourceRect() {
    if (!mounted || kIsWeb || !Platform.isAndroid) return;
    if (_playbackService?.isInAndroidPip ?? false) return;
    final mq = MediaQuery.of(context);
    final dpr = mq.devicePixelRatio;
    if (!_isDesktop && _isFullscreen) {
      final sz = mq.size;
      _playbackService?.syncAndroidPipSourceRect(
        Rect.fromLTWH(0, 0, sz.width * dpr, sz.height * dpr),
      );
      return;
    }
    final ctx = _videoBoundsKey.currentContext;
    if (ctx == null) return;
    final renderObj = ctx.findRenderObject();
    if (renderObj is! RenderBox || !renderObj.hasSize) return;
    final topLeft = renderObj.localToGlobal(Offset.zero);
    final size = renderObj.size;
    if (size.width <= 0 || size.height <= 0) return;
    final physical = Rect.fromLTWH(
      topLeft.dx * dpr,
      topLeft.dy * dpr,
      size.width * dpr,
      size.height * dpr,
    );
    _playbackService?.syncAndroidPipSourceRect(physical);
  }

  Future<void> _applySubtitleDelay(double delaySec) async {
    if (_player.platform is NativePlayer) {
      try {
        await (_player.platform as NativePlayer).setProperty(
          'sub-delay',
          delaySec.toStringAsFixed(2),
        );
      } catch (_) {}
    }
  }

  Future<void> _applyPlaybackSpeed(double rate) async {
    final rs = Provider.of<RoomService>(context, listen: false);
    if (rs.isInParty && _isPartySynced) {
      final perms = rs.effectivePlaybackPermissions(isPartySynced: true);
      if (!perms.canSetSpeed) {
        AppToast.show(
          context,
          'Speed is locked to Party (${(rs.state?.playbackSpeed ?? 1.0).toStringAsFixed(2)}x) — switch to Solo to change locally',
          type: ToastType.warning,
          duration: const Duration(seconds: 3),
        );
        return;
      }
      rs.sendPlaybackSpeed(rate);
    }
    _isSpeedBoostActive = false;
    setState(() => _playbackSpeed = rate);
    await _player.setRate(rate);
    if (_isSeries) {
      LocalStoreService().saveSeriesPrefs(_currentMediaId, playbackSpeed: rate);
    }
  }

  void _startHoldSpeedBoost() {
    if (_isSpeedBoostActive) return;
    final rs = Provider.of<RoomService>(context, listen: false);
    if (rs.isInParty && _isPartySynced) {
      return;
    }
    if ((_playbackSpeed - 2.0).abs() < 0.01) return;
    _preBoostPlaybackSpeed = _playbackSpeed;
    setState(() => _isSpeedBoostActive = true);
    _player.setRate(2.0);
    if (!_isDesktop) HapticFeedback.lightImpact();
  }

  void _endHoldSpeedBoost() {
    if (!_isSpeedBoostActive) return;
    final restoreRate = _preBoostPlaybackSpeed;
    setState(() => _isSpeedBoostActive = false);
    _player.setRate(restoreRate);
  }

  void _triggerZoomMinimap() {
    if (!_zoomController.shouldShowMinimap) {
      if (_showZoomMinimap && mounted) setState(() => _showZoomMinimap = false);
      return;
    }
    if (!_showZoomMinimap && mounted) {
      setState(() => _showZoomMinimap = true);
    }
    _zoomMinimapTimer?.cancel();
    _zoomMinimapTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _showZoomMinimap = false);
    });
  }

  void _resetPerFilmSessionState({bool isSameSeries = false}) {
    _isSpeedBoostActive = false;
    if (!isSameSeries) {
      _playbackSpeed = 1.0;
      _player.setRate(1.0);
      _activeOnlineSubtitle = null;
      _uploadedSubName = null;
      _uploadedSubContent = null;
      _currentSubtitleTrack = 'Off';
      _lastActiveSubtitleTrack = null;
      _userPickedAudioTrack = false;
      _lockedNativeAudioTrackId = null;
      _lockedNativeAudioTrackLang = null;
      _lockedNativeAudioTrackTitle = null;
    }
    _hasPlayedCurrentSource = false;
    _lastKnownPlaybackPosition = Duration.zero;
    _remoteSkipSegments = [];
    _nativeChapters = [];
    _chapters = [];
    _mergedSkipSegments = [];
    _autoSkippedSegmentKeys.clear();
    _zoomController.reset();
    _zoomBadgeText = null;
    _showZoomMinimap = false;
  }

  ({int season, int episode}) _parseCurrentSeasonAndEpisode() {
    int season = _selectedSeason > 0 ? _selectedSeason : 1;
    int episode = 1;
    final epId = (_currentEpisodeId ?? widget.episodeId ?? '').trim();
    final mSeasonEp = RegExp(r'-s(\d+)-e(\d+)').firstMatch(epId);
    if (mSeasonEp != null) {
      season = int.tryParse(mSeasonEp.group(1)!) ?? season;
      episode = int.tryParse(mSeasonEp.group(2)!) ?? episode;
      return (season: season, episode: episode);
    }
    if (epId.isNotEmpty && _episodes.isNotEmpty) {
      final matched = _episodes.where((e) => e.id == epId).toList();
      if (matched.isNotEmpty) {
        season = matched.first.season > 0 ? matched.first.season : season;
        episode = matched.first.number > 0 ? matched.first.number : episode;
        return (season: season, episode: episode);
      }
    }
    final mEp = RegExp(r'-ep(\d+)').firstMatch(epId);
    if (mEp != null) {
      episode = int.tryParse(mEp.group(1)!) ?? episode;
    }
    return (season: season, episode: episode);
  }

  Episode? get _nextEpisode {
    if (!_isSeries || _episodes.isEmpty) return null;
    if (_currentEpisodeId == null || _currentEpisodeId!.isEmpty) {
      return _episodes.length > 1 ? _episodes[1] : null;
    }
    final idx = _episodes.indexWhere((e) => e.id == _currentEpisodeId);
    if (idx >= 0 && idx + 1 < _episodes.length) {
      return _episodes[idx + 1];
    }
    return null;
  }

  Future<void> _loadSkipTimes() async {
    final token = ++_skipLoadToken;
    final se = _parseCurrentSeasonAndEpisode();
    final durSec = _player.state.duration.inSeconds.toDouble();
    final segs = await ApiService().getSkipTimes(
      mediaId: _currentMediaId,
      title: _currentTitle,
      season: se.season,
      episode: se.episode,
      durationSeconds: durSec,
      isAnime: _isAnime,
    );
    if (!mounted || token != _skipLoadToken) return;
    setState(() {
      _remoteSkipSegments = segs;
      _rebuildSkipSegmentsAndChapters();
    });
  }

  Future<void> _refreshNativeChapters() async {
    if (_player.platform is! NativePlayer) return;
    try {
      final raw = await (_player.platform as NativePlayer).getProperty(
        'chapter-list',
      );
      if (!mounted) return;
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed == 'null' || trimmed == '[]') return;
      final decoded = jsonDecode(trimmed);
      if (decoded is! List) return;
      final totalSec = _player.state.duration.inMilliseconds / 1000.0;
      final parsed = <MediaChapter>[];
      for (int i = 0; i < decoded.length; i++) {
        final entry = decoded[i];
        if (entry is! Map) continue;
        final start = (entry['time'] as num?)?.toDouble() ?? 0.0;
        final title = (entry['title'] ?? '').toString().trim();
        double end = 0.0;
        if (i + 1 < decoded.length && decoded[i + 1] is Map) {
          end = ((decoded[i + 1] as Map)['time'] as num?)?.toDouble() ?? 0.0;
        } else if (totalSec > start) {
          end = totalSec;
        }
        parsed.add(
          MediaChapter(
            title: title.isNotEmpty ? title : 'Chapter ${i + 1}',
            startSeconds: start,
            endSeconds: end,
          ),
        );
      }
      if (parsed.isNotEmpty && mounted) {
        setState(() {
          _nativeChapters = parsed;
          _rebuildSkipSegmentsAndChapters();
        });
      }
    } catch (_) {}
  }

  void _rebuildSkipSegmentsAndChapters() {
    final merged = <SkipSegment>[..._remoteSkipSegments];
    final reIntro = RegExp(r'\b(?:intro|opening|op)\b', caseSensitive: false);
    final reRecap = RegExp(r'\b(?:recap|previously)\b', caseSensitive: false);
    final reOutro = RegExp(
      r'\b(?:outro|credits|ending|ed)\b',
      caseSensitive: false,
    );

    for (final ch in _nativeChapters) {
      if (ch.endSeconds <= ch.startSeconds + 8.0) continue;
      String? type;
      String? label;
      if (reIntro.hasMatch(ch.title)) {
        type = 'intro';
        label = 'Skip Intro';
      } else if (reRecap.hasMatch(ch.title)) {
        type = 'recap';
        label = 'Skip Recap';
      } else if (reOutro.hasMatch(ch.title)) {
        type = 'outro';
        label = 'Skip Outro';
      }
      if (type == null || label == null) continue;
      final alreadyCovered = merged.any(
        (m) => m.type == type && (m.startSeconds - ch.startSeconds).abs() < 6.0,
      );
      if (!alreadyCovered) {
        merged.add(
          SkipSegment(
            type: type,
            label: label,
            startSeconds: ch.startSeconds,
            endSeconds: ch.endSeconds,
            source: 'Chapter',
          ),
        );
      }
    }
    merged.sort((a, b) => a.startSeconds.compareTo(b.startSeconds));
    _mergedSkipSegments = merged;

    if (_nativeChapters.isNotEmpty) {
      _chapters = _nativeChapters;
      return;
    }
    if (merged.isEmpty) {
      _chapters = [];
      return;
    }
    final durSec = _player.state.duration.inMilliseconds / 1000.0;
    final synth = <MediaChapter>[];
    double cursor = 0.0;
    for (final seg in merged) {
      if (seg.startSeconds > cursor + 4.0) {
        synth.add(
          MediaChapter(
            title: cursor < 1.0 ? 'Prologue' : 'Main Feature',
            startSeconds: cursor,
            endSeconds: seg.startSeconds,
          ),
        );
      }
      final segEnd = seg.endSeconds > seg.startSeconds
          ? seg.endSeconds
          : durSec;
      final chTitle = switch (seg.type) {
        'recap' => 'Recap',
        'intro' => 'Opening Credits',
        'credits' => 'End Credits',
        'outro' => 'Ending',
        _ => 'Chapter',
      };
      synth.add(
        MediaChapter(
          title: chTitle,
          startSeconds: seg.startSeconds,
          endSeconds: segEnd,
        ),
      );
      cursor = segEnd > cursor ? segEnd : cursor;
    }
    if (durSec > cursor + 5.0) {
      synth.add(
        MediaChapter(
          title: 'Main Feature',
          startSeconds: cursor,
          endSeconds: durSec,
        ),
      );
    }
    _chapters = synth;
  }

  SkipSegment? _activeSkipSegmentForHud(Duration pos, Duration dur) {
    if (_mergedSkipSegments.isEmpty) return null;
    final posSec = pos.inMilliseconds / 1000.0;
    final durSec = dur.inMilliseconds / 1000.0;
    for (final seg in _mergedSkipSegments) {
      if (seg.containsPosition(posSec, durationSec: durSec)) {
        if (seg.isOutroLike &&
            (seg.endSeconds <= 0 ||
                (durSec > 0 && seg.endSeconds >= durSec - 5.0)) &&
            _nextEpisode != null) {
          return SkipSegment(
            type: seg.type,
            label: 'Next Episode • E${_nextEpisode!.number}',
            startSeconds: seg.startSeconds,
            endSeconds: seg.endSeconds,
            source: seg.source,
          );
        }
        return seg;
      }
    }
    return null;
  }

  void _maybeAutoSkipAt(Duration pos, Duration dur) {
    if (_mergedSkipSegments.isEmpty ||
        !_player.state.playing ||
        _isSwitchingSource ||
        _isApplyingRemoteMediaChange) {
      return;
    }
    final settings = _settingsService;
    if (settings == null) return;
    final posSec = pos.inMilliseconds / 1000.0;
    final durSec = dur.inMilliseconds / 1000.0;
    for (final seg in _mergedSkipSegments) {
      if (!seg.containsPosition(posSec, durationSec: durSec)) continue;
      final segKey =
          '${_currentEpisodeId ?? _currentMediaId}:${seg.type}:${seg.startSeconds.round()}';
      if (seg.isIntroLike && settings.autoSkipIntro) {
        if (_autoSkippedSegmentKeys.add(segKey)) {
          _executeSkipSegment(seg, autoTriggered: true);
        }
        break;
      }
      if (seg.isOutroLike && settings.autoSkipOutro) {
        if (_autoSkippedSegmentKeys.add(segKey)) {
          _executeSkipSegment(seg, autoTriggered: true);
        }
        break;
      }
    }
  }

  Future<void> _executeSkipSegment(
    SkipSegment seg, {
    bool autoTriggered = false,
  }) async {
    final segKey =
        '${_currentEpisodeId ?? _currentMediaId}:${seg.type}:${seg.startSeconds.round()}';
    _autoSkippedSegmentKeys.add(segKey);
    final durSec = _player.state.duration.inMilliseconds / 1000.0;
    final nextEp = _nextEpisode;
    if (seg.isOutroLike &&
        nextEp != null &&
        (seg.endSeconds <= 0 ||
            (durSec > 0 && seg.endSeconds >= durSec - 5.0))) {
      if (mounted) {
        AppToast.show(
          context,
          autoTriggered
              ? 'Auto-advancing to Episode ${nextEp.number}'
              : 'Starting Episode ${nextEp.number}',
          type: ToastType.info,
          duration: const Duration(seconds: 2),
        );
      }
      await _selectEpisode(nextEp);
      return;
    }
    double targetSec = seg.endSeconds;
    if (targetSec <= 0 && durSec > 0) {
      targetSec = (durSec - 1.5).clamp(0.0, durSec);
    }
    if (targetSec > 0) {
      _seek(Duration(milliseconds: (targetSec * 1000).round()));
      if (mounted) {
        AppToast.show(
          context,
          autoTriggered ? 'Auto-${seg.label.toLowerCase()}' : seg.label,
          type: ToastType.info,
          duration: const Duration(seconds: 2),
        );
      }
    }
  }

  /// Switches streams mid-playback (mirror/quality/audio change) while restoring exact
  /// timestamp, playing/paused state, active subtitle, and current film's playback speed.
  Future<void> _openMediaPreservingSession(
    String url, {
    Map<String, String>? headers,
  }) async {
    final currentPos = _player.state.position;
    final savedPos = currentPos > Duration.zero
        ? currentPos
        : _lastKnownPlaybackPosition;
    if (savedPos > _lastKnownPlaybackPosition) {
      _lastKnownPlaybackPosition = savedPos;
    }
    final wasPlaying = _player.state.playing || _isBuffering;
    final savedSpeed = _playbackSpeed;
    final savedSubLabel = _currentSubtitleTrack;
    final savedOnlineSub = _activeOnlineSubtitle;
    final savedUploadName = _uploadedSubName;
    final savedUploadContent = _uploadedSubContent;

    _isSwitchingSource = true;
    try {
      await _openMedia(
        url,
        headers: headers,
        play: wasPlaying,
        start: savedPos > Duration.zero ? savedPos : null,
        stopFirst: false,
      );
      if (!mounted) return;

      // Wait for the newly opened stream to initialize/decode so a fallback seek cannot hit stale duration.
      final readyCompleter = Completer<void>();
      late StreamSubscription<bool> bufSub;
      late StreamSubscription<Duration> posSub;
      bufSub = _player.stream.buffering.listen((buffering) {
        if (!buffering &&
            _player.state.duration > Duration.zero &&
            !readyCompleter.isCompleted) {
          readyCompleter.complete();
        }
      });
      posSub = _player.stream.position.listen((pos) {
        if (pos > Duration.zero && !readyCompleter.isCompleted) {
          readyCompleter.complete();
        }
      });
      await readyCompleter.future.timeout(
        const Duration(seconds: 4),
        onTimeout: () {},
      );
      await bufSub.cancel();
      await posSub.cancel();
      if (!mounted) return;

      if (savedPos > const Duration(seconds: 2)) {
        final actualPos = _player.state.position;
        if ((actualPos - savedPos).abs() > const Duration(seconds: 3)) {
          await _player.seek(savedPos);
        }
        _lastKnownPlaybackPosition = savedPos;
      }
      if ((savedSpeed - 1.0).abs() > 0.01) {
        await _player.setRate(savedSpeed);
      }
      await _applySubtitleDelay(_settingsService?.subtitleDelaySeconds ?? 0.0);
      _refreshAudioTracks();

      if (savedUploadName != null && savedUploadContent != null) {
        await _applyUploadedSubtitle(
          savedUploadName,
          savedUploadContent,
          silent: true,
        );
      } else if (savedOnlineSub != null) {
        await _selectOnlineSubtitle(savedOnlineSub, silent: true);
      } else if (savedSubLabel != 'Off' && savedSubLabel.isNotEmpty) {
        await Future.delayed(const Duration(milliseconds: 250));
        if (!mounted) return;
        _refreshAudioTracks();
        if (_availableSubtitles.contains(savedSubLabel)) {
          await _switchSubtitle(savedSubLabel, silent: true);
        } else {
          final baseLang = savedSubLabel.split(' ').first.toLowerCase();
          final fallback = _availableSubtitles.firstWhere(
            (s) =>
                s.toLowerCase() != 'off' && s.toLowerCase().contains(baseLang),
            orElse: () => '',
          );
          if (fallback.isNotEmpty) {
            await _switchSubtitle(fallback, silent: true);
          }
        }
      }
    } finally {
      _isSwitchingSource = false;
    }
  }

  Future<void> _loadAvailableServers() async {
    try {
      final epId = _currentEpisodeId ?? widget.episodeId ?? widget.mediaId;
      final srvs = await ApiService().getServers(epId, title: _currentTitle);
      if (mounted) {
        setState(() {
          _availableServers = srvs;
          if (!_isOffline && _currentServer == null && srvs.isNotEmpty) {
            if (widget.initialServerId != null) {
              _currentServer = srvs.firstWhere(
                (s) => s.id == widget.initialServerId,
                orElse: () => srvs.first,
              );
            } else {
              _currentServer = srvs.first;
            }
            _serverStatuses[_currentServer!.id] = ServerStateStatus.active;
          }
        });
        _refreshAudioTracks();
      }
    } catch (_) {}
  }

  void _toggleFavoriteServer(String srvId) {
    setState(() {
      if (_favoriteServers.contains(srvId)) {
        _favoriteServers.remove(srvId);
      } else {
        _favoriteServers.add(srvId);
      }
    });
  }

  DownloadTask? get _currentOfflineDownload {
    final dlSvc = _tryDownloadService(context, listen: false);
    if (dlSvc == null) return null;
    return dlSvc.findCompleted(
      _currentMediaId,
      episodeId: _isSeries ? _currentEpisodeId : null,
    );
  }

  Future<void> _switchToOfflineDownload() async {
    final offlineTask = _currentOfflineDownload;
    final path = offlineTask?.localVideoPath;
    if (offlineTask == null || path == null || path.isEmpty) return;
    _bufferingWatchdog?.cancel();
    setState(() {
      _currentServer = null;
      _isAutoServerMode = false;
      _currentStreamUrl = path;
      _currentQuality = offlineTask.resolvedQuality.isNotEmpty
          ? offlineTask.resolvedQuality
          : 'Offline';
      _currentStreamResult = null;
    });
    await _openMediaPreservingSession(path);
    if (offlineTask.localSubtitlePath != null &&
        offlineTask.localSubtitlePath!.isNotEmpty) {
      try {
        final subFile = File(offlineTask.localSubtitlePath!);
        if (await subFile.exists()) {
          final content = await subFile.readAsString();
          if (content.trim().isNotEmpty && mounted) {
            await _applyUploadedSubtitle(
              'Offline Subtitles',
              content,
              silent: true,
            );
          }
        }
      } catch (_) {}
    }
    if (mounted) {
      AppToast.show(
        context,
        'Switched to Offline Download',
        type: ToastType.success,
      );
    }
  }

  Widget _buildPlayerSettingsModalWidget({
    required PlayerSettingsTab tab,
    required bool isBottomSheet,
    bool isDrawer = false,
    bool isDockedSidebar = false,
    required VoidCallback onClose,
    ValueChanged<Server>? onSelectServer,
    VoidCallback? onSelectOffline,
  }) {
    final dl = _currentOfflineDownload;
    final dlLabel = dl == null
        ? null
        : (dl.serverName != null && dl.serverName!.trim().isNotEmpty
              ? 'Downloaded from ${dl.serverName!.trim()}'
              : 'Saved on this device');
    return PlayerSettingsModal(
      player: _player,
      title: _currentTitle,
      servers: _availableServers,
      currentServer: _currentServer,
      sources: _resolvedQualityOptions.isNotEmpty
          ? _resolvedQualityOptions
          : (_currentStreamResult?.sources ?? []),
      currentQuality: _currentQuality,
      actualPlayingQuality: _actualPlayingQualityLabel,
      availableSubtitles: _availableSubtitles,
      currentSubtitle: _currentSubtitleTrack,
      availableAudioTracks: _availableAudioTracks,
      currentAudioTrack: _currentAudioTrack,
      serverStatuses: _serverStatuses,
      favoriteServers: _favoriteServers,
      initialTab: tab,
      isBottomSheet: isBottomSheet,
      isDrawer: isDrawer,
      isDockedSidebar: isDockedSidebar,
      isAutoServerMode: _isAutoServerMode,
      activeAutoProvider:
          _currentStreamResult?.provider ?? _currentServer?.name,
      isPlayingOffline: _isOffline,
      offlineDownloadLabel: dlLabel,
      offlineServerId: dl?.serverId,
      offlineServerName: dl?.serverName,
      onSelectOffline: dl != null
          ? (onSelectOffline ?? _switchToOfflineDownload)
          : null,
      onSelectServer:
          onSelectServer ??
          (srv) => _loadServerAndStream(srv, isManualSwitch: true),
      onSelectQuality: _switchSource,
      onSelectSubtitle: _switchSubtitle,
      onSelectAudioTrack: _switchAudioTrack,
      onToggleFavoriteServer: _toggleFavoriteServer,
      onUploadSubtitle: _applyUploadedSubtitle,
      onSelectOnlineSubtitle: _selectOnlineSubtitle,
      onSelectSpeed: _applyPlaybackSpeed,
      onClose: onClose,
    );
  }

  void _openPlayerSettings(PlayerSettingsTab tab) {
    final screenWidth = MediaQuery.of(context).size.width;
    final usePortraitSheet = !_isFullscreen && !_isDesktop && screenWidth < 650;

    if (usePortraitSheet) {
      setState(() {
        _playerSettingsTab = tab;
        _isPlayerSettingsOpen = false;
        _settingsDrawerMounted = false;
        _isPortraitSettingsSheetOpen = true;
        _isChatOpen = false;
        _isEpisodesOpen = false;
      });
      showAppGlassSheet<void>(
        context: context,
        isScrollControlled: true,
        grabber: true,
        padding: EdgeInsets.zero,
        builder: (sheetCtx) => Theme(
          data: AppTheme.darkTheme(),
          child: SizedBox(
            height: MediaQuery.of(sheetCtx).size.height * 0.68,
            child: _buildPlayerSettingsModalWidget(
              tab: tab,
              isBottomSheet: true,
              onSelectServer: (srv) {
                Navigator.of(sheetCtx).pop();
                _loadServerAndStream(srv, isManualSwitch: true);
              },
              onSelectOffline: () {
                Navigator.of(sheetCtx).pop();
                _switchToOfflineDownload();
              },
              onClose: () => Navigator.of(sheetCtx).pop(),
            ),
          ),
        ),
      ).whenComplete(() {
        if (mounted) {
          setState(() => _isPortraitSettingsSheetOpen = false);
        } else {
          _isPortraitSettingsSheetOpen = false;
        }
      });
      return;
    }

    if (_isFullscreen) {
      setState(() {
        _playerSettingsTab = tab;
        _isPlayerSettingsOpen = true;
        _settingsDrawerMounted = false;
        _settingsDrawerController.value = 0.0;
        _isChatOpen = false;
        _isEpisodesOpen = false;
        _lastFullscreenSidebar = 'settings';
      });
      return;
    }

    setState(() {
      _playerSettingsTab = tab;
      _isPlayerSettingsOpen = true;
      _settingsDrawerMounted = true;
      _isChatOpen = false;
      _isEpisodesOpen = false;
    });
    _settingsDrawerController.forward();
  }

  Future<void> _closePlayerSettings() async {
    if (!_settingsDrawerMounted) {
      if (_isPlayerSettingsOpen && mounted) {
        setState(() => _isPlayerSettingsOpen = false);
      } else {
        _isPlayerSettingsOpen = false;
      }
      return;
    }
    await _settingsDrawerController.reverse();
    if (mounted) {
      setState(() {
        _settingsDrawerMounted = false;
        _isPlayerSettingsOpen = false;
      });
    }
  }

  Future<void> _togglePinOnTop() async {
    if (!_isDesktop) return;
    if (_isPinnedOnTop && _detachedSession != null) {
      _detachedSession!.requestReattach();
      return;
    }

    final posMs = _player.state.position.inMilliseconds;
    final wasPlaying = _player.state.playing;
    final volNorm = _baseVolume.clamp(0.0, 1.0);
    final subUrl =
        _externalSubtitleUrlMap[_currentSubtitleTrack] ??
        widget.localSubtitlePath;

    // Exit OS fullscreen cleanly BEFORE detaching/minimizing so reattaching never sticks in fullscreen
    bool wasOsFullscreen = _isFullscreen;
    try {
      wasOsFullscreen = await windowManager.isFullScreen() || _isFullscreen;
    } catch (_) {}
    if (wasOsFullscreen) {
      if (mounted) {
        setState(() => _isFullscreen = false);
      } else {
        _isFullscreen = false;
      }
      try {
        await windowManager.setFullScreen(false);
        await Future.delayed(const Duration(milliseconds: 90));
      } catch (_) {}
    }

    if (mounted) {
      setState(() => _isDetachingMorph = true);
      try {
        await _detachMorphController.forward(from: 0.0);
      } catch (_) {}
    }

    await _player.pause();
    final roomService = Provider.of<RoomService>(context, listen: false);
    if (roomService.isInParty && roomService.isHost) {
      roomService.sendPause(posMs / 1000.0);
    }

    try {
      final session = await DetachedPlayerService.launchDetachedWindow(
        payloadWithoutPort: DetachedPlayerPayload(
          ipcPort: 0,
          streamUrl: _currentStreamUrl,
          headers: _currentStreamResult?.headers ?? const {},
          title: _currentTitle,
          subtitle: _currentSubtitle,
          positionMs: posMs,
          isPlaying: wasPlaying,
          volume: volNorm,
          volumeBoostPercent: _settingsService?.volumeBoostPercent ?? 100,
          speed: _playbackSpeed,
          subtitleUrl: subUrl,
          mediaId: widget.mediaId,
          episodeId: _currentEpisodeId,
          alwaysOnTop: _settingsService?.alwaysOnTopMiniPlayer ?? true,
          hardwareAccel: _settingsService?.hardwareAccel ?? true,
          audioFilter: _lastAppliedAudioFilter,
        ),
        onReattach: (returnedPosMs, returnedPlaying) async {
          try {
            if (await windowManager.isFullScreen()) {
              await windowManager.setFullScreen(false);
            }
          } catch (_) {}
          await windowManager.restore();
          await windowManager.show();
          await windowManager.focus();
          if (!mounted) return;
          setState(() {
            _isPinnedOnTop = false;
            _isFullscreen = false;
            _detachedSession = null;
            _isDetachingMorph = true;
          });
          try {
            _detachMorphController.value = 1.0;
            await _detachMorphController.reverse();
          } catch (_) {}
          if (mounted) {
            setState(() => _isDetachingMorph = false);
          }
          if (returnedPosMs > 0) {
            await _player.seek(Duration(milliseconds: returnedPosMs));
          }
          if (returnedPlaying) {
            await _player.play();
          }
        },
        onClosed: () {
          if (!mounted) return;
          setState(() {
            _isPinnedOnTop = false;
            _isDetachingMorph = false;
            _detachedSession = null;
          });
        },
      );

      if (!mounted) {
        await session.dispose();
        return;
      }
      setState(() {
        _detachedSession = session;
        _isPinnedOnTop = true;
        _isFullscreen = false;
        _isDetachingMorph = false;
      });
      await windowManager.minimize();
    } catch (e) {
      if (mounted) {
        setState(() => _isDetachingMorph = false);
        AppToast.show(
          context,
          'Failed to launch floating player window: $e',
          type: ToastType.error,
        );
      }
    }
  }

  void _showCastDialog() {
    final searcher = DLNAManager();
    showAppGlassDialog<void>(
      context: context,
      builder: (ctx) {
        final mqSize = MediaQuery.of(ctx).size;
        final bool needsVirtualRotate =
            !_isDesktop &&
            _isFullscreen &&
            !_isNativeMobileLandscape &&
            mqSize.width <= mqSize.height;
        final dialog = Theme(
          data: AppTheme.darkTheme(),
          child: _CastTvDialog(
            searcher: searcher,
            streamUrl: _currentStreamUrl,
            title: _currentTitle,
            onCastStarted: (tvName) {
              _player.pause();
              AppToast.show(
                context,
                'Casting to $tvName',
                type: ToastType.success,
              );
            },
          ),
        );
        return needsVirtualRotate
            ? RotatedBox(quarterTurns: 1, child: dialog)
            : dialog;
      },
    );
  }

  Future<void> _loadServerAndStream(
    Server srv, {
    bool isAutoFailover = false,
    bool isManualSwitch = false,
  }) async {
    _bufferingWatchdog?.cancel();
    final wasOffline = _isOffline;
    final prevServer = _currentServer;
    final loadToken = ++_serverLoadToken;
    _failoverDispatchedForLoad = false;
    _userPickedAudioTrack = false;
    _lockedNativeAudioTrackId = null;
    _lockedNativeAudioTrackLang = null;
    _lockedNativeAudioTrackTitle = null;
    setState(() {
      if (isManualSwitch) {
        _isAutoServerMode = false;
      }
      _currentServer = srv;
      _serverStatuses[srv.id] = ServerStateStatus.loading;
    });

    try {
      final detailed = await ApiService().getSourcesDetailed(
        srv.id,
        title: _currentTitle,
      );
      if (!mounted || loadToken != _serverLoadToken) return;
      final res = detailed.result;
      if (res == null || res.sources.isEmpty) {
        _lastResolveError =
            detailed.error ?? 'Server returned 0 playable stream sources.';
        throw Exception(_lastResolveError);
      }

      final preferredQuality = _settingsService?.defaultQuality ?? 'Auto';
      final src = pickPreferredQualitySource(res.sources, preferredQuality);

      if (mounted) {
        setState(() {
          _lastResolveError = null;
          _serverStatuses[srv.id] = ServerStateStatus.active;
          _currentStreamUrl = src.url;
          _currentQuality = src.quality;
          _currentStreamResult = res;
        });

        await _openMediaPreservingSession(src.url, headers: res.headers);
        if (!mounted || loadToken != _serverLoadToken) return;
        _autoSelectLanguageAudio(srv);
        if (_isSeries) {
          LocalStoreService().saveSeriesPrefs(
            _currentMediaId,
            serverId: srv.id,
            serverName: res.provider ?? srv.name,
            isAutoMode: _isAutoServerMode,
          );
        }

        // Smart two-tier server behavior: sync room-wide if permitted, else keep as local ISP fallback!
        if (isManualSwitch && mounted) {
          final roomService = Provider.of<RoomService>(context, listen: false);
          if (roomService.isInParty && _isPartySynced) {
            final perms = roomService.effectivePlaybackPermissions(
              isPartySynced: true,
            );
            if (perms.canChangeSource) {
              roomService.sendChangeMedia(
                widget.mediaId,
                _currentTitle,
                src.url,
                _currentEpisodeId ?? widget.episodeId ?? '',
                headers: res.headers,
                serverId: srv.id,
                serverName: res.provider ?? srv.name,
                position: _lastKnownPlaybackPosition.inMilliseconds / 1000.0,
                isSourceSwitchOnly: true,
              );
            } else {
              // Keep timestamp synced to the party on their own local fallback mirror!
              final targetSec = roomService.currentPosition;
              if (targetSec > 1.0) {
                await _player.seek(
                  Duration(milliseconds: (targetSec * 1000).round()),
                );
              }
              if (mounted) {
                AppToast.show(
                  context,
                  'Switched your local mirror to ${srv.name} (timestamp stays synced)',
                  type: ToastType.info,
                  duration: const Duration(seconds: 3),
                );
              }
            }
          }
        }

        _saveWatchHistorySnapshot();
        AppToast.show(
          context,
          'Connected to ${srv.name} (${srv.audio ?? srv.flag ?? "Stream Active"})',
          type: ToastType.success,
        );
      }
    } catch (e) {
      if (mounted && loadToken == _serverLoadToken) {
        if (wasOffline) {
          setState(() {
            _currentServer = prevServer;
            _serverStatuses[srv.id] = ServerStateStatus.failed;
          });
          AppToast.show(
            context,
            '${srv.name} unavailable right now. Continuing offline playback.',
            type: ToastType.warning,
          );
          return;
        }
        setState(() {
          _lastResolveError ??= e.toString().replaceFirst('Exception: ', '');
          _serverStatuses[srv.id] = ServerStateStatus.failed;
        });
        _autoFetchNextSource(srv);
      }
    }
  }

  void _autoFetchNextSource(Server failedServer) {
    if (_failoverDispatchedForLoad || _isSwitchingSource) return;
    _failoverDispatchedForLoad = true;
    final idx = _availableServers.indexWhere((s) => s.id == failedServer.id);
    if (idx != -1 && idx + 1 < _availableServers.length) {
      final nextServer = _availableServers[idx + 1];
      AppToast.show(
        context,
        '${failedServer.name} unavailable. Auto-switching to ${nextServer.name}...',
        type: ToastType.warning,
        duration: const Duration(seconds: 3),
      );
      _loadServerAndStream(nextServer, isAutoFailover: true);
    } else {
      final errDetail =
          _lastResolveError != null && _lastResolveError!.isNotEmpty
          ? 'All sources failed: $_lastResolveError'
          : 'All stream sources exhausted for "$_currentTitle".';
      AppToast.show(
        context,
        errDetail,
        type: ToastType.error,
        duration: const Duration(seconds: 6),
      );
    }
  }

  void _autoSelectLanguageAudio(Server srv) {
    final idLower = srv.id.toLowerCase();
    final nameLower = srv.name.toLowerCase();
    final audioLower = (srv.audio ?? '').toLowerCase();

    String? targetLang;
    if (idLower.contains('dub-tl') ||
        nameLower.contains('tagalog') ||
        nameLower.contains('filipino') ||
        audioLower.contains('tagalog') ||
        audioLower.contains('filipino')) {
      targetLang = 'tl';
    } else if (idLower.contains('dub-ko') ||
        nameLower.contains('korean') ||
        audioLower.contains('korean')) {
      targetLang = 'ko';
    } else if (idLower.contains('dub-th') ||
        nameLower.contains('thai') ||
        audioLower.contains('thai')) {
      targetLang = 'th';
    } else if (idLower.contains('dub-zh') ||
        nameLower.contains('chinese') ||
        nameLower.contains('mandarin') ||
        audioLower.contains('chinese') ||
        audioLower.contains('mandarin')) {
      targetLang = 'zh';
    } else if (idLower.contains('dub-id') ||
        nameLower.contains('indonesian') ||
        audioLower.contains('indonesian')) {
      targetLang = 'id';
    } else if (idLower.contains('dub-vi') ||
        nameLower.contains('vietnamese') ||
        audioLower.contains('vietnamese')) {
      targetLang = 'vi';
    } else if (idLower.contains('dub-ms') ||
        nameLower.contains('malay') ||
        audioLower.contains('malay')) {
      targetLang = 'ms';
    } else if (idLower.contains('dub-en') ||
        audioLower.contains('english audio')) {
      targetLang = 'en';
    } else if (idLower.contains('dub-de') ||
        nameLower.contains('killjoy') ||
        audioLower.contains('german')) {
      targetLang = 'de';
    } else if (idLower.contains('dub-hi') ||
        nameLower.contains('fade') ||
        audioLower.contains('hindi')) {
      targetLang = 'hi';
    } else if (idLower.contains('dub-es') ||
        nameLower.contains('omen') ||
        audioLower.contains('spanish')) {
      targetLang = 'es';
    } else if (idLower.contains('dub-pt') ||
        nameLower.contains('raze') ||
        audioLower.contains('portuguese')) {
      targetLang = 'pt';
    } else if (idLower.contains('dub-fr') ||
        nameLower.contains('chamber') ||
        audioLower.contains('french')) {
      targetLang = 'fr';
    } else if (idLower.contains('dub-ja') ||
        nameLower.contains('jett') ||
        audioLower.contains('japanese')) {
      targetLang = 'ja';
    } else if (idLower.contains('dub-it') || audioLower.contains('italian')) {
      targetLang = 'it';
    }

    if (targetLang != null) {
      final tracks = _player.state.tracks.audio;
      for (final t in tracks) {
        final lang = (t.language ?? '').toLowerCase();
        final title = (t.title ?? '').toLowerCase();
        if (lang.contains(targetLang) || title.contains(targetLang)) {
          _player.setAudioTrack(t);
          break;
        }
      }
    }
  }

  static String? normalizeSubtitleToWebVtt(String raw) {
    var cleaned = raw
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final trimmed = cleaned.trim();
    if (trimmed.isEmpty) return null;
    final sample = trimmed.length > 600
        ? trimmed.substring(0, 600).toLowerCase()
        : trimmed.toLowerCase();
    if (sample.startsWith('<!doctype') ||
        sample.startsWith('<html') ||
        sample.contains('<head>') ||
        sample.contains('<body>') ||
        sample.contains('just a moment')) {
      return null;
    }
    if (!trimmed.contains('-->')) return null;

    final reSRT = RegExp(r'(\d{1,2}):(\d{2}):(\d{2})[,.](\d{3})');
    cleaned = cleaned.replaceAllMapped(reSRT, (m) {
      final hh = m[1]!.padLeft(2, '0');
      return '$hh:${m[2]}:${m[3]}.${m[4]}';
    });
    if (cleaned.trimLeft().startsWith('WEBVTT')) {
      return cleaned;
    }
    return 'WEBVTT\n\n${cleaned.trimLeft()}';
  }

  Future<void> _refreshActiveSubtitleCueImmediately() async {
    if (!mounted || _player.platform is! NativePlayer) return;
    final np = _player.platform as NativePlayer;
    final baseDelay =
        _settingsService?.subtitleDelaySeconds ?? _lastAppliedSubDelay;
    try {
      await np.setProperty('sub-visibility', 'yes');
      await np.setProperty('sub-delay', (baseDelay + 0.002).toStringAsFixed(3));
      Future.delayed(const Duration(milliseconds: 35), () {
        if (!mounted || _player.platform is! NativePlayer) return;
        try {
          np.setProperty('sub-delay', baseDelay.toStringAsFixed(2));
        } catch (_) {}
      });
    } catch (_) {}
  }

  Future<void> _applyUploadedSubtitle(
    String fileName,
    String content, {
    bool silent = false,
  }) async {
    try {
      final formattedContent = normalizeSubtitleToWebVtt(content);
      if (formattedContent == null) {
        if (mounted && !silent) {
          AppToast.show(
            context,
            'Selected file has no valid subtitle timing cues',
            type: ToastType.warning,
          );
        }
        return;
      }
      await _player.setSubtitleTrack(
        SubtitleTrack.data(
          formattedContent,
          title: fileName,
          language: 'Custom',
        ),
      );
      await _refreshActiveSubtitleCueImmediately();
      if (mounted) {
        setState(() {
          _uploadedSubName = fileName;
          _uploadedSubContent = content;
          _activeOnlineSubtitle = null;
          _currentSubtitleTrack = fileName;
          _lastActiveSubtitleTrack = fileName;
          if (!_availableSubtitles.contains(fileName)) {
            _availableSubtitles.add(fileName);
          }
        });
        if (!silent) {
          AppToast.show(
            context,
            'Subtitle applied: $fileName',
            type: ToastType.success,
          );
        }
      }
    } catch (e) {
      if (mounted && !silent) {
        AppToast.show(
          context,
          'Failed to apply uploaded subtitle',
          type: ToastType.error,
        );
      }
    }
  }

  Future<void> _selectOnlineSubtitle(
    models.SubtitleTrack item, {
    bool silent = false,
  }) async {
    String label = item.lang.trim();
    if (label.isEmpty) label = 'External Subtitle';
    if (_availableSubtitles.contains(label) &&
        !_externalSubtitleUrlMap.containsKey(label)) {
      label = '$label (Online)';
    }

    String fetchUrl = item.url.trim();
    if (fetchUrl.startsWith('/')) {
      final base = ApiService().baseUrl;
      fetchUrl = '$base$fetchUrl';
    }

    try {
      final dio = Dio();
      final streamHeaders = _currentStreamResult?.headers;
      final reqHeaders = <String, String>{
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
        if (streamHeaders != null) ...streamHeaders,
      };
      final resp = await dio.get<String>(
        fetchUrl,
        options: Options(
          headers: reqHeaders,
          responseType: ResponseType.plain,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 15),
        ),
      );

      final normalized = resp.data != null
          ? normalizeSubtitleToWebVtt(resp.data!)
          : null;
      if (normalized == null) {
        throw Exception('Upstream returned invalid or empty subtitle file');
      }

      await _player.setSubtitleTrack(
        SubtitleTrack.data(normalized, title: label, language: label),
      );
      await _refreshActiveSubtitleCueImmediately();
      if (mounted) {
        setState(() {
          _activeOnlineSubtitle = item;
          _uploadedSubName = null;
          _uploadedSubContent = null;
          _currentSubtitleTrack = label;
          _lastActiveSubtitleTrack = label;
          _externalSubtitleUrlMap[label] = item.url.trim();
          if (!_availableSubtitles.contains(label)) {
            _availableSubtitles.add(label);
          }
        });
        _saveWatchHistorySnapshot(
          explicitSubtitleTrack: label,
          explicitSubtitleUrl: item.url.trim(),
        );
        if (!silent) {
          AppToast.show(
            context,
            'Subtitles loaded: $label',
            type: ToastType.success,
          );
        }
      }
      return;
    } catch (e) {
      if (mounted && !silent) {
        AppToast.show(
          context,
          'Subtitle unavailable on that mirror — try another track',
          type: ToastType.warning,
        );
      }
      if (!silent) rethrow;
    }
  }

  String _formatAudioTrackName(AudioTrack track, int index, int total) {
    final title = track.title?.trim() ?? '';
    final lang = track.language?.trim().toLowerCase() ?? '';

    if (title.isNotEmpty && !title.toLowerCase().startsWith('track')) {
      return total > 1 ? '$title (Track ${index + 1})' : title;
    }

    String langName = 'Track ${index + 1}';
    if (lang == 'en' || lang == 'eng') {
      langName = 'English';
    } else if (lang == 'zh' ||
        lang == 'zho' ||
        lang == 'chi' ||
        lang == 'yue') {
      langName = 'Chinese / Cantonese';
    } else if (lang == 'ja' || lang == 'jpn') {
      langName = 'Japanese';
    } else if (lang == 'ko' || lang == 'kor') {
      langName = 'Korean';
    } else if (lang == 'es' || lang == 'spa') {
      langName = 'Spanish';
    } else if (lang == 'fr' || lang == 'fra' || lang == 'fre') {
      langName = 'French';
    } else if (lang == 'de' || lang == 'deu' || lang == 'ger') {
      langName = 'German';
    } else if (lang == 'it' || lang == 'ita') {
      langName = 'Italian';
    } else if (lang == 'pt' || lang == 'por') {
      langName = 'Portuguese';
    } else if (lang == 'ru' || lang == 'rus') {
      langName = 'Russian';
    } else if (lang == 'hi' || lang == 'hin') {
      langName = 'Hindi';
    } else if (lang == 'tl' || lang == 'fil' || lang == 'tgl') {
      langName = 'Filipino / Tagalog';
    } else if (lang == 'th' || lang == 'tha') {
      langName = 'Thai';
    } else if (lang == 'id' || lang == 'ind') {
      langName = 'Indonesian';
    } else if (lang == 'vi' || lang == 'vie') {
      langName = 'Vietnamese';
    } else if (lang == 'ms' || lang == 'msa' || lang == 'may') {
      langName = 'Malay';
    } else if (lang.isNotEmpty) {
      langName = lang.toUpperCase();
    }

    return total > 1 ? '$langName (Track ${index + 1})' : langName;
  }

  void _refreshAudioTracks() {
    _nativeAudioTrackMap.clear();
    _serverAudioTrackMap.clear();
    _nativeSubtitleTrackMap.clear();
    _externalSubtitleUrlMap.clear();

    final audioList = <String>[];

    // 1. Native player audio streams
    final nativeAudio = _player.state.tracks.audio
        .where((a) => a.id != 'no')
        .toList();
    for (int i = 0; i < nativeAudio.length; i++) {
      final a = nativeAudio[i];
      final label = _formatAudioTrackName(a, i, nativeAudio.length);
      _nativeAudioTrackMap[label] = a;
      if (!audioList.contains(label)) {
        audioList.add(label);
      }
    }

    // Enforce native originalLanguage or English default instead of accidental Indian dub
    if (nativeAudio.length > 1 &&
        !_userPickedAudioTrack &&
        !(_currentServer?.id.toLowerCase().contains('-srv-dub-') ?? false)) {
      final origLang =
          (widget.originalLanguage ?? _details?.originalLanguage ?? '')
              .trim()
              .toLowerCase();
      final isOrigIndian = {
        'hi',
        'ta',
        'te',
        'ml',
        'kn',
        'mr',
        'bn',
        'pa',
        'gu',
      }.contains(origLang);
      bool matchesCode(AudioTrack t, String code) {
        final c = code.trim().toLowerCase();
        if (c.isEmpty) return false;
        final l = (t.language ?? '').trim().toLowerCase();
        final tt = (t.title ?? '').trim().toLowerCase();
        if (c == 'en') {
          return l == 'en' ||
              l == 'eng' ||
              tt.contains('english') ||
              tt == 'orig' ||
              tt.contains('original');
        }
        return l == c || l.startsWith(c) || tt.contains(c);
      }

      bool isIndianTrack(AudioTrack t) {
        final l = (t.language ?? '').trim().toLowerCase();
        final tt = (t.title ?? '').trim().toLowerCase();
        for (final ind in [
          'hi',
          'hin',
          'hindi',
          'ta',
          'tamil',
          'te',
          'telugu',
          'ml',
          'malayalam',
          'kn',
          'kannada',
        ]) {
          if (l == ind || tt == ind || (ind.length >= 4 && tt.contains(ind)))
            return true;
        }
        return false;
      }

      AudioTrack? preferredNative;
      if (origLang.isNotEmpty) {
        for (final t in nativeAudio) {
          if (matchesCode(t, origLang)) {
            preferredNative = t;
            break;
          }
        }
      }
      if (preferredNative == null) {
        for (final t in nativeAudio) {
          if (matchesCode(t, 'en')) {
            preferredNative = t;
            break;
          }
        }
      }
      if (preferredNative == null && !isOrigIndian) {
        for (final t in nativeAudio) {
          if (!isIndianTrack(t)) {
            preferredNative = t;
            break;
          }
        }
      }

      final activeNative = _player.state.track.audio;
      if (preferredNative != null && activeNative.id != preferredNative.id) {
        if ((isIndianTrack(activeNative) && !isOrigIndian) ||
            (!matchesCode(activeNative, origLang) &&
                !matchesCode(activeNative, 'en'))) {
          _applyLockedNativeAudio(preferredNative);
          final pickedIdx = nativeAudio.indexOf(preferredNative);
          if (pickedIdx >= 0) {
            _currentAudioTrack = _formatAudioTrackName(
              preferredNative,
              pickedIdx,
              nativeAudio.length,
            );
          }
        }
      }
    } else if (_userPickedAudioTrack &&
        _lockedNativeAudioTrackId != null &&
        nativeAudio.isNotEmpty) {
      final locked = _findLockedNativeAudioTrack();
      if (locked != null) {
        final activeNative = _player.state.track.audio;
        if (activeNative.id != locked.id) {
          _applyLockedNativeAudio(locked);
        }
        final lockedIdx = nativeAudio.indexOf(locked);
        if (lockedIdx >= 0) {
          _currentAudioTrack = _formatAudioTrackName(
            locked,
            lockedIdx,
            nativeAudio.length,
          );
        }
      }
    }

    // 2. Alternative server audio feeds (e.g. anime dubs/subs + language dub servers)
    bool hasSubServer = false;
    bool hasDubServer = false;
    for (final s in _availableServers) {
      final up = s.name.toUpperCase();
      final idLower = s.id.toLowerCase();
      if (up.contains('[DUB]') && !hasDubServer) {
        hasDubServer = true;
        const dubLabel = '[DUB] English Dub (Server)';
        _serverAudioTrackMap[dubLabel] = s;
        if (!audioList.contains(dubLabel)) audioList.add(dubLabel);
      } else if (up.contains('[SUB]') && !hasSubServer) {
        hasSubServer = true;
        final subLabel = _isAnime
            ? '[SUB] Japanese Audio (Server)'
            : '[SUB] Original Audio (Server)';
        _serverAudioTrackMap[subLabel] = s;
        if (!audioList.contains(subLabel)) audioList.add(subLabel);
      } else if (idLower.contains('-srv-dub-')) {
        final cleanName = s.name.trim();
        final dubLabel = cleanName.toLowerCase().contains('dub')
            ? cleanName
            : '$cleanName (Dub)';
        if (!_serverAudioTrackMap.containsKey(dubLabel)) {
          _serverAudioTrackMap[dubLabel] = s;
          if (!audioList.contains(dubLabel)) audioList.add(dubLabel);
        }
      }
    }

    if (audioList.isEmpty) {
      audioList.add('Default');
    }

    // 3. Subtitles
    final subList = <String>['Off'];

    // Native embedded subtitle tracks
    final nativeSubs = _player.state.tracks.subtitle
        .where((s) => s.id != 'no')
        .toList();
    for (int i = 0; i < nativeSubs.length; i++) {
      final s = nativeSubs[i];
      String label = s.title?.trim() ?? '';
      if (label.isEmpty) {
        final lang = s.language?.trim().toLowerCase() ?? '';
        if (lang == 'en' || lang == 'eng') {
          label = 'English (Embedded)';
        } else if (lang.isNotEmpty) {
          label = '${lang.toUpperCase()} (Embedded)';
        } else {
          label = 'Subtitle ${i + 1} (Embedded)';
        }
      }
      _nativeSubtitleTrackMap[label] = s;
      if (!subList.contains(label)) subList.add(label);
    }

    // External WebVTT / SRT subtitles from stream result
    if (_currentStreamResult != null) {
      for (final extSub in _currentStreamResult!.subtitles) {
        if (extSub.url.trim().isEmpty || extSub.lang.toLowerCase() == 'off')
          continue;
        String label = extSub.lang.trim();
        if (subList.contains(label)) {
          label = '$label (External)';
        }
        _externalSubtitleUrlMap[label] = extSub.url.trim();
        if (!subList.contains(label)) {
          subList.add(label);
        }
      }
    }

    setState(() {
      _availableAudioTracks = audioList;
      _availableSubtitles = subList;
      final activeSrv = _currentServer;
      if (_currentAudioTrack == 'Default' &&
          activeSrv != null &&
          activeSrv.id.toLowerCase().contains('-srv-dub-')) {
        final cleanName = activeSrv.name.trim();
        final dubLabel = cleanName.toLowerCase().contains('dub')
            ? cleanName
            : '$cleanName (Dub)';
        if (_availableAudioTracks.contains(dubLabel)) {
          _currentAudioTrack = dubLabel;
        }
      }
      if ((_currentAudioTrack == 'Default' ||
              !_availableAudioTracks.contains(_currentAudioTrack)) &&
          audioList.isNotEmpty) {
        final activeNativeId = _player.state.track.audio.id;
        String? matchedLabel;
        for (final entry in _nativeAudioTrackMap.entries) {
          if (entry.value.id == activeNativeId) {
            matchedLabel = entry.key;
            break;
          }
        }
        _currentAudioTrack = matchedLabel ?? audioList.first;
      }
    });
    _tryApplyPendingResumeSubtitle();
  }

  AudioTrack? _findLockedNativeAudioTrack() {
    final tracks = _player.state.tracks.audio
        .where((a) => a.id != 'no')
        .toList();
    if (tracks.isEmpty) return null;
    if (_lockedNativeAudioTrackId != null &&
        _lockedNativeAudioTrackId!.isNotEmpty) {
      for (final t in tracks) {
        if (t.id == _lockedNativeAudioTrackId) return t;
      }
    }
    if (_lockedNativeAudioTrackTitle != null &&
        _lockedNativeAudioTrackTitle!.trim().isNotEmpty) {
      final wantTitle = _lockedNativeAudioTrackTitle!.trim().toLowerCase();
      for (final t in tracks) {
        if ((t.title ?? '').trim().toLowerCase() == wantTitle) return t;
      }
    }
    if (_lockedNativeAudioTrackLang != null &&
        _lockedNativeAudioTrackLang!.trim().isNotEmpty) {
      final wantLang = _lockedNativeAudioTrackLang!.trim().toLowerCase();
      for (final t in tracks) {
        if ((t.language ?? '').trim().toLowerCase() == wantLang) return t;
      }
    }
    return null;
  }

  void _applyLockedNativeAudio(AudioTrack track) {
    unawaited(_player.setAudioTrack(track));
    if (_player.platform is NativePlayer) {
      try {
        unawaited(
          (_player.platform as NativePlayer).setProperty('aid', track.id),
        );
      } catch (_) {}
    }
  }

  Future<void> _loadSeriesData() async {
    if (widget.mediaId.isEmpty) return;
    setState(() => _loadingEpisodes = true);
    try {
      if (_details == null) {
        final d = await ApiService().getDetails(widget.mediaId);
        if (d != null && mounted) {
          setState(() {
            _details = d;
            if (d.poster.trim().isNotEmpty) {
              _currentPoster = d.poster.trim();
            }
            if (d.seasons != null && d.seasons!.isNotEmpty) {
              _availableSeasons = d.seasons!;
            }
          });
          _refreshAudioTracks();
        }
      }
      final eps = await ApiService().getEpisodes(
        widget.mediaId,
        season: _selectedSeason,
      );
      if (mounted) {
        setState(() {
          _episodes = eps;
          _loadingEpisodes = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingEpisodes = false);
    }
  }

  Future<void> _loadRecommended() async {
    try {
      final items = await ApiService().getRecommendations(widget.mediaId);
      if (mounted) {
        setState(() {
          _recommended = items.where((m) => m.id != widget.mediaId).toList();
        });
      }
    } catch (_) {}
  }

  Future<void> _selectEpisode(Episode ep) async {
    if (_currentEpisodeId == ep.id) return;

    final roomService = Provider.of<RoomService>(context, listen: false);
    final preferOffline = _settingsService?.preferOfflineDownloads ?? true;
    final dlSvc = _tryDownloadService(context, listen: false);
    if (preferOffline && !roomService.isInParty && dlSvc != null) {
      final offlineTask = dlSvc.findCompleted(
        _currentMediaId,
        episodeId: ep.id,
      );
      if (offlineTask != null && offlineTask.localVideoPath != null) {
        _resetPerFilmSessionState();
        setState(() {
          _currentTitle = widget.title;
          _currentSubtitle = ep.title.isNotEmpty
              ? ep.title
              : 'Episode ${ep.number}';
          _currentEpisodeId = ep.id;
          _currentStreamUrl = offlineTask.localVideoPath!;
          _currentQuality = offlineTask.resolvedQuality.isNotEmpty
              ? offlineTask.resolvedQuality
              : 'Offline';
          _currentStreamResult = null;
        });
        await _openMedia(offlineTask.localVideoPath!);
        _refreshNativeChapters();
        _loadSkipTimes();
        if (offlineTask.localSubtitlePath != null &&
            offlineTask.localSubtitlePath!.isNotEmpty) {
          try {
            final subFile = File(offlineTask.localSubtitlePath!);
            if (await subFile.exists()) {
              final content = await subFile.readAsString();
              if (content.trim().isNotEmpty && mounted) {
                await _applyUploadedSubtitle(
                  'Offline Subtitles',
                  content,
                  silent: true,
                );
              }
            }
          } catch (_) {}
        }
        if (mounted) {
          AppToast.show(
            context,
            'Playing offline download',
            type: ToastType.success,
          );
        }
        return;
      }
    }

    AppToast.show(
      context,
      'Loading ${ep.title.isNotEmpty ? ep.title : "Episode ${ep.number}"}...',
      type: ToastType.info,
      duration: const Duration(seconds: 2),
    );

    try {
      final servers = await ApiService().getServers(
        ep.id,
        title: _currentTitle,
      );
      if (servers.isEmpty) {
        throw Exception('No streaming servers available for this episode.');
      }

      final seriesPrefs = LocalStoreService().getSeriesPrefs(_currentMediaId);
      final effectiveAuto = seriesPrefs != null
          ? seriesPrefs.isAutoMode
          : _isAutoServerMode;
      final preferredServerName =
          (_currentServer?.name ?? seriesPrefs?.serverName ?? '')
              .trim()
              .toLowerCase();
      final preferredServerId =
          (_currentServer?.id ?? seriesPrefs?.serverId ?? '').trim();
      final preferredSrvSuffix = preferredServerId.contains('-srv-')
          ? preferredServerId.split('-srv-').last
          : '';
      final savedAudio = seriesPrefs?.audioTrack ?? _currentAudioTrack;
      final savedSub = seriesPrefs?.subtitleTrack ?? _currentSubtitleTrack;
      final savedSpeed = seriesPrefs?.playbackSpeed ?? _playbackSpeed;

      final wantsDub = savedAudio.toUpperCase().contains('[DUB]');
      Server? matchedSrv;
      if (!effectiveAuto &&
          (preferredServerName.isNotEmpty || preferredSrvSuffix.isNotEmpty)) {
        for (final s in servers) {
          final sName = s.name.trim().toLowerCase();
          final sSuffix = s.id.contains('-srv-')
              ? s.id.split('-srv-').last
              : '';
          if (preferredSrvSuffix.isNotEmpty && sSuffix == preferredSrvSuffix) {
            matchedSrv = s;
            break;
          }
          if (preferredServerName.isNotEmpty &&
              (sName == preferredServerName ||
                  sName.contains(preferredServerName) ||
                  preferredServerName.contains(sName))) {
            matchedSrv = s;
            break;
          }
        }
      }
      Server srv = matchedSrv ?? servers.first;
      if (matchedSrv == null) {
        if (wantsDub) {
          srv = servers.firstWhere(
            (s) => s.name.toUpperCase().contains('[DUB]'),
            orElse: () => servers.first,
          );
        } else {
          srv = servers.firstWhere(
            (s) => s.name.toUpperCase().contains('[SUB]'),
            orElse: () => servers.first,
          );
        }
      }

      final streamRes = await ApiService().getSources(
        srv.id,
        title: _currentTitle,
      );
      if (streamRes == null || streamRes.sources.isEmpty) {
        throw Exception('Episode stream could not be resolved.');
      }

      final preferredQuality = _settingsService?.defaultQuality ?? 'Auto';
      final src = pickPreferredQualitySource(
        streamRes.sources,
        preferredQuality,
      );
      if (mounted) {
        _resetPerFilmSessionState(isSameSeries: true);
        _currentServer = srv;
        _isAutoServerMode = effectiveAuto;
        _playbackSpeed = savedSpeed;
        if (savedSub.isNotEmpty && savedSub != 'Off') {
          _pendingResumeSubtitleTrack = savedSub;
          _appliedInitialResumeSubtitle = false;
        }
        setState(() {
          _currentTitle = widget.title;
          _currentSubtitle = ep.title.isNotEmpty
              ? ep.title
              : 'Episode ${ep.number}';
          _currentEpisodeId = ep.id;
          _currentStreamUrl = src.url;
          _currentQuality = src.quality;
          _currentStreamResult = streamRes;
        });
        if (roomService.isInParty && _isPartySynced) {
          final perms = roomService.effectivePlaybackPermissions(
            isPartySynced: true,
          );
          if (perms.canChangeEpisode) {
            roomService.sendChangeMedia(
              _currentMediaId,
              _currentTitle,
              src.url,
              ep.id,
              headers: streamRes.headers,
              serverId: srv.id,
              serverName: streamRes.provider ?? srv.name,
              position: 0.0,
              isSameSeriesEpisode: true,
            );
          } else {
            setState(() => _isPartySynced = false);
            roomService.syncedStreamOwnerId = roomService.currentUserId;
            AppToast.show(
              context,
              'Switched to Solo Watch-Along for Episode ${ep.number}',
              type: ToastType.info,
              duration: const Duration(seconds: 3),
            );
          }
        }
        await _openMedia(src.url, headers: streamRes.headers);
        if (savedSpeed != 1.0) {
          await _player.setRate(savedSpeed);
        }
        _loadAvailableServers();
        _loadSkipTimes();
        _refreshNativeChapters();
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          'Failed to play episode: ${e.toString()}',
          type: ToastType.error,
        );
      }
    }
  }

  void _initRoomAndSync() {
    final roomService = Provider.of<RoomService>(context, listen: false);
    final localStore = Provider.of<LocalStoreService>(context, listen: false);

    roomService.currentPlaybackSecondsProvider = () =>
        _player.state.position.inMilliseconds / 1000.0;
    roomService.onJumpToTimestampRequested = (sec) {
      if (mounted) {
        _seek(Duration(milliseconds: (sec * 1000).round()));
      }
    };
    roomService.onSpeedChangedReceived = (spd) {
      if (!mounted || !_isPartySynced) return;
      setState(() => _playbackSpeed = spd);
      _player.setRate(spd);
    };
    roomService.onBufferWaitHoldChanged = (holding, waitingOn) {
      if (!mounted || !_isPartySynced) return;
      if (holding) {
        _wasPlayingBeforeBufferHold = _player.state.playing;
        if (_wasPlayingBeforeBufferHold) _player.pause();
        setState(() {});
      } else {
        if (_wasPlayingBeforeBufferHold ||
            (roomService.state?.isPlaying ?? false)) {
          _player.play();
        }
        setState(() {});
      }
    };
    roomService.onReadyCheckStateChanged =
        (holding, readyCount, expectedCount) {
          if (!mounted || !_isPartySynced) return;
          if (holding) {
            if (_player.state.playing) _player.pause();
          } else if (roomService.state?.isPlaying ?? true) {
            _player.play();
          }
          setState(() {});
        };
    _prevOnKickedFromRoom = roomService.onKickedFromRoom;
    roomService.onKickedFromRoom = () {
      if (!mounted) {
        _prevOnKickedFromRoom?.call();
        return;
      }
      setState(() => _isPartySynced = false);
      AppToast.show(
        context,
        'You were removed from the Watch Party',
        type: ToastType.warning,
      );
    };
    _prevOnJoinMemberStreamRequested = roomService.onJoinMemberStreamRequested;
    roomService.onJoinMemberStreamRequested = (stream) async {
      if (!mounted) {
        _prevOnJoinMemberStreamRequested?.call(stream);
        return;
      }
      setState(() {
        _isPartySynced = true;
        _currentMediaId = stream.mediaId;
        _currentTitle = stream.title;
        _currentEpisodeId = stream.episodeId;
        _currentStreamUrl = stream.streamUrl;
        if (stream.serverId != null && stream.serverId!.isNotEmpty) {
          _currentServer = Server(
            id: stream.serverId!,
            name: stream.serverName ?? 'Synced Server',
          );
        }
      });
      _isApplyingRemoteMediaChange = true;
      try {
        await _openMedia(
          stream.streamUrl,
          headers: stream.headers,
          start: Duration(
            milliseconds: (stream.positionSeconds * 1000).round(),
          ),
        );
      } finally {
        _isApplyingRemoteMediaChange = false;
      }
    };

    if (_currentRoomCode != null &&
        _currentRoomCode!.isNotEmpty &&
        !roomService.isConnected) {
      roomService.connect(
        roomId: _currentRoomCode!,
        userId: localStore.peerId,
        username: localStore.username,
      );
      _isChatOpen = true;
    }

    // If host enters player synced and room is already connected, broadcast media immediately!
    if (roomService.isInParty &&
        _isPartySynced &&
        roomService.isHost &&
        _currentStreamUrl.isNotEmpty) {
      roomService.sendChangeMedia(
        widget.mediaId,
        _currentTitle,
        _currentStreamUrl,
        _currentEpisodeId ?? widget.episodeId ?? '',
        headers: widget.streamResult?.headers,
        serverId: _currentServer?.id ?? widget.initialServerId,
        serverName: _currentStreamResult?.provider ?? _currentServer?.name,
        position: _player.state.position.inMilliseconds / 1000.0,
      );
    }

    // Handlers for incoming sync events (respecting _isPartySynced)
    roomService.onRoomStateReceived = (roomState) {
      if (!mounted || !_isPartySynced) return;
      if (roomState.serverId != null &&
          roomState.serverId!.isNotEmpty &&
          _currentServer?.id != roomState.serverId) {
        final matched = _availableServers
            .where((s) => s.id == roomState.serverId)
            .toList();
        _currentServer = matched.isNotEmpty
            ? matched.first
            : Server(
                id: roomState.serverId!,
                name: roomState.serverName ?? 'Synced Server',
              );
      }
      if (roomState.streamUrl.isNotEmpty &&
          roomState.streamUrl != _currentStreamUrl) {
        setState(() {
          _currentTitle = roomState.title;
          _currentStreamUrl = roomState.streamUrl;
          _isAutoServerMode = false;
        });
        _player.stop();
        _player.open(
          Media(roomState.streamUrl, httpHeaders: roomState.headers),
        );
      }
      final currentPos = roomState.currentPosition;
      if (currentPos > 0) {
        final target = Duration(milliseconds: (currentPos * 1000).toInt());
        _player.seek(target);
      }
      if (roomState.isPlaying) {
        _player.play();
      } else {
        _player.pause();
      }
    };

    roomService.onPlayReceived = (position, executeAtMs) {
      if (!mounted || !_isPartySynced) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      final delay = executeAtMs - now;
      if (delay > 0) {
        Future.delayed(Duration(milliseconds: delay), () {
          if (mounted && _isPartySynced) {
            _player.seek(Duration(milliseconds: (position * 1000).toInt()));
            _player.play();
          }
        });
      } else {
        _player.seek(Duration(milliseconds: (position * 1000).toInt()));
        _player.play();
      }
    };

    roomService.onPauseReceived = (position) {
      if (!mounted || !_isPartySynced) return;
      _player.seek(Duration(milliseconds: (position * 1000).toInt()));
      _player.pause();
    };

    roomService.onSeekReceived = (position, executeAtMs) {
      if (!mounted || !_isPartySynced) return;
      _player.seek(Duration(milliseconds: (position * 1000).toInt()));
    };

    roomService.onMediaChangedReceived =
        (
          mediaId,
          title,
          streamUrl, {
          String? serverId,
          String? serverName,
          double? position,
          String? episodeId,
        }) async {
          if (!mounted || !_isPartySynced) return;
          final bool isSameMediaServerSwitch = mediaId == _currentMediaId;
          Server? nextSrv;
          if (serverId != null && serverId.isNotEmpty) {
            final matched = _availableServers
                .where((s) => s.id == serverId)
                .toList();
            nextSrv = matched.isNotEmpty
                ? matched.first
                : Server(
                    id: serverId,
                    name: (serverName != null && serverName.isNotEmpty)
                        ? serverName
                        : 'Synced Server',
                  );
          }
          String resolvedUrl = streamUrl;
          Map<String, String>? headers = roomService.state?.headers;
          setState(() {
            _currentTitle = title;
            _currentStreamUrl = resolvedUrl;
            _isAutoServerMode = false;
            if (nextSrv != null) {
              _currentServer = nextSrv;
              _serverStatuses[nextSrv.id] = ServerStateStatus.active;
            }
          });
          roomService.localActiveMediaId = mediaId;
          _isApplyingRemoteMediaChange = true;
          try {
            Future<void> openTarget(
              String targetUrl,
              Map<String, String>? h,
            ) async {
              if (isSameMediaServerSwitch) {
                if (position != null && position > 0) {
                  _lastKnownPlaybackPosition = Duration(
                    milliseconds: (position * 1000).round(),
                  );
                }
                await _openMediaPreservingSession(targetUrl, headers: h);
              } else {
                await _player.stop();
                await _player.open(
                  Media(
                    targetUrl,
                    httpHeaders: h,
                    start: (position != null && position > 0)
                        ? Duration(milliseconds: (position * 1000).round())
                        : null,
                  ),
                );
                await _player.play();
              }
            }

            try {
              await openTarget(resolvedUrl, headers);
            } catch (_) {
              // Auto re-resolve from synced serverId when host's tokenized URL fails for a peer.
              if (serverId != null && serverId.isNotEmpty) {
                final fresh = await ApiService().getSources(
                  serverId,
                  title: title,
                );
                if (fresh != null && fresh.sources.isNotEmpty) {
                  final picked = pickPreferredQualitySource(
                    fresh.sources,
                    _settingsService?.defaultQuality ?? 'Auto',
                  );
                  resolvedUrl = picked.url;
                  headers = fresh.headers;
                  if (mounted) {
                    setState(() {
                      _currentStreamUrl = resolvedUrl;
                      _currentStreamResult = fresh;
                    });
                  }
                  await openTarget(resolvedUrl, headers);
                }
              }
            }
            if (mounted) {
              AppToast.show(
                context,
                isSameMediaServerSwitch
                    ? 'Party switched source: ${serverName ?? nextSrv?.name ?? 'Synced Server'}'
                    : 'Now playing with party: $title',
                type: ToastType.info,
                duration: const Duration(seconds: 2),
              );
            }
          } finally {
            _isApplyingRemoteMediaChange = false;
          }
        };

    // Continuous Sync Drift Guard + live member activity & stream advertisement
    _syncCheckTimer?.cancel();
    _syncCheckTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      final rs = Provider.of<RoomService>(context, listen: false);
      if (!rs.isConnected || rs.state == null) return;
      final localPos = _player.state.position.inMilliseconds / 1000.0;
      final curEp = _parseCurrentSeasonAndEpisode();
      final mm = (localPos ~/ 60).toString().padLeft(2, '0');
      final ss = (localPos.round() % 60).toString().padLeft(2, '0');
      final shortTitle = _currentTitle.length > 22
          ? '${_currentTitle.substring(0, 22)}…'
          : _currentTitle;
      final statusLabel = _isBuffering
          ? 'Buffering • $shortTitle'
          : (_isSeries
                ? '$shortTitle E${curEp.episode} • $mm:$ss'
                : '$shortTitle • $mm:$ss');
      rs.updateMyActivityStatus(statusLabel);

      final effectiveOwner = _isPartySynced
          ? (rs.syncedStreamOwnerId ?? rs.state!.hostId)
          : rs.currentUserId;
      rs.advertiseMyActiveStream(
        ActiveMemberStream(
          ownerId: rs.currentUserId,
          ownerName: rs.username ?? 'Member',
          mediaId: _currentMediaId,
          title: _currentTitle,
          streamUrl: _currentStreamUrl,
          episodeId: _currentEpisodeId ?? '',
          serverId: _currentServer?.id,
          serverName: _currentStreamResult?.provider ?? _currentServer?.name,
          headers: _currentStreamResult?.headers,
          positionSeconds: localPos,
          isPlaying: _player.state.playing,
          isBuffering: _isBuffering,
          controlMode: rs.mySideStreamControlMode,
        ),
        syncedOwnerId: effectiveOwner,
      );

      // CRITICAL SLOW-NET GUARD: Never seek mpv while buffering, switching source, or holding on buffer-wait!
      if (_isBuffering ||
          _isSwitchingSource ||
          rs.isPausedForBufferWait ||
          rs.isWaitingOnInitialReadyCheck) {
        return;
      }

      final st = rs.state!;
      if (_isPartySynced) {
        final owner = rs.syncedStreamOwnerId ?? st.hostId;
        double targetPos = st.currentPosition;
        bool leaderPlaying = st.isPlaying;
        if (owner != st.hostId) {
          final leader = st.participants.where((p) => p.id == owner).toList();
          if (leader.isNotEmpty && leader.first.activeStream != null) {
            targetPos = leader.first.activeStream!.positionSeconds;
            leaderPlaying = leader.first.activeStream!.isPlaying;
          }
        }
        if (leaderPlaying &&
            owner != rs.currentUserId &&
            !_isSpeedBoostActive) {
          final delta = targetPos - localPos;
          final drift = delta.abs();
          if (drift > 5.0) {
            _player.setRate(_playbackSpeed);
            _player.seek(Duration(milliseconds: (targetPos * 1000).toInt()));
          } else if (drift > 1.1) {
            // Smooth 1.05x / 0.95x catch-up without flushing stream buffer
            _player.setRate(
              delta > 0 ? (_playbackSpeed * 1.05) : (_playbackSpeed * 0.95),
            );
          } else if ((_player.state.rate - _playbackSpeed).abs() > 0.01) {
            _player.setRate(_playbackSpeed);
          }
        }
      }
    });
  }

  void _syncWithParty() {
    final roomService = Provider.of<RoomService>(context, listen: false);
    final room = roomService.state;
    if (room == null || !roomService.isInParty) return;

    setState(() {
      _isPartySynced = true;
    });

    if (room.streamUrl.isNotEmpty && room.streamUrl != _currentStreamUrl) {
      setState(() {
        _currentTitle = room.title;
        _currentStreamUrl = room.streamUrl;
      });
      roomService.localActiveMediaId = room.mediaId;
      final headers = room.headers;
      final media = Media(
        room.streamUrl,
        httpHeaders: (headers != null && headers.isNotEmpty) ? headers : null,
      );
      _player.open(media, play: room.isPlaying);
    } else {
      if (room.isPlaying != _player.state.playing) {
        if (room.isPlaying) {
          _player.play();
        } else {
          _player.pause();
        }
      }
    }

    if (room.currentPosition > 0) {
      _player.seek(
        Duration(milliseconds: (room.currentPosition * 1000).round()),
      );
    }

    AppToast.show(
      context,
      'Synced with watch party playback',
      type: ToastType.success,
      duration: const Duration(seconds: 2),
    );
  }

  void _togglePartySync() {
    setState(() {
      _isPartySynced = !_isPartySynced;
    });

    if (_isPartySynced) {
      _syncWithParty();
    } else {
      AppToast.show(
        context,
        'Watching independently (Party playback unlinked)',
        type: ToastType.warning,
        duration: const Duration(seconds: 2),
      );
    }
  }

  void _refreshQualityOptions() {
    _nativeVideoTrackMap.clear();
    _hlsBitrateTierMap.clear();

    final baseUrl = _currentStreamUrl;
    final rawSources = _currentStreamResult?.sources ?? const <StreamSource>[];
    final nativeVideos = _player.state.tracks.video
        .where((v) => v.id != 'no' && v.id != 'auto')
        .toList();

    final tierByHeight = <int, VideoTrack>{};
    for (final vt in nativeVideos) {
      final h = vt.h ?? 0;
      if (h < 144) continue;
      final bucket = h >= 2000
          ? 2160
          : (h >= 1350
                ? 1440
                : (h >= 960
                      ? 1080
                      : (h >= 640 ? 720 : (h >= 420 ? 480 : 360))));
      final existing = tierByHeight[bucket];
      if (existing == null || (vt.bitrate ?? 0) > (existing.bitrate ?? 0)) {
        tierByHeight[bucket] = vt;
      }
    }

    final opts = <StreamSource>[];
    String? preferredMatch;

    if (tierByHeight.length >= 2) {
      const autoLabel = 'Auto (Adaptive)';
      _nativeVideoTrackMap[autoLabel] = VideoTrack.auto();
      opts.add(StreamSource(url: baseUrl, quality: autoLabel, isM3U8: true));

      final heights = tierByHeight.keys.toList()
        ..sort((a, b) => b.compareTo(a));
      for (final h in heights) {
        final label = h >= 2160
            ? '2160p 4K'
            : (h >= 1440
                  ? '1440p QHD'
                  : (h >= 960
                        ? '1080p HD'
                        : (h >= 640 ? '720p HD' : '${h}p SD')));
        _nativeVideoTrackMap[label] = tierByHeight[h]!;
        opts.add(StreamSource(url: baseUrl, quality: label, isM3U8: true));
      }

      final activeId = _player.state.track.video.id;
      if (activeId == 'auto' || activeId.isEmpty) {
        preferredMatch = autoLabel;
      } else {
        for (final e in _nativeVideoTrackMap.entries) {
          if (e.value.id == activeId) {
            preferredMatch = e.key;
            break;
          }
        }
      }
    } else if (rawSources.length >= 2) {
      opts.addAll(rawSources);
      final exact = rawSources.where((s) => s.quality == _currentQuality);
      preferredMatch = exact.isNotEmpty
          ? exact.first.quality
          : rawSources
                .firstWhere(
                  (s) => s.url == baseUrl,
                  orElse: () => rawSources.first,
                )
                .quality;
    } else if (baseUrl.toLowerCase().contains('.m3u8') ||
        rawSources.any((s) => s.isM3U8)) {
      final baseLabel = rawSources.isNotEmpty
          ? rawSources.first.quality
          : 'Auto (Best)';
      final tiers = <(String, int)>[
        (baseLabel, -1),
        ('720p HD', 2400000),
        ('480p Data Saver', 1100000),
        ('360p Low Data', 600000),
      ];
      for (final t in tiers) {
        _hlsBitrateTierMap[t.$1] = t.$2;
        opts.add(StreamSource(url: baseUrl, quality: t.$1, isM3U8: true));
      }
      preferredMatch = opts.any((o) => o.quality == _currentQuality)
          ? _currentQuality
          : baseLabel;
    } else if (rawSources.isNotEmpty) {
      opts.addAll(rawSources);
      preferredMatch = rawSources.first.quality;
    }

    if (mounted) {
      setState(() {
        _resolvedQualityOptions = opts;
        if (preferredMatch != null && preferredMatch.isNotEmpty) {
          _currentQuality = preferredMatch;
        }
      });
    }
  }

  Future<void> _switchSource(StreamSource source) async {
    if (source.quality == _currentQuality) {
      if (mounted) {
        AppToast.show(
          context,
          'Already playing ${source.quality}',
          type: ToastType.info,
        );
      }
      return;
    }

    if (_nativeVideoTrackMap.containsKey(source.quality)) {
      if (_player.platform is NativePlayer) {
        try {
          await (_player.platform as NativePlayer).setProperty(
            'hls-bitrate',
            'max',
          );
        } catch (_) {}
      }
      await _player.setVideoTrack(_nativeVideoTrackMap[source.quality]!);
      if (mounted) {
        setState(() => _currentQuality = source.quality);
        AppToast.show(
          context,
          'Quality: ${source.quality}',
          type: ToastType.success,
        );
      }
      return;
    }

    if (_hlsBitrateTierMap.containsKey(source.quality)) {
      final bps = _hlsBitrateTierMap[source.quality]!;
      if (_player.platform is NativePlayer) {
        try {
          await (_player.platform as NativePlayer).setProperty(
            'hls-bitrate',
            bps < 0 ? 'max' : bps.toString(),
          );
        } catch (_) {}
      }
      if (mounted) {
        setState(() => _currentQuality = source.quality);
        AppToast.show(
          context,
          'Quality: ${source.quality}',
          type: ToastType.success,
        );
      }
      return;
    }

    setState(() {
      _currentQuality = source.quality;
      _currentStreamUrl = source.url;
    });
    _openMediaPreservingSession(
      source.url,
      headers: _currentStreamResult?.headers,
    );
  }

  Future<void> _switchAudioTrack(String trackLabel) async {
    _userPickedAudioTrack = true;
    setState(() => _currentAudioTrack = trackLabel);
    if (_isSeries) {
      LocalStoreService().saveSeriesPrefs(
        _currentMediaId,
        audioTrack: trackLabel,
      );
    }

    // 1. If it's a native mpv audio stream
    if (_nativeAudioTrackMap.containsKey(trackLabel)) {
      final targetTrack = _nativeAudioTrackMap[trackLabel]!;
      _lockedNativeAudioTrackId = targetTrack.id;
      _lockedNativeAudioTrackLang = targetTrack.language;
      _lockedNativeAudioTrackTitle = targetTrack.title;
      await _player.setAudioTrack(targetTrack);
      if (_player.platform is NativePlayer) {
        try {
          await (_player.platform as NativePlayer).setProperty(
            'aid',
            targetTrack.id,
          );
        } catch (_) {}
      }
      if (mounted) {
        AppToast.show(
          context,
          'Audio switched: $trackLabel',
          type: ToastType.info,
        );
      }
      _saveWatchHistorySnapshot(explicitAudioTrack: trackLabel);
      return;
    }

    // 2. If it's a server switch (e.g. DUB vs SUB mirror or Asian/Global dub server)
    if (_serverAudioTrackMap.containsKey(trackLabel)) {
      final srv = _serverAudioTrackMap[trackLabel]!;
      final res = await ApiService().getSources(srv.id, title: _currentTitle);
      if (res != null && res.sources.isNotEmpty && mounted) {
        final preferredQuality = _settingsService?.defaultQuality ?? 'Auto';
        final picked = pickPreferredQualitySource(
          res.sources,
          preferredQuality,
        );
        setState(() {
          _currentServer = srv;
          _currentStreamUrl = picked.url;
          _currentQuality = picked.quality;
          _currentStreamResult = res;
        });
        await _openMediaPreservingSession(picked.url, headers: res.headers);
        if (!mounted) return;
        _autoSelectLanguageAudio(srv);
        _refreshAudioTracks();
        AppToast.show(
          context,
          'Audio feed switched: $trackLabel',
          type: ToastType.success,
        );
        return;
      }
      if (mounted) {
        AppToast.show(
          context,
          '$trackLabel is unavailable for this title.',
          type: ToastType.warning,
        );
      }
      return;
    }

    // Fallback: check tracks directly
    final tracks = _player.state.tracks.audio;
    for (final t in tracks) {
      if (t.title == trackLabel || t.language == trackLabel) {
        await _player.setAudioTrack(t);
        return;
      }
    }
  }

  Future<void> _switchSubtitle(String sub, {bool silent = false}) async {
    final prevSub = _currentSubtitleTrack;
    setState(() => _currentSubtitleTrack = sub);
    if (_isSeries) {
      LocalStoreService().saveSeriesPrefs(_currentMediaId, subtitleTrack: sub);
    }

    if (sub == 'Off') {
      _activeOnlineSubtitle = null;
      _uploadedSubName = null;
      _uploadedSubContent = null;
      await _player.setSubtitleTrack(SubtitleTrack.no());
      _saveWatchHistorySnapshot(
        explicitSubtitleTrack: 'Off',
        explicitSubtitleUrl: '',
      );
      if (mounted && !silent) {
        AppToast.show(context, 'Subtitles turned off', type: ToastType.info);
      }
      return;
    }

    // 1. If it's a native mpv subtitle track
    if (_nativeSubtitleTrackMap.containsKey(sub)) {
      _uploadedSubName = null;
      _uploadedSubContent = null;
      _lastActiveSubtitleTrack = sub;
      await _player.setSubtitleTrack(_nativeSubtitleTrackMap[sub]!);
      await _refreshActiveSubtitleCueImmediately();
      _saveWatchHistorySnapshot(
        explicitSubtitleTrack: sub,
        explicitSubtitleUrl: '',
      );
      if (mounted && !silent) {
        AppToast.show(context, 'Subtitles: $sub', type: ToastType.success);
      }
      return;
    }

    // 2. If it's an external WebVTT / SRT subtitle
    if (_externalSubtitleUrlMap.containsKey(sub)) {
      _uploadedSubName = null;
      _uploadedSubContent = null;
      final rawUrl = _externalSubtitleUrlMap[sub]!;
      String fetchUrl = rawUrl;
      if (fetchUrl.startsWith('/')) {
        final base = ApiService().baseUrl;
        fetchUrl = '$base$fetchUrl';
      }
      try {
        final dio = Dio();
        final streamHeaders = _currentStreamResult?.headers;
        final reqHeaders = <String, String>{
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
          if (streamHeaders != null) ...streamHeaders,
        };
        final resp = await dio.get<String>(
          fetchUrl,
          options: Options(
            headers: reqHeaders,
            responseType: ResponseType.plain,
            sendTimeout: const Duration(seconds: 10),
            receiveTimeout: const Duration(seconds: 10),
          ),
        );
        final normalized = resp.data != null
            ? normalizeSubtitleToWebVtt(resp.data!)
            : null;
        if (normalized == null) {
          throw Exception('Empty or invalid subtitle file');
        }
        _lastActiveSubtitleTrack = sub;
        await _player.setSubtitleTrack(
          SubtitleTrack.data(normalized, title: sub, language: sub),
        );
        await _refreshActiveSubtitleCueImmediately();
        _saveWatchHistorySnapshot(
          explicitSubtitleTrack: sub,
          explicitSubtitleUrl: rawUrl,
        );
        if (mounted && !silent) {
          AppToast.show(context, 'Subtitles: $sub', type: ToastType.success);
        }
        return;
      } catch (e) {
        if (mounted) {
          setState(() => _currentSubtitleTrack = prevSub);
          if (!silent) {
            AppToast.show(
              context,
              'Subtitle source "$sub" failed to load — try another English track or OpenSubtitles search',
              type: ToastType.warning,
            );
          }
        }
        return;
      }
    }

    // Fallback: scan tracks
    final tracks = _player.state.tracks.subtitle;
    for (final t in tracks) {
      if ((t.language != null &&
              t.language!.toLowerCase() == sub.toLowerCase()) ||
          (t.title != null &&
              t.title!.toLowerCase().contains(sub.toLowerCase()))) {
        _lastActiveSubtitleTrack = sub;
        await _player.setSubtitleTrack(t);
        await _refreshActiveSubtitleCueImmediately();
        return;
      }
    }
  }

  Future<void> _toggleSubtitlesQuick() async {
    if (_currentSubtitleTrack != 'Off') {
      _lastActiveSubtitleTrack = _currentSubtitleTrack;
      await _switchSubtitle('Off', silent: true);
      if (mounted) {
        AppToast.show(context, 'Subtitles Off (C)', type: ToastType.info);
      }
      return;
    }

    String? target;
    if (_lastActiveSubtitleTrack != null &&
        _lastActiveSubtitleTrack != 'Off' &&
        _availableSubtitles.contains(_lastActiveSubtitleTrack)) {
      target = _lastActiveSubtitleTrack;
    } else {
      target = _availableSubtitles.firstWhere(
        (s) => s != 'Off' && s.toLowerCase().contains('english'),
        orElse: () =>
            _availableSubtitles.firstWhere((s) => s != 'Off', orElse: () => ''),
      );
    }

    if (target == null || target.isEmpty) {
      if (mounted) {
        _openPlayerSettings(PlayerSettingsTab.subs);
        AppToast.show(
          context,
          'Search or load a subtitle track',
          type: ToastType.info,
        );
      }
      return;
    }

    await _switchSubtitle(target, silent: true);
    if (mounted && _currentSubtitleTrack != 'Off') {
      AppToast.show(
        context,
        'Subtitles: $_currentSubtitleTrack (C)',
        type: ToastType.success,
      );
    }
  }

  Rect _computeNonFullscreenPlayerRect(BuildContext ctx) {
    final mq = MediaQuery.of(ctx);
    final size = mq.size;
    if (size.width >= 950) {
      final w = (size.width - 360.0).clamp(240.0, size.width);
      return Rect.fromLTWH(0.0, 0.0, w, w * 9.0 / 16.0);
    }
    final topPad = mq.viewPadding.top > 0 ? mq.viewPadding.top : mq.padding.top;
    return Rect.fromLTWH(0.0, topPad, size.width, size.width * 9.0 / 16.0);
  }

  Rect _measureVideoRect() {
    final ctx = _videoBoundsKey.currentContext;
    if (ctx != null) {
      final ro = ctx.findRenderObject();
      if (ro is RenderBox &&
          ro.hasSize &&
          ro.size.width > 0 &&
          ro.size.height > 0) {
        final topLeft = ro.localToGlobal(Offset.zero);
        return topLeft & ro.size;
      }
    }
    return _computeNonFullscreenPlayerRect(context);
  }

  Future<void> _setFullscreenAnimated(
    bool enter, {
    Rect? customStartRect,
    bool forceStart = false,
  }) async {
    if (_isFullscreen == enter ||
        (_isFullscreenMorphActive && !forceStart) ||
        _isMinimizing) {
      return;
    }
    final screenSize = MediaQuery.of(context).size;

    if (_isDesktop) {
      if (Platform.isMacOS) {
        // Let macOS Spaces native CoreAnimation perform a single smooth zoom without Flutter morphing.
        setState(() {
          _isFullscreen = enter;
          _controlsVisible = false;
          _settingsDrawerMounted = false;
          _isPlayerSettingsOpen = false;
        });
        await windowManager.setFullScreen(enter);
        await windowManager.focus();
        return;
      }

      // Windows / Linux: DWM snaps window bounds natively, so avoid running a second Flutter morph
      // on top of the OS resize. Briefly shield with a blackout veil during the single swap.
      setState(() {
        _windowCover = true;
        _isFullscreenMorphActive = true;
        _controlsVisible = false;
        _settingsDrawerMounted = false;
        _isPlayerSettingsOpen = false;
      });
      await Future.delayed(const Duration(milliseconds: 110));

      if (enter) {
        final isMax = await windowManager.isMaximized();
        _wasMaximizedBeforeFullscreen = isMax;
        if (isMax) {
          await windowManager.unmaximize();
          await Future.delayed(const Duration(milliseconds: 30));
        }
        if (mounted) setState(() => _isFullscreen = true);
        await windowManager.setFullScreen(true);
        await windowManager.focus();
      } else {
        await windowManager.setFullScreen(false);
        await Future.delayed(const Duration(milliseconds: 30));
        if (_wasMaximizedBeforeFullscreen) {
          await windowManager.maximize();
          _wasMaximizedBeforeFullscreen = false;
        }
        if (mounted) setState(() => _isFullscreen = false);
      }

      await Future.delayed(const Duration(milliseconds: 100));
      if (mounted) {
        setState(() {
          _windowCover = false;
          _isFullscreenMorphActive = false;
        });
      }
      return;
    }

    // Mobile: First hybrid implementation — virtual-landscape morph + OS landscape jumpcut
    if (enter) {
      final startRect = customStartRect ?? _measureVideoRect();
      _savedPortraitVideoRect = _computeNonFullscreenPlayerRect(context);
      setState(() {
        _morphStartRect = startRect;
        _fullscreenMorphEntering = true;
        _isFullscreenMorphActive = true;
        _isNativeMobileLandscape = false;
        _controlsVisible = false;
        _settingsDrawerMounted = false;
        _isPlayerSettingsOpen = false;
      });

      // Animate morph BEFORE toggling immersiveSticky so MediaQuery.padding/size never jump mid-morph.
      await _fullscreenAnimController.forward(from: 0.0);
      if (!mounted) return;

      bool enteredNativeLandscape = false;
      if (_useHybridOsLandscape &&
          !kIsWeb &&
          (Platform.isAndroid || Platform.isIOS)) {
        await _setAndroidRotationAnimation('jumpcut');
        try {
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        } catch (_) {}
        enteredNativeLandscape = await _waitForMobileOrientation(
          landscape: true,
        );
        if (!mounted) return;
      }

      setState(() {
        _isFullscreen = true;
        _isFullscreenMorphActive = false;
        _isNativeMobileLandscape = enteredNativeLandscape;
      });
      _syncVolumeOrientationState();
      try {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } catch (_) {}
      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _reportPipSourceRect(),
      );
    } else {
      _savedPortraitVideoRect ??= _computeNonFullscreenPlayerRect(context);
      final mqSize = MediaQuery.of(context).size;
      final bool wasNativeLandscape =
          _isNativeMobileLandscape || mqSize.width > mqSize.height;

      _fullscreenAnimController.value = 1.0;
      setState(() {
        _morphStartRect = _savedPortraitVideoRect;
        _fullscreenMorphEntering = false;
        _isFullscreenMorphActive = true;
        _isNativeMobileLandscape = false;
        _controlsVisible = false;
        _settingsDrawerMounted = false;
        _isPlayerSettingsOpen = false;
      });
      _syncVolumeOrientationState();

      if (_useHybridOsLandscape &&
          wasNativeLandscape &&
          !kIsWeb &&
          (Platform.isAndroid || Platform.isIOS)) {
        await _setAndroidRotationAnimation('jumpcut');
        try {
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.portraitUp,
          ]);
        } catch (_) {}
        await _waitForMobileOrientation(landscape: false);
        if (!mounted) return;
      }

      // Complete shrink+unrotate morph BEFORE restoring SystemUiMode.edgeToEdge to prevent inset flicker.
      await _fullscreenAnimController.reverse(from: 1.0);
      if (!mounted) return;

      await _restoreMobileOrientation();
      if (mounted) {
        setState(() {
          _isFullscreen = false;
          _isFullscreenMorphActive = false;
          _isNativeMobileLandscape = false;
        });
        _syncVolumeOrientationState();
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _reportPipSourceRect(),
        );
      }
    }
  }

  VolumeControlService? _tryVolumeService(
    BuildContext ctx, {
    bool listen = false,
  }) {
    try {
      return Provider.of<VolumeControlService>(ctx, listen: listen);
    } catch (_) {
      return null;
    }
  }

  void _syncVolumeOrientationState() {
    if (!mounted) return;
    final virtualLand =
        !_isDesktop &&
        _isFullscreen &&
        !_isNativeMobileLandscape &&
        MediaQuery.of(context).size.width < MediaQuery.of(context).size.height;
    (_volumeService ?? _tryVolumeService(context))?.setVirtualLandscape(
      virtualLand,
    );
  }

  void _handleDoubleTapSeek(bool isLeft) {
    final step = _settingsService?.seekDurationSeconds ?? 10;
    final dur = _player.state.duration;
    final rawTarget = isLeft
        ? _player.state.position - Duration(seconds: step)
        : _player.state.position + Duration(seconds: step);
    final clamped = rawTarget < Duration.zero
        ? Duration.zero
        : (dur > Duration.zero && rawTarget > dur ? dur : rawTarget);
    _seek(clamped);

    if (!mounted) return;
    setState(() {
      if (_showSeekFeedback && _seekFeedbackIsLeft == isLeft) {
        _seekFeedbackTotalSeconds += step;
      } else {
        _seekFeedbackTotalSeconds = step;
      }
      _seekFeedbackIsLeft = isLeft;
      _seekFeedbackStepSeconds = step;
      _showSeekFeedback = true;
    });
    _seekFeedbackTimer?.cancel();
    _seekFeedbackTimer = Timer(const Duration(milliseconds: 750), () {
      if (mounted) {
        setState(() {
          _showSeekFeedback = false;
          _seekFeedbackTotalSeconds = 0;
        });
      }
    });
  }

  IconData _seekFeedbackIcon(bool isLeft, int step) {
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

  Widget _buildSeekFeedbackOverlay() {
    final prefix = _seekFeedbackIsLeft ? '-' : '+';
    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: _showSeekFeedback ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 160),
          child: Align(
            alignment: _seekFeedbackIsLeft
                ? const Alignment(-0.64, 0.0)
                : const Alignment(0.64, 0.0),
            child: AnimatedScale(
              scale: _showSeekFeedback ? 1.0 : 0.90,
              duration: const Duration(milliseconds: 160),
              curve: AppMotion.easeOut,
              child: Container(
                key: Key(
                  _seekFeedbackIsLeft
                      ? 'seek_indicator_left'
                      : 'seek_indicator_right',
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.74),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.accent.withValues(alpha: 0.22),
                      blurRadius: 16,
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _seekFeedbackIcon(
                        _seekFeedbackIsLeft,
                        _seekFeedbackStepSeconds,
                      ),
                      color: AppColors.accentBright,
                      size: 22,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      '$prefix${_seekFeedbackTotalSeconds}s',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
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
  }

  Future<void> _setAndroidRotationAnimation(String mode) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _pipChannel.invokeMethod('setRotationAnimation', {'mode': mode});
    } catch (_) {}
  }

  Future<bool> _waitForMobileOrientation({required bool landscape}) async {
    for (var i = 0; i < 20; i++) {
      if (!mounted) return false;
      final views = WidgetsBinding.instance.platformDispatcher.views;
      final size = views.isNotEmpty
          ? views.first.physicalSize / views.first.devicePixelRatio
          : MediaQuery.of(context).size;
      if ((size.width > size.height) == landscape) {
        return true;
      }
      await Future.delayed(const Duration(milliseconds: 25));
    }
    return false;
  }

  Future<void> _toggleFullscreen() async {
    await _setFullscreenAnimated(!_isFullscreen);
  }

  Future<void> _restoreMobileOrientation() async {
    if (_isDesktop) return;
    if (mounted && _isNativeMobileLandscape) {
      setState(() => _isNativeMobileLandscape = false);
    } else {
      _isNativeMobileLandscape = false;
    }
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      await _setAndroidRotationAnimation('default');
    } catch (_) {}
    _volumeService?.setVirtualLandscape(false);
  }

  Future<void> _createRoomOnDemand() async {
    final auth = Provider.of<AuthService>(context, listen: false);
    AuthGuard.runGuarded(
      context,
      message: 'Sign in to create a watch party and invite friends.',
      onAuthorized: () async {
        final roomCode = await ApiService().createRoom(
          mediaId: widget.mediaId,
          title: _currentTitle,
          streamUrl: _currentStreamUrl,
          episodeId: _currentEpisodeId ?? '',
        );

        if (roomCode != null && mounted) {
          setState(() {
            _currentRoomCode = roomCode;
            _isChatOpen = true;
          });
          final roomService = Provider.of<RoomService>(context, listen: false);
          roomService.connect(
            roomId: roomCode,
            userId:
                auth.userId ?? 'user_${DateTime.now().millisecondsSinceEpoch}',
            username: auth.username ?? 'Host',
          );
          AppToast.show(
            context,
            'Watch Room created! Code: $roomCode',
            type: ToastType.success,
          );
        }
      },
    );
  }

  void _tryApplyPendingResumeSeek(Duration dur) {
    if (_appliedInitialResumeSeek ||
        _pendingResumeSeconds <= 3 ||
        dur <= Duration.zero ||
        _isSwitchingSource) {
      return;
    }
    final maxSec = dur.inSeconds > 5 ? dur.inSeconds - 3 : dur.inSeconds;
    final targetSec = _pendingResumeSeconds.clamp(0, maxSec);
    if (targetSec <= 3) {
      _appliedInitialResumeSeek = true;
      return;
    }
    final currentSec = _player.state.position.inSeconds;
    if ((currentSec - targetSec).abs() <= 3) {
      _appliedInitialResumeSeek = true;
      return;
    }
    _appliedInitialResumeSeek = true;
    final targetDur = Duration(seconds: targetSec);
    unawaited(_player.seek(targetDur));
    if (mounted) {
      final resumeLabel = WatchHistoryItem(
        id: '',
        userId: '',
        mediaId: _currentMediaId,
        title: _currentTitle,
        timestampSeconds: targetSec,
        durationSeconds: dur.inSeconds,
      ).formattedTimestamp;
      AppToast.show(
        context,
        'Resumed from $resumeLabel',
        type: ToastType.info,
        duration: const Duration(seconds: 2),
      );
    }
    if (!_resumeRetryScheduled) {
      _resumeRetryScheduled = true;
      Future.delayed(const Duration(milliseconds: 500), () {
        if (!mounted || _isSwitchingSource) return;
        final posNow = _player.state.position.inSeconds;
        if (posNow < 3 && targetSec > 5) {
          unawaited(_player.seek(targetDur));
        }
      });
    }
  }

  void _tryApplyPendingResumeSubtitle() {
    if (_appliedInitialResumeSubtitle || _resumeSubtitleInFlight) return;
    final savedTrack = (_pendingResumeSubtitleTrack ?? '').trim();
    final savedUrl = (_pendingResumeSubtitleUrl ?? '').trim();
    if (savedTrack.isEmpty && savedUrl.isEmpty) {
      _appliedInitialResumeSubtitle = true;
      return;
    }
    if (savedTrack.toLowerCase() == 'off') {
      _appliedInitialResumeSubtitle = true;
      return;
    }

    if (savedUrl.isNotEmpty) {
      _resumeSubtitleInFlight = true;
      _appliedInitialResumeSubtitle = true;
      unawaited(
        _selectOnlineSubtitle(
          models.SubtitleTrack(
            url: savedUrl,
            lang: savedTrack.isNotEmpty ? savedTrack : 'Subtitles',
          ),
          silent: true,
        ).whenComplete(() => _resumeSubtitleInFlight = false),
      );
      return;
    }

    if (_availableSubtitles.length <= 1) return;
    String match = '';
    if (_availableSubtitles.contains(savedTrack)) {
      match = savedTrack;
    } else {
      final baseLang = savedTrack.split(' ').first.toLowerCase();
      if (baseLang.isNotEmpty) {
        match = _availableSubtitles.firstWhere(
          (s) => s.toLowerCase() != 'off' && s.toLowerCase().contains(baseLang),
          orElse: () => '',
        );
      }
    }
    if (match.isNotEmpty) {
      _resumeSubtitleInFlight = true;
      _appliedInitialResumeSubtitle = true;
      unawaited(
        _switchSubtitle(
          match,
          silent: true,
        ).whenComplete(() => _resumeSubtitleInFlight = false),
      );
    }
  }

  void _saveWatchHistorySnapshot({
    int? overridePositionSeconds,
    String? explicitSubtitleTrack,
    String? explicitSubtitleUrl,
    String? explicitAudioTrack,
  }) {
    final posSec =
        overridePositionSeconds ??
        (_player.state.position > Duration.zero
            ? _player.state.position.inSeconds
            : _lastKnownPlaybackPosition.inSeconds);
    final durSec = _player.state.duration.inSeconds;
    if (posSec <= 3 || durSec <= 0) return;

    final subTrack = explicitSubtitleTrack ?? _currentSubtitleTrack;
    final subUrl =
        explicitSubtitleUrl ??
        (subTrack == 'Off'
            ? ''
            : (_activeOnlineSubtitle?.url ??
                  _externalSubtitleUrlMap[subTrack] ??
                  ''));
    final audioTrack = explicitAudioTrack ?? _currentAudioTrack;
    bool inParty = false;
    String partyCode = '';
    if (_isPartySynced) {
      try {
        final rs = Provider.of<RoomService>(context, listen: false);
        if (rs.isInParty) {
          inParty = true;
          partyCode = rs.currentRoomId ?? _currentRoomCode ?? '';
        }
      } catch (_) {}
    }

    unawaited(
      ApiService().saveWatchHistory(
        mediaId: _currentMediaId,
        title: _currentTitle,
        poster: _effectivePoster,
        episodeId: _currentEpisodeId ?? '',
        timestampSeconds: posSec,
        durationSeconds: durSec,
        serverId: _currentServer?.id,
        serverName: _currentStreamResult?.provider ?? _currentServer?.name,
        subtitleTrack: subTrack,
        subtitleUrl: subUrl,
        audioTrack: audioTrack,
        watchedInParty: inParty,
        partyCode: inParty ? partyCode : '',
      ),
    );
  }

  void _startHistorySaving() {
    _historyTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      if (!mounted) return;
      _saveWatchHistorySnapshot();
    });
  }

  void _handleBackgroundTap() {
    setState(() {
      _controlsVisible = !_controlsVisible;
    });
    if (_controlsVisible) {
      _startHideControlsTimer();
    } else {
      _hideControlsTimer?.cancel();
    }
  }

  void _onUserInteraction() {
    if (!_controlsVisible) {
      setState(() => _controlsVisible = true);
    }
    _startHideControlsTimer();
  }

  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    if (_isScrubbingSeekbar) return;
    if (_player.state.playing && mounted) {
      double durSecs = 3.5;
      try {
        durSecs = Provider.of<SettingsService>(
          context,
          listen: false,
        ).autoHideControlsSeconds;
      } catch (_) {}
      if (durSecs <= 0) {
        return; // 'Never' option selected
      }
      _hideControlsTimer = Timer(
        Duration(milliseconds: (durSecs * 1000).round()),
        () {
          if (mounted && _player.state.playing) {
            setState(() => _controlsVisible = false);
          }
        },
      );
    }
  }

  void _togglePlayPause() {
    final roomService = Provider.of<RoomService>(context, listen: false);
    if (roomService.isInParty && _isPartySynced) {
      final perms = roomService.effectivePlaybackPermissions(
        isPartySynced: true,
      );
      if (!perms.canPlayPause) {
        AppToast.show(
          context,
          'Playback is controlled by Host — tap Synced pill to watch Solo',
          type: ToastType.warning,
          duration: const Duration(seconds: 2),
        );
        return;
      }
    }
    if (_player.state.playing) {
      _player.pause();
      if (roomService.isInParty && _isPartySynced) {
        roomService.sendPause(_player.state.position.inMilliseconds / 1000.0);
      }
    } else {
      _player.play();
      if (roomService.isInParty && _isPartySynced) {
        roomService.sendPlay(_player.state.position.inMilliseconds / 1000.0);
      }
    }
    setState(() {});
    _onUserInteraction();
  }

  void _seek(Duration target) {
    final roomService = Provider.of<RoomService>(context, listen: false);
    if (roomService.isInParty && _isPartySynced) {
      final perms = roomService.effectivePlaybackPermissions(
        isPartySynced: true,
      );
      if (!perms.canSeek) {
        final partySec = roomService.currentPosition;
        if (partySec > 0) {
          _player.seek(Duration(milliseconds: (partySec * 1000).round()));
        }
        AppToast.show(
          context,
          'Seeking is locked by Host — tap Synced pill to scrub Solo',
          type: ToastType.warning,
          duration: const Duration(seconds: 2),
        );
        return;
      }
    }
    _player.seek(target);
    _lastKnownPlaybackPosition = target;
    _saveWatchHistorySnapshot(overridePositionSeconds: target.inSeconds);
    if (roomService.isInParty && _isPartySynced) {
      roomService.sendSeek(target.inMilliseconds / 1000.0);
    }
    _onUserInteraction();
  }

  bool _handleGlobalKeyEvent(KeyEvent event) {
    final isRepeat = event is KeyRepeatEvent;
    if (event is! KeyDownEvent && !isRepeat) return false;

    // If an editable text field is currently focused (like typing in chat), let it handle the key
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus != null && primaryFocus.context != null) {
      final w = primaryFocus.context!.widget;
      if (w is EditableText) {
        return false;
      }
    }

    if ((event.logicalKey == LogicalKeyboardKey.keyF ||
            event.logicalKey == LogicalKeyboardKey.f11) &&
        !isRepeat) {
      _toggleFullscreen();
      return true;
    } else if (event.logicalKey == LogicalKeyboardKey.keyC && !isRepeat) {
      _toggleSubtitlesQuick();
      _onUserInteraction();
      return true;
    } else if (event.logicalKey == LogicalKeyboardKey.space && !isRepeat) {
      _togglePlayPause();
      return true;
    } else if (event.logicalKey == LogicalKeyboardKey.escape && !isRepeat) {
      if (_isFullscreen) {
        _toggleFullscreen();
        return true;
      }
    } else if (event.logicalKey == LogicalKeyboardKey.keyM && !isRepeat) {
      final volSvc = _volumeService ?? _tryVolumeService(context);
      if (volSvc != null) {
        volSvc.toggleMute();
      } else {
        setState(() => _baseVolume = _baseVolume > 0 ? 0.0 : 1.0);
        _syncPlayerEffectiveVolume();
      }
      _onUserInteraction();
      return true;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _handleDoubleTapSeek(true);
      return true;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _handleDoubleTapSeek(false);
      return true;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      final volSvc = _volumeService ?? _tryVolumeService(context);
      if (volSvc != null) {
        volSvc.adjustByDelta(0.06, fromContinuousInput: isRepeat);
      } else {
        setState(() => _baseVolume = (_baseVolume + 0.06).clamp(0.0, 1.0));
        _syncPlayerEffectiveVolume();
      }
      _onUserInteraction();
      return true;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      final volSvc = _volumeService ?? _tryVolumeService(context);
      if (volSvc != null) {
        volSvc.adjustByDelta(-0.06, fromContinuousInput: isRepeat);
      } else {
        setState(() => _baseVolume = (_baseVolume - 0.06).clamp(0.0, 1.0));
        _syncPlayerEffectiveVolume();
      }
      _onUserInteraction();
      return true;
    }
    return false;
  }

  Future<void> _handleBack() async {
    if (_isFullscreen) {
      await _setFullscreenAnimated(false);
      return;
    }
    if (_isFullscreenMorphActive) return;

    if (_isDesktop) {
      final isFull = await windowManager.isFullScreen();
      if (isFull) {
        await windowManager.setFullScreen(false);
        await Future.delayed(const Duration(milliseconds: 50));
        if (_wasMaximizedBeforeFullscreen) {
          await windowManager.maximize();
        }
      }
    }

    await _minimizeToMiniPlayerAnimated();
  }

  Future<void> _minimizeToMiniPlayerAnimated() async {
    if (_disposedForPiP || !mounted) return;
    _saveWatchHistorySnapshot();
    _minimizeStartRect ??= _measureVideoRect();
    setState(() {
      _isMinimizing = true;
      _controlsVisible = false;
      _settingsDrawerMounted = false;
      _isPlayerSettingsOpen = false;
    });

    try {
      await _minimizeController.animateTo(
        1.0,
        duration: const Duration(milliseconds: 290),
        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
      );
    } catch (_) {}

    if (!mounted) return;

    // Hand off seamlessly into FloatingMiniPlayer while keeping Android Auto-PiP armed.
    final playbackService = Provider.of<PlaybackService>(
      context,
      listen: false,
    );
    _disposedForPiP = true;
    _readyToPop = true;
    playbackService.startFloating(
      activePlayer: _player,
      activeController: _controller,
      activeMediaId: widget.mediaId,
      activeEpisodeId: _currentEpisodeId,
      activeTitle: _currentTitle,
      activeSubtitle: _currentSubtitle,
      activeStreamUrl: _currentStreamUrl,
      activeStreamResult: _currentStreamResult,
      activeAudioTrack: _currentAudioTrack,
    );
    _syncAutoPip();

    if (!_isDesktop) {
      await _restoreMobileOrientation();
    }

    if (mounted) Navigator.of(context).pop();
  }

  bool _waitingForPipSettingsReturn = false;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _saveWatchHistorySnapshot();
    }
    // Only handle returning from Android PiP Settings permission screen.
    // Screenshot prompts emit AppLifecycleState.inactive — never dismiss panels or trigger
    // enterAndroidPip() on inactive. Overlays are dismissed inside _onPlaybackPipChanged()
    // only when Android actually enters Picture-in-Picture mode.
    if (!kIsWeb && Platform.isAndroid) {
      if (state == AppLifecycleState.resumed && _waitingForPipSettingsReturn) {
        _waitingForPipSettingsReturn = false;
        _checkAndEnterPipOnReturn();
      }
    }
  }

  Future<void> _checkAndEnterPipOnReturn() async {
    try {
      final allowed =
          await _pipChannel.invokeMethod<bool>('checkPipPermission') ?? false;
      if (allowed) {
        if (mounted) {
          _syncAutoPip();
          AppToast.show(
            context,
            'Picture-in-Picture enabled!',
            type: ToastType.success,
          );
        }
        await _pipChannel.invokeMethod('enterPip');
      } else if (mounted) {
        AppToast.show(
          context,
          'Picture-in-Picture permission is still off',
          type: ToastType.warning,
        );
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settingsService?.removeListener(_onSettingsChanged);
    _playbackService?.removeListener(_onPlaybackPipChanged);
    if (_playbackService?.onPipPlayPauseRequested == _togglePlayPause) {
      _playbackService?.onPipPlayPauseRequested = null;
    }
    _fullscreenAnimController.dispose();
    _minimizeController.dispose();
    _settingsDrawerController.dispose();
    _detachMorphController.dispose();
    _episodeGridSearchCtrl.dispose();
    _bufferingWatchdog?.cancel();
    _hideControlsTimer?.cancel();
    _historyTimer?.cancel();
    _syncCheckTimer?.cancel();
    _seekFeedbackTimer?.cancel();
    _zoomBadgeTimer?.cancel();
    _zoomMinimapTimer?.cancel();
    _peerBufferingDebounceTimer?.cancel();
    _volumeService?.setVirtualLandscape(false);
    _volumeService?.attachPlayerVolumeHandler(null);
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);

    final roomService = Provider.of<RoomService>(context, listen: false);
    roomService.onRoomStateReceived = null;
    roomService.onPlayReceived = null;
    roomService.onPauseReceived = null;
    roomService.onSeekReceived = null;
    roomService.onMediaChangedReceived = null;
    roomService.onSpeedChangedReceived = null;
    roomService.onBufferWaitHoldChanged = null;
    roomService.onReadyCheckStateChanged = null;
    roomService.onKickedFromRoom = _prevOnKickedFromRoom;
    roomService.onJoinMemberStreamRequested = _prevOnJoinMemberStreamRequested;

    if (!_disposedForPiP) {
      roomService.advertiseMyActiveStream(null, syncedOwnerId: null);
      roomService.updateMyActivityStatus('Browsing');
      _saveWatchHistorySnapshot();
      _playbackService?.unregisterPipVideoController(_controller);
      _playbackService?.syncAndroidAutoPip(false);
      AudioFxService.instance.release();
      _player.stop();
      _player.dispose();
    }
    _detachedSession?.requestClose();
    _detachedSession?.dispose();
    if (_isDesktop) {
      windowManager.isFullScreen().then((f) {
        if (f) {
          windowManager.setFullScreen(false);
          if (_wasMaximizedBeforeFullscreen) windowManager.maximize();
        }
      });
    } else {
      _restoreMobileOrientation();
    }
    super.dispose();
  }

  void _openMobileChatSheet(RoomService roomService) {
    showAppGlassSheet<void>(
      context: context,
      isScrollControlled: true,
      grabber: true,
      padding: EdgeInsets.zero,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Theme(
          data: AppTheme.darkTheme(),
          child: SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.62,
            child: RoomChatDrawer(
              roomService: roomService,
              embeddedInSheet: true,
              onClose: () => Navigator.pop(ctx),
            ),
          ),
        ),
      ),
    );
  }

  // --- UI Building Blocks ---

  void _showZoomBadge(String label, {bool haptic = false}) {
    if (haptic) {
      HapticFeedback.selectionClick();
    }
    if (!mounted) return;
    setState(() => _zoomBadgeText = label);
    _zoomBadgeTimer?.cancel();
    _zoomBadgeTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _zoomBadgeText = null);
    });
  }

  Size _currentViewportSize(BuildContext ctx) {
    final ro = _videoBoundsKey.currentContext?.findRenderObject();
    if (ro is RenderBox &&
        ro.hasSize &&
        ro.size.width > 0 &&
        ro.size.height > 0) {
      return ro.size;
    }
    return MediaQuery.of(ctx).size;
  }

  double _currentVideoAspect() {
    final w = _player.state.width ?? 1920;
    final h = _player.state.height ?? 1080;
    if (w > 0 && h > 0) return w / h;
    return 16 / 9;
  }

  Widget _buildVideoPlayerWithHUD(
    RoomService roomService,
    bool isRoomActive, {
    bool isAndroidPip = false,
  }) {
    final videoSurface = Consumer<SettingsService>(
      builder: (context, settings, _) {
        final rawVideoWidget = Container(
          key: _videoBoundsKey,
          color: Colors.black,
          child: Center(
            child: Video(
              key: _videoWidgetKey,
              controller: _controller,
              controls: NoVideoControls,
              subtitleViewConfiguration: SubtitleViewConfiguration(
                style: TextStyle(
                  height: 1.4,
                  fontSize: settings.subtitleFontSize + (_isDesktop ? 4 : 0),
                  letterSpacing: 0.2,
                  wordSpacing: 1.0,
                  color: Color(settings.subtitleTextColor),
                  fontWeight: FontWeight.bold,
                  backgroundColor: Colors.black.withValues(
                    alpha: settings.subtitleBackgroundOpacity,
                  ),
                  shadows: const [
                    Shadow(
                      color: Colors.black,
                      blurRadius: 4,
                      offset: Offset(0, 1.5),
                    ),
                  ],
                ),
                textAlign: TextAlign.center,
                padding: EdgeInsets.fromLTRB(
                  24,
                  16,
                  24,
                  settings.subtitleBottomPadding,
                ),
              ),
            ),
          ),
        );

        final videoWidget = isAndroidPip
            ? rawVideoWidget
            : ClipRect(
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..translate(_zoomController.pan.dx, _zoomController.pan.dy)
                    ..scale(_zoomController.scale),
                  child: rawVideoWidget,
                ),
              );

        if (isAndroidPip) {
          return videoWidget;
        }

        final bool usesPortraitMinimizeWrapper =
            !_isFullscreen && !_isFullscreenMorphActive && !_isDesktop;
        final bool disableEdgeVolumeHud =
            usesPortraitMinimizeWrapper || _isDesktop;

        void handleZoomStart() => _zoomController.beginPinch();
        void handleZoomUpdate(double gestureScale) {
          final step = _zoomController.updatePinch(
            gestureScale,
            viewportSize: _currentViewportSize(context),
            videoAspect: _currentVideoAspect(),
          );
          if (mounted) {
            setState(() {});
            _triggerZoomMinimap();
            _showZoomBadge(
              step.label,
              haptic: step.justSnapped || step.justUnlocked,
            );
          }
        }

        void handleZoomEnd() {
          final bounced = _zoomController.endPinch();
          if (mounted) {
            setState(() {});
            if (bounced) {
              _showZoomBadge('Original', haptic: true);
            }
          }
        }

        void handleZoomPanUpdate(Offset delta) {
          _zoomController.updatePan(delta, _currentViewportSize(context));
          if (mounted) {
            setState(() {});
            _triggerZoomMinimap();
          }
        }

        final gesturesOverlay = MobileGesturesOverlay(
          seekDurationSeconds: settings.seekDurationSeconds,
          showBuiltinIndicator: false,
          onTap: _handleBackgroundTap,
          onDoubleTapLeft: () => _handleDoubleTapSeek(true),
          onDoubleTapRight: () => _handleDoubleTapSeek(false),
          onLongPressSpeedStart: _startHoldSpeedBoost,
          onLongPressSpeedEnd: _endHoldSpeedBoost,
          onSwipeUpFullscreen: usesPortraitMinimizeWrapper
              ? () => _setFullscreenAnimated(true)
              : null,
          onVolumeSwipeStart: disableEdgeVolumeHud
              ? null
              : () =>
                    (_volumeService ?? _tryVolumeService(context))?.beginDrag(),
          onVolumeSwipeUpdate: disableEdgeVolumeHud
              ? null
              : (delta) => (_volumeService ?? _tryVolumeService(context))
                    ?.updateDragDelta(delta),
          onVolumeSwipeEnd: disableEdgeVolumeHud
              ? null
              : () => (_volumeService ?? _tryVolumeService(context))?.endDrag(),
          onZoomStart: handleZoomStart,
          onZoomUpdate: handleZoomUpdate,
          onZoomEnd: handleZoomEnd,
          isZoomed: _zoomController.isZoomed,
          onZoomPanUpdate: handleZoomPanUpdate,
          onMinimizeDragStart: usesPortraitMinimizeWrapper
              ? () {
                  _minimizeDragAccum = 0.0;
                  _minimizeStartRect = _measureVideoRect();
                }
              : null,
          onMinimizeDragUpdate: usesPortraitMinimizeWrapper
              ? (dy) {
                  _minimizeDragAccum += dy;
                  if (_minimizeDragAccum > 8.0) {
                    if (!_isMinimizing) {
                      setState(() {
                        _isMinimizing = true;
                        _controlsVisible = false;
                      });
                    }
                    _minimizeController.value = (_minimizeDragAccum / 230.0)
                        .clamp(0.0, 1.0);
                  }
                }
              : null,
          onMinimizeDragEnd: usesPortraitMinimizeWrapper
              ? (vel) {
                  if (!_isMinimizing) return;
                  if (vel > 450.0 || _minimizeController.value >= 0.28) {
                    _minimizeToMiniPlayerAnimated();
                  } else {
                    _minimizeController
                        .animateTo(
                          0.0,
                          duration: const Duration(milliseconds: 180),
                          curve: AppMotion.easeOut,
                        )
                        .whenComplete(() {
                          if (mounted) setState(() => _isMinimizing = false);
                        });
                  }
                }
              : null,
          child: Stack(
            alignment: Alignment.center,
            children: [
              videoWidget,
              if (_isBuffering && !_controlsVisible)
                Center(
                  child: Container(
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
                      color: AppColors.accentBright,
                      strokeWidth: 3.5,
                    ),
                  ),
                ),
            ],
          ),
        );

        if (_isDesktop) {
          return Listener(
            onPointerSignal: (event) {
              if (event is PointerScrollEvent &&
                  (HardwareKeyboard.instance.isControlPressed ||
                      HardwareKeyboard.instance.isMetaPressed)) {
                final step = _zoomController.adjustByStep(
                  event.scrollDelta.dy < 0 ? 0.14 : -0.14,
                  viewportSize: _currentViewportSize(context),
                  videoAspect: _currentVideoAspect(),
                );
                if (mounted) {
                  setState(() {});
                  _showZoomBadge(step.label, haptic: step.justSnapped);
                }
              }
            },
            child: gesturesOverlay,
          );
        }

        if (usesPortraitMinimizeWrapper) {
          return LayoutBuilder(
            builder: (ctx, boxConstraints) {
              final width = boxConstraints.maxWidth > 0
                  ? boxConstraints.maxWidth
                  : MediaQuery.of(ctx).size.width;
              final height = boxConstraints.maxHeight > 0
                  ? boxConstraints.maxHeight
                  : 220.0;
              return MobileGesturesOverlay(
                seekDurationSeconds: settings.seekDurationSeconds,
                showBuiltinIndicator: false,
                onTap: _handleBackgroundTap,
                onDoubleTapLeft: () => _handleDoubleTapSeek(true),
                onDoubleTapRight: () => _handleDoubleTapSeek(false),
                onLongPressSpeedStart: _startHoldSpeedBoost,
                onLongPressSpeedEnd: _endHoldSpeedBoost,
                onVolumeSwipeStart: () =>
                    (_volumeService ?? _tryVolumeService(context))?.beginDrag(),
                onVolumeSwipeUpdate: (delta) =>
                    (_volumeService ?? _tryVolumeService(context))
                        ?.updateDragDelta(delta),
                onVolumeSwipeEnd: () =>
                    (_volumeService ?? _tryVolumeService(context))?.endDrag(),
                onZoomStart: handleZoomStart,
                onZoomUpdate: handleZoomUpdate,
                onZoomEnd: handleZoomEnd,
                isZoomed: _zoomController.isZoomed,
                onZoomPanUpdate: handleZoomPanUpdate,
                onMinimizeDragStart: () {
                  _minimizeDragAccum = 0.0;
                  _minimizeStartRect = _measureVideoRect();
                },
                onMinimizeDragUpdate: (dy) {
                  _minimizeDragAccum += dy;
                  if (_minimizeDragAccum > 8.0) {
                    if (!_isMinimizing) {
                      setState(() {
                        _isMinimizing = true;
                        _controlsVisible = false;
                      });
                    }
                    _minimizeController.value =
                        (_minimizeDragAccum / (height > 0 ? height : 230.0))
                            .clamp(0.0, 1.0);
                  }
                },
                onMinimizeDragEnd: (vel) {
                  if (!_isMinimizing) return;
                  if (vel > 450.0 ||
                      _minimizeController.value >= 0.28 ||
                      width < 0) {
                    _minimizeToMiniPlayerAnimated();
                  } else {
                    _minimizeController
                        .animateTo(
                          0.0,
                          duration: const Duration(milliseconds: 180),
                          curve: AppMotion.easeOut,
                        )
                        .whenComplete(() {
                          if (mounted) setState(() => _isMinimizing = false);
                        });
                  }
                },
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    videoWidget,
                    if (_isBuffering && !_controlsVisible)
                      Center(
                        child: Container(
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
                            color: AppColors.accentBright,
                            strokeWidth: 3.5,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        }
        return gesturesOverlay;
      },
    );

    if (isAndroidPip) {
      return videoSurface;
    }

    return MouseRegion(
      onHover: (event) {
        if (_lastPointerPosition == null) {
          _lastPointerPosition = event.position;
          return;
        }
        final distSq = (event.position - _lastPointerPosition!).distanceSquared;
        if (distSq > 16.0) {
          _lastPointerPosition = event.position;
          _onUserInteraction();
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          videoSurface,

          // HUD Overlay with Reactive Play/Pause stream
          StreamBuilder<bool>(
            stream: _player.stream.playing,
            initialData: _player.state.playing,
            builder: (context, snapshotPlaying) {
              final isPlaying = snapshotPlaying.data ?? _player.state.playing;

              return StreamBuilder<Duration>(
                stream: _player.stream.duration,
                initialData: _player.state.duration,
                builder: (context, snapshotDur) {
                  final duration = snapshotDur.data ?? _player.state.duration;

                  return StreamBuilder<Duration>(
                    stream: _player.stream.position,
                    builder: (context, snapshotPos) {
                      final position = snapshotPos.data ?? Duration.zero;
                      final volSvc = _tryVolumeService(context, listen: true);
                      final boostPct =
                          _settingsService?.volumeBoostPercent ?? 100;
                      final double volume =
                          (!kIsWeb && Platform.isAndroid && volSvc != null)
                          ? volSvc.volume
                          : (_baseVolume < 0.999
                                ? _baseVolume.clamp(0.0, 1.0)
                                : (boostPct / 100.0).clamp(1.0, 2.5));
                      final activeSkipSeg = _activeSkipSegmentForHud(
                        position,
                        duration,
                      );

                      return DesktopHUD(
                        isVisible: _controlsVisible,
                        title: _currentTitle,
                        subtitle:
                            _currentSubtitle != null &&
                                _currentSubtitle!.isNotEmpty
                            ? '$_currentSubtitle • $_activeSourceLabel'
                            : (_isFullscreen ? _activeSourceLabel : null),
                        isPlaying: isPlaying,
                        isBuffering: _isBuffering,
                        position: position,
                        buffered: _buffered,
                        duration: duration,
                        skipSegments: _mergedSkipSegments,
                        activeSkipSegment: activeSkipSeg,
                        onSkipActiveSegment: activeSkipSeg == null
                            ? null
                            : () => _executeSkipSegment(activeSkipSeg),
                        chapters: _chapters,
                        onSelectChapter: (ch) {
                          _seek(
                            Duration(
                              milliseconds: (ch.startSeconds * 1000).round(),
                            ),
                          );
                          _onUserInteraction();
                        },
                        onScrubStart: () {
                          _hideControlsTimer?.cancel();
                          _isScrubbingSeekbar = true;
                          if (!_controlsVisible) {
                            setState(() => _controlsVisible = true);
                          }
                        },
                        onScrubEnd: () {
                          _isScrubbingSeekbar = false;
                          _startHideControlsTimer();
                        },
                        volume: volume,
                        isMuted: volume == 0.0,
                        isFullscreen: _isFullscreen,
                        isOffline: _isOffline,
                        isRoom: isRoomActive,
                        roomCode: _currentRoomCode ?? roomService.currentRoomId,
                        participantCount:
                            roomService.state?.participants.length ?? 1,
                        isPartySynced: _isPartySynced,
                        onTogglePartySync: isRoomActive
                            ? _togglePartySync
                            : null,
                        isChatOpen: _isChatOpen,
                        unreadChatCount: roomService.unreadCount,
                        hasEpisodes: _isSeries,
                        isEpisodesOpen: _isEpisodesOpen,
                        streamResult: _currentStreamResult,
                        qualitySources: _resolvedQualityOptions.isNotEmpty
                            ? _resolvedQualityOptions
                            : _currentStreamResult?.sources,
                        currentQuality: _currentQuality,
                        currentAudioTrack: _currentAudioTrack,
                        currentSubtitle: _currentSubtitleTrack,
                        availableAudioTracks: _availableAudioTracks,
                        availableSubtitles: _availableSubtitles,
                        onPlayPause: _togglePlayPause,
                        onSeek: _seek,
                        onVolumeChange: (val) {
                          final volSvc =
                              _volumeService ?? _tryVolumeService(context);
                          if (!kIsWeb && Platform.isAndroid && volSvc != null) {
                            volSvc.setVolume(
                              val.clamp(0.0, 1.0),
                              showHud: true,
                            );
                          } else if (val <= 1.0) {
                            final clamped = val.clamp(0.0, 1.0);
                            if ((_settingsService?.volumeBoostPercent ?? 100) !=
                                100) {
                              _settingsService?.setVolumeBoostPercent(100);
                            }
                            setState(() => _baseVolume = clamped);
                            if (volSvc != null) {
                              volSvc.setVolume(clamped, showHud: false);
                            } else {
                              _syncPlayerEffectiveVolume();
                            }
                          } else {
                            setState(() => _baseVolume = 1.0);
                            volSvc?.setVolume(1.0, showHud: false);
                            _settingsService?.setVolumeBoostPercent(
                              (val * 100).round().clamp(100, 250),
                            );
                            _applyAudioDsp();
                          }
                          _onUserInteraction();
                        },
                        onToggleMute: () {
                          final volSvc =
                              _volumeService ?? _tryVolumeService(context);
                          if (volSvc != null) {
                            volSvc.toggleMute();
                          } else {
                            setState(
                              () => _baseVolume = _baseVolume > 0 ? 0.0 : 1.0,
                            );
                            _syncPlayerEffectiveVolume();
                          }
                          _onUserInteraction();
                        },
                        onToggleFullscreen: _toggleFullscreen,
                        onToggleChat: () {
                          final isMobile =
                              MediaQuery.of(context).size.width < 700;
                          if (isMobile && !_isFullscreen) {
                            _openMobileChatSheet(roomService);
                          } else if (!_isFullscreen && _isDesktop) {
                            setState(() {
                              _selectedRightTab = (_selectedRightTab == 2
                                  ? 1
                                  : 2);
                            });
                          } else {
                            setState(() {
                              _isChatOpen = !_isChatOpen;
                              if (_isChatOpen) {
                                _isEpisodesOpen = false;
                                _isPlayerSettingsOpen = false;
                                _settingsDrawerMounted = false;
                                _settingsDrawerController.value = 0.0;
                                _lastFullscreenSidebar = 'chat';
                              }
                            });
                          }
                        },
                        onToggleEpisodes: () {
                          setState(() {
                            _isEpisodesOpen = !_isEpisodesOpen;
                            if (_isEpisodesOpen) {
                              _isChatOpen = false;
                              _isPlayerSettingsOpen = false;
                              _settingsDrawerMounted = false;
                              _settingsDrawerController.value = 0.0;
                              _lastFullscreenSidebar = 'episodes';
                            }
                          });
                        },
                        onBack: _handleBack,
                        onCreateRoom: _createRoomOnDemand,
                        onSelectQuality: _switchSource,
                        onSelectAudioTrack: _switchAudioTrack,
                        onSelectSubtitle: _switchSubtitle,
                        onBackgroundTap: _handleBackgroundTap,
                        onOpenPlayerSettings: _openPlayerSettings,
                        onCastPressed: _showCastDialog,
                        isPinnedOnTop: _isPinnedOnTop,
                        onTogglePinOnTop: _isDesktop ? _togglePinOnTop : null,
                        onDoubleTapSeek: _handleDoubleTapSeek,
                        onLongPressSpeedStart: _startHoldSpeedBoost,
                        onLongPressSpeedEnd: _endHoldSpeedBoost,
                        onOpenVolumeHud: _isDesktop
                            ? null
                            : () {
                                (_volumeService ?? _tryVolumeService(context))
                                    ?.showExpanded();
                                _onUserInteraction();
                              },
                        onVolumeSwipeStart: _isDesktop
                            ? null
                            : () =>
                                  (_volumeService ?? _tryVolumeService(context))
                                      ?.beginDrag(),
                        onVolumeSwipeUpdate: _isDesktop
                            ? null
                            : (delta) =>
                                  (_volumeService ?? _tryVolumeService(context))
                                      ?.updateDragDelta(delta),
                        onVolumeSwipeEnd: _isDesktop
                            ? null
                            : () =>
                                  (_volumeService ?? _tryVolumeService(context))
                                      ?.endDrag(),
                        isZoomed: _zoomController.isZoomed,
                        onZoomStart: () => _zoomController.beginPinch(),
                        onZoomUpdate: (gestureScale) {
                          final step = _zoomController.updatePinch(
                            gestureScale,
                            viewportSize: _currentViewportSize(context),
                            videoAspect: _currentVideoAspect(),
                          );
                          if (mounted) {
                            setState(() {});
                            _showZoomBadge(
                              step.label,
                              haptic: step.justSnapped || step.justUnlocked,
                            );
                          }
                        },
                        onZoomEnd: () {
                          final bounced = _zoomController.endPinch();
                          if (mounted) {
                            setState(() {});
                            if (bounced)
                              _showZoomBadge('Original', haptic: true);
                          }
                        },
                        onZoomPanUpdate: (delta) {
                          _zoomController.updatePan(
                            delta,
                            _currentViewportSize(context),
                          );
                          if (mounted) {
                            setState(() {});
                            _triggerZoomMinimap();
                          }
                        },
                      );
                    },
                  );
                },
              );
            },
          ),
          if (_isSpeedBoostActive)
            Positioned(
              top: MediaQuery.of(context).padding.top + 16,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    key: const Key('speed_boost_badge'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: AppColors.accentBright.withValues(alpha: 0.65),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '2x',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.2,
                          ),
                        ),
                        SizedBox(width: 4),
                        Icon(
                          Icons.fast_forward_rounded,
                          color: AppColors.accentBright,
                          size: 16,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          if (_zoomBadgeText != null ||
              (_zoomController.isZoomed && _controlsVisible))
            Positioned(
              top: MediaQuery.of(context).padding.top + 52,
              left: 0,
              right: 0,
              child: Center(
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _zoomController.reset();
                      _zoomBadgeText = null;
                    });
                    _showZoomBadge('Original');
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: AppColors.accentBright.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.zoom_out_map_rounded,
                          color: AppColors.accentBright,
                          size: 15,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _zoomBadgeText ??
                              '${VideoZoomController.labelFor(_zoomController.scale, _currentViewportSize(context), videoAspect: _currentVideoAspect())} • Tap to Reset',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          _buildSeekFeedbackOverlay(),
          // Slow-net Ready-Check / Buffer-Wait floating status pill
          if (roomService.isInParty &&
              _isPartySynced &&
              (roomService.isWaitingOnInitialReadyCheck ||
                  roomService.isPausedForBufferWait))
            Positioned(
              top: MediaQuery.of(context).padding.top + 54,
              left: 16,
              right: 16,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: AppColors.accentBright.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.accentBright,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          roomService.isWaitingOnInitialReadyCheck
                              ? 'Waiting for party to load (${roomService.readyPeerCount}/${roomService.expectedReadyPeerCount} ready)...'
                              : 'Waiting for ${roomService.bufferingPeerSummary ?? "member"}\'s connection...',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () {
                          if (roomService.isWaitingOnInitialReadyCheck) {
                            roomService.releaseInitialReadyCheck();
                          } else {
                            roomService.dismissBufferWaitHold();
                          }
                          _player.play();
                        },
                        child: const Text(
                          'Continue',
                          style: TextStyle(
                            color: AppColors.accentBright,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // Compact Zoom Preview Minimap when zoomed >= 1.75x
          if (_showZoomMinimap && _zoomController.shouldShowMinimap)
            Positioned(
              left: 16,
              bottom: (_controlsVisible ? 88 : 24),
              child: IgnorePointer(child: _buildZoomMinimap(context)),
            ),
          // Fullscreen typing indicator pill when chat sidebar is closed
          if (_isFullscreen &&
              !_isChatOpen &&
              roomService.typingUsernames.isNotEmpty)
            Positioned(
              right: 16,
              bottom:
                  (_controlsVisible ? 88 : 24) +
                  (roomService.latestPopupMessage != null ? 72 : 0),
              child: GestureDetector(
                onTap: () => setState(() {
                  _isChatOpen = true;
                  _isEpisodesOpen = false;
                  _isPlayerSettingsOpen = false;
                  _lastFullscreenSidebar = 'chat';
                }),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.90),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppColors.accentBright.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.more_horiz_rounded,
                        color: AppColors.accentBright,
                        size: 16,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${roomService.typingUsernames.first} is typing...',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          // Persistent right-side floating chat preview popup when chat is closed
          if (!_isChatOpen && roomService.latestPopupMessage != null)
            Positioned(
              right: 16,
              bottom: _controlsVisible ? 86 : 24,
              child: _buildFloatingChatPopup(roomService),
            ),
          if (_settingsDrawerMounted && !_isFullscreen)
            Positioned.fill(
              child: Builder(
                builder: (drawerCtx) {
                  final screenWidth = MediaQuery.of(drawerCtx).size.width;
                  final drawerWidth =
                      (_isDesktop ? 360.0 : (screenWidth * 0.48)).clamp(
                        280.0,
                        380.0,
                      );
                  final slideAnim =
                      Tween<Offset>(
                        begin: const Offset(1.0, 0.0),
                        end: Offset.zero,
                      ).animate(
                        CurvedAnimation(
                          parent: _settingsDrawerController,
                          curve: AppMotion.easeDrawer,
                        ),
                      );
                  return Stack(
                    children: [
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _closePlayerSettings,
                          child: FadeTransition(
                            opacity: _settingsDrawerController,
                            child: Container(
                              color: Colors.black.withValues(alpha: 0.50),
                            ),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: SlideTransition(
                          position: slideAnim,
                          child: GestureDetector(
                            onTap: () {},
                            child: SizedBox(
                              width: drawerWidth,
                              height: double.infinity,
                              child: _buildPlayerSettingsModalWidget(
                                tab: _playerSettingsTab,
                                isBottomSheet: false,
                                isDrawer: true,
                                onClose: _closePlayerSettings,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEpisodesDrawer() {
    return EpisodesDrawer(
      episodes: _episodes,
      currentEpisodeId: _currentEpisodeId,
      selectedSeason: _selectedSeason,
      availableSeasons: _availableSeasons,
      isLoading: _loadingEpisodes,
      onSelectSeason: (s) {
        setState(() => _selectedSeason = s);
        _loadSeriesData();
      },
      onSelectEpisode: _selectEpisode,
      onClose: () {
        setState(() => _isEpisodesOpen = false);
      },
    );
  }

  Future<void> _handleSelectRecommended(MediaItem item) async {
    final roomService = Provider.of<RoomService>(context, listen: false);
    bool playForParty = false;

    if (roomService.isInParty) {
      final shouldParty = await showAppGlassDialog<bool>(
        context: context,
        builder: (ctx) => Theme(
          data: AppTheme.darkTheme(),
          child: buildAppAlertDialog(
            context: ctx,
            title: Text('Switch to "${item.title}"?'),
            content: Text(
              'You are currently watching "$_currentTitle". Switch for the whole party or watch alone?',
            ),
            actions: [
              buildAppDialogAction(
                context: ctx,
                label: 'Keep Watching',
                onPressed: () => Navigator.of(ctx).pop(null),
              ),
              buildAppDialogAction(
                context: ctx,
                label: 'Watch Alone',
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              buildAppDialogAction(
                context: ctx,
                label: 'Play for Party',
                isPrimary: true,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ),
      );
      if (shouldParty == null) return;
      playForParty = shouldParty;
    } else {
      final confirmSwitch = await showAppGlassDialog<bool>(
        context: context,
        builder: (ctx) => Theme(
          data: AppTheme.darkTheme(),
          child: buildAppAlertDialog(
            context: ctx,
            title: const Text('Switch video?'),
            content: Text(
              'You are currently watching "$_currentTitle". Switch to "${item.title}"?',
            ),
            actions: [
              buildAppDialogAction(
                context: ctx,
                label: 'Keep Watching',
                onPressed: () => Navigator.of(ctx).pop(false),
              ),
              buildAppDialogAction(
                context: ctx,
                label: 'Switch Video',
                isPrimary: true,
                onPressed: () => Navigator.of(ctx).pop(true),
              ),
            ],
          ),
        ),
      );
      if (confirmSwitch != true) return;
    }

    AppToast.show(
      context,
      'Loading "${item.title}"...',
      type: ToastType.info,
      duration: const Duration(seconds: 2),
    );

    try {
      final servers = await ApiService().getServers(item.id);
      if (servers.isEmpty) {
        if (mounted) {
          AppToast.show(
            context,
            'No stream found for "${item.title}"',
            type: ToastType.warning,
          );
        }
        return;
      }
      final srv = servers.first;
      final streamRes = await ApiService().getSources(
        srv.id,
        title: item.title,
      );
      if (streamRes == null || streamRes.sources.isEmpty) {
        if (mounted) {
          AppToast.show(
            context,
            'Stream unavailable for "${item.title}"',
            type: ToastType.warning,
          );
        }
        return;
      }

      if (!mounted) return;
      final preferredQuality = _settingsService?.defaultQuality ?? 'Auto';
      final picked = pickPreferredQualitySource(
        streamRes.sources,
        preferredQuality,
      );
      _resetPerFilmSessionState();
      setState(() {
        _currentTitle = item.title;
        _currentMediaId = item.id;
        _currentPoster = item.poster.trim();
        _details = item;
        _currentSubtitle = null;
        _currentEpisodeId = null;
        _currentStreamUrl = picked.url;
        _currentQuality = picked.quality;
        _currentStreamResult = streamRes;
        _currentServer = srv;
        _isAutoServerMode = true;
        _isPartySynced = playForParty;
      });

      roomService.localActiveMediaId = item.id;
      _openMedia(picked.url, headers: streamRes.headers);

      if (playForParty) {
        roomService.sendChangeMedia(
          item.id,
          item.title,
          picked.url,
          item.id,
          headers: streamRes.headers,
          serverId: srv.id,
          serverName: streamRes.provider ?? srv.name,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          'Failed to load stream: $e',
          type: ToastType.error,
        );
      }
    }
  }

  Widget _buildRecommendedItemCard(MediaItem item) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => _handleSelectRecommended(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  width: 120,
                  height: 68,
                  color: AppColors.surfaceElevated,
                  child: item.poster.isNotEmpty
                      ? Image.network(
                          item.poster,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.movie_rounded,
                            color: Colors.white24,
                          ),
                        )
                      : const Icon(Icons.movie_rounded, color: Colors.white24),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (item.year != null)
                          Text(
                            item.year!,
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.5),
                              fontSize: 11,
                            ),
                          ),
                        if (item.year != null) const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceBorder,
                            borderRadius: BorderRadius.circular(3),
                          ),
                          child: Text(
                            item.quality ?? 'HD',
                            style: const TextStyle(
                              color: AppColors.accentBright,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildZoomMinimap(BuildContext context) {
    const double mapW = 104.0;
    const double mapH = 60.0;
    final scale = _zoomController.scale.clamp(
      1.0,
      VideoZoomController.maxScale,
    );
    final vp = _currentViewportSize(context);
    final winW = (mapW / scale).clamp(18.0, mapW);
    final winH = (mapH / scale).clamp(12.0, mapH);
    final maxPanX = ((scale - 1.0) * vp.width) / 2.0;
    final maxPanY = ((scale - 1.0) * vp.height) / 2.0;
    final normX = maxPanX > 0
        ? (-_zoomController.pan.dx / maxPanX).clamp(-1.0, 1.0)
        : 0.0;
    final normY = maxPanY > 0
        ? (-_zoomController.pan.dy / maxPanY).clamp(-1.0, 1.0)
        : 0.0;
    final left = ((mapW - winW) / 2.0) + (normX * (mapW - winW) / 2.0);
    final top = ((mapH - winH) / 2.0) + (normY * (mapH - winH) / 2.0);

    return Container(
      width: mapW,
      height: mapH,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            width: winW,
            height: winH,
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.accentBright.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: AppColors.accentBright, width: 1.5),
              ),
            ),
          ),
          Positioned(
            right: 4,
            top: 2,
            child: Text(
              '${scale.toStringAsFixed(1)}x',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingChatPopup(RoomService roomService) {
    final msg = roomService.latestPopupMessage!;
    final unread = roomService.unreadCount;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          setState(() {
            _isChatOpen = true;
            _isEpisodesOpen = false;
            _isPlayerSettingsOpen = false;
            _settingsDrawerMounted = false;
            _lastFullscreenSidebar = 'chat';
          });
          roomService.dismissPopup();
        },
        child: Container(
          constraints: const BoxConstraints(maxWidth: 270),
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          decoration: BoxDecoration(
            color: AppColors.surfaceElevated.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: AppColors.accentBright.withValues(alpha: 0.55),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: AppColors.accent,
                child: Text(
                  msg.username.isNotEmpty ? msg.username[0].toUpperCase() : '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      unread > 1
                          ? '${msg.username} (+${unread - 1})'
                          : msg.username,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.accentBright,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      msg.isSpoiler
                          ? 'Spoiler message • Tap to view'
                          : msg.message,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.close_rounded,
                  size: 15,
                  color: Colors.white60,
                ),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                onPressed: roomService.dismissPopup,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFullscreenSidebarContent(
    RoomService roomService,
    String sidebarType,
  ) {
    if (sidebarType == 'settings') {
      return _buildPlayerSettingsModalWidget(
        tab: _playerSettingsTab,
        isBottomSheet: false,
        isDrawer: true,
        isDockedSidebar: true,
        onClose: _closePlayerSettings,
      );
    }
    if (sidebarType == 'episodes') {
      return _buildEpisodesDrawer();
    }
    return RoomChatDrawer(
      roomService: roomService,
      onOpenParty: _createRoomOnDemand,
      onClose: () => setState(() => _isChatOpen = false),
    );
  }

  // --- Mobile Rotated Virtual-Landscape Fullscreen Stage ---
  Widget _buildMobileRotatedStage(
    BuildContext stageCtx,
    RoomService roomService,
    bool isRoomActive,
    Widget videoSlot,
  ) {
    final showChat = _isChatOpen;
    final showEpisodes = _isEpisodesOpen;
    final showSettings = _isPlayerSettingsOpen;
    final hasSidebar =
        !_isFullscreenMorphActive &&
        _isFullscreen &&
        (showChat || showEpisodes || showSettings);
    final activeSidebar = showSettings
        ? 'settings'
        : (showEpisodes
              ? 'episodes'
              : (showChat ? 'chat' : _lastFullscreenSidebar));
    final logicalWidth = MediaQuery.of(stageCtx).size.width;

    return Stack(
      fit: StackFit.expand,
      children: [
        videoSlot,
        if (hasSidebar) ...[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                _isChatOpen = false;
                _isEpisodesOpen = false;
                _isPlayerSettingsOpen = false;
              }),
              child: Container(color: Colors.black54),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: (logicalWidth * 0.44).clamp(280.0, 360.0),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: 0.96),
                border: const Border(
                  left: BorderSide(color: AppColors.surfaceBorder),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.6),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: _buildFullscreenSidebarContent(roomService, activeSidebar),
            ),
          ),
        ],
      ],
    );
  }

  // --- Layout: Fullscreen Mode ---
  Widget _buildFullscreenLayout(
    RoomService roomService,
    bool isRoomActive, {
    Widget? videoSlot,
  }) {
    final showChat = _isChatOpen;
    final showEpisodes = _isEpisodesOpen;
    final showSettings = _isPlayerSettingsOpen;
    final hasSidebar = showChat || showEpisodes || showSettings;
    final activeSidebar = showSettings
        ? 'settings'
        : (showEpisodes
              ? 'episodes'
              : (showChat ? 'chat' : _lastFullscreenSidebar));
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 700;

    if (isMobile) {
      // Mobile Overlay Drawer (does not squeeze 16:9 video or overflow)
      return Stack(
        children: [
          Positioned.fill(
            child:
                videoSlot ??
                _buildVideoPlayerWithHUD(roomService, isRoomActive),
          ),
          if (hasSidebar) ...[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _isChatOpen = false;
                  _isEpisodesOpen = false;
                  _isPlayerSettingsOpen = false;
                }),
                child: Container(color: Colors.black54),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: (screenWidth * 0.82).clamp(260.0, 340.0),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.96),
                  border: const Border(
                    left: BorderSide(color: AppColors.surfaceBorder),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.6),
                      blurRadius: 20,
                    ),
                  ],
                ),
                child: _buildFullscreenSidebarContent(
                  roomService,
                  activeSidebar,
                ),
              ),
            ),
          ],
        ],
      );
    }

    // Two-Pane Side-by-Side in Fullscreen (consistent across Episodes, Settings, and Chat)
    final sidebarWidth = (screenWidth * 0.44).clamp(300.0, 360.0);
    return Row(
      children: [
        Expanded(
          child:
              videoSlot ?? _buildVideoPlayerWithHUD(roomService, isRoomActive),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 420),
          curve: AppMotion.easeOut,
          width: hasSidebar ? sidebarWidth : 0,
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: hasSidebar
                ? const Border(left: BorderSide(color: AppColors.surfaceBorder))
                : null,
          ),
          child: ClipRect(
            child: OverflowBox(
              minWidth: sidebarWidth,
              maxWidth: sidebarWidth,
              alignment: Alignment.topRight,
              child: IgnorePointer(
                ignoring: !hasSidebar,
                child: TickerMode(
                  enabled: hasSidebar,
                  child: _buildFullscreenSidebarContent(
                    roomService,
                    activeSidebar,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  DownloadService? _tryDownloadService(BuildContext ctx, {bool listen = true}) {
    try {
      return Provider.of<DownloadService>(ctx, listen: listen);
    } catch (_) {
      return null;
    }
  }

  List<Episode> get _filteredEpisodeGridList {
    final qRaw = _episodeGridQuery.trim().toLowerCase();
    if (qRaw.isEmpty) return _episodes;
    final qNum = qRaw.replaceAll(RegExp(r'[^0-9]'), '');
    return _episodes.where((ep) {
      final numStr = ep.number.toString();
      if (qNum.isNotEmpty && numStr == qNum) return true;
      if (qNum.isNotEmpty &&
          numStr.contains(qNum) &&
          (qRaw == numStr ||
              qRaw.startsWith('ep') ||
              qRaw.startsWith('e$qNum'))) {
        return true;
      }
      return ep.title.toLowerCase().contains(qRaw) ||
          (ep.overview?.toLowerCase().contains(qRaw) ?? false) ||
          'ep $numStr'.contains(qRaw);
    }).toList();
  }

  Widget _buildEpisodeGridSearchBar({
    EdgeInsetsGeometry padding = const EdgeInsets.symmetric(
      horizontal: 20,
      vertical: 6,
    ),
  }) {
    if (_episodes.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: TextField(
        controller: _episodeGridSearchCtrl,
        onChanged: (v) => setState(() => _episodeGridQuery = v),
        style: const TextStyle(color: Colors.white, fontSize: 13),
        decoration: InputDecoration(
          hintText: 'Search episode number or title...',
          hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: Colors.white54,
            size: 17,
          ),
          suffixIcon: _episodeGridQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Colors.white54,
                    size: 16,
                  ),
                  onPressed: () {
                    _episodeGridSearchCtrl.clear();
                    setState(() => _episodeGridQuery = '');
                  },
                )
              : null,
          isDense: true,
          filled: true,
          fillColor: Colors.white.withValues(alpha: 0.06),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 8,
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.surfaceBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.surfaceBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: AppColors.accentBright),
          ),
        ),
      ),
    );
  }

  Future<void> _openInPlayerDownloadSheet() async {
    final dlSvc = _tryDownloadService(context, listen: false);
    if (dlSvc == null || kIsWeb || _isOffline) return;

    final item =
        _details ??
        MediaItem(
          id: _currentMediaId,
          title: _currentTitle,
          type: _isSeries ? 'tv' : 'movie',
          poster: _effectivePoster,
        );
    final Episode? activeEp = _isSeries && _episodes.isNotEmpty
        ? _episodes.firstWhere(
            (e) => e.id == _currentEpisodeId,
            orElse: () => _episodes.first,
          )
        : null;

    final defaultPref = _settingsService?.defaultQuality ?? 'Best';
    String selectedQuality = (defaultPref == 'Auto' || defaultPref.isEmpty)
        ? 'Best'
        : defaultPref;

    final autoOpt = Server(id: '__auto__', name: 'Auto (Best)', badge: 'Best');
    final serverChoices = <Server>[
      autoOpt,
      ..._availableServers.where((s) => !s.id.contains('-srv-dub-')).take(5),
    ];
    Server selectedDlServer = (_currentServer != null)
        ? serverChoices.firstWhere(
            (s) => s.id == _currentServer!.id,
            orElse: () => _currentServer!,
          )
        : autoOpt;
    if (!serverChoices.any((s) => s.id == selectedDlServer.id)) {
      serverChoices.insert(1, selectedDlServer);
    }

    final chosen =
        await showAppGlassSheet<
          ({String quality, String? serverId, String serverName})
        >(
          context: context,
          isScrollControlled: true,
          grabber: true,
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setSheetState) {
              final palette = AppColors.of(ctx);
              const options = [
                (key: 'Best', desc: 'Highest available bitrate'),
                (key: '1080p', desc: 'Full HD (1080p)'),
                (key: '720p', desc: 'HD balanced size (720p)'),
                (key: '480p', desc: 'Data saver (480p SD)'),
                (key: '360p', desc: 'Smallest & fastest (360p)'),
              ];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    activeEp != null
                        ? 'Download E${activeEp.number} • $_currentTitle'
                        : 'Download "$_currentTitle"',
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Source: ${selectedDlServer.id == _currentServer?.id ? '${selectedDlServer.name} (Currently Playing)' : selectedDlServer.name}',
                    style: TextStyle(
                      color: palette.accentBright,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: serverChoices.map((srv) {
                        final sel = srv.id == selectedDlServer.id;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(AppRadii.pill),
                            onTap: () =>
                                setSheetState(() => selectedDlServer = srv),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: sel
                                    ? AppColors.accent.withValues(
                                        alpha: palette.isDark ? 0.52 : 0.85,
                                      )
                                    : (palette.isDark
                                              ? Colors.white
                                              : Colors.black)
                                          .withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                border: Border.all(
                                  color: sel
                                      ? AppColors.accentBright
                                      : palette.surfaceBorder,
                                ),
                              ),
                              child: Text(
                                srv.name,
                                style: TextStyle(
                                  color: sel
                                      ? Colors.white
                                      : palette.textSecondary,
                                  fontSize: 11.5,
                                  fontWeight: sel
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...options.map((opt) {
                    final sel =
                        selectedQuality.toLowerCase() == opt.key.toLowerCase();
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: sel
                            ? AppColors.accent.withValues(alpha: 0.28)
                            : (palette.isDark ? Colors.white : Colors.black)
                                  .withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: sel
                              ? AppColors.accentBright
                              : palette.glassBorder,
                        ),
                      ),
                      child: ListTile(
                        dense: true,
                        title: Text(
                          opt.key,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                        subtitle: Text(
                          opt.desc,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                        trailing: sel
                            ? const Icon(
                                Icons.check_circle_rounded,
                                color: AppColors.accentBright,
                                size: 19,
                              )
                            : null,
                        onTap: () =>
                            setSheetState(() => selectedQuality = opt.key),
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.download_rounded, size: 19),
                    label: Text(
                      'Start Download ($selectedQuality)',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                      ),
                    ),
                    onPressed: () => Navigator.of(ctx).pop((
                      quality: selectedQuality,
                      serverId: selectedDlServer.id == '__auto__'
                          ? null
                          : selectedDlServer.id,
                      serverName: selectedDlServer.name,
                    )),
                  ),
                ],
              );
            },
          ),
        );

    if (chosen == null || !mounted) return;
    final usePreResolved =
        chosen.serverId != null && chosen.serverId == _currentServer?.id;
    if (activeEp != null) {
      await dlSvc.enqueueEpisodeDownload(
        item: item,
        episode: activeEp,
        quality: chosen.quality,
        serverId: chosen.serverId,
        serverName: chosen.serverId == null ? null : chosen.serverName,
      );
      if (mounted) {
        AppToast.show(
          context,
          'Downloading E${activeEp.number} (${chosen.quality} • ${chosen.serverName})',
          type: ToastType.success,
        );
      }
    } else {
      await dlSvc.enqueueMovieDownload(
        item: item,
        quality: chosen.quality,
        serverId: chosen.serverId,
        serverName: chosen.serverId == null ? null : chosen.serverName,
        preResolvedStream: usePreResolved ? _currentStreamResult : null,
      );
      if (mounted) {
        AppToast.show(
          context,
          'Downloading "$_currentTitle" (${chosen.quality} • ${chosen.serverName})',
          type: ToastType.success,
        );
      }
    }
  }

  // --- Layout: YouTube-Style Windowed Desktop ---
  Widget _buildYouTubeDesktopLayout(
    RoomService roomService,
    bool isRoomActive, {
    Widget? videoSlot,
  }) {
    final settings = Provider.of<SettingsService>(context);
    final ambientOn = settings.ambientMode && !_isFullscreen;
    final filteredEps = _filteredEpisodeGridList;

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 360,
          height: 640,
          child: AmbientVideoBackdrop(
            imageUrl: _effectivePoster,
            player: _player,
            enabled: ambientOn,
            isPlaying: _player.state.playing,
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Container(
                        color: Colors.black,
                        child:
                            videoSlot ??
                            _buildVideoPlayerWithHUD(roomService, isRoomActive),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 16,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _currentTitle,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (_currentSubtitle != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              _currentSubtitle!,
                              style: TextStyle(
                                color: AppColors.accentBright.withOpacity(0.95),
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.accent.withOpacity(0.28),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  _isOffline
                                      ? 'Offline Ready'
                                      : _effectiveQualityDisplay,
                                  style: const TextStyle(
                                    color: AppColors.accentBright,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              if (!_isOffline)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.08),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: Colors.white12),
                                  ),
                                  child: Text(
                                    _activeSourceLabel,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              if (!_isOffline && !kIsWeb)
                                Builder(
                                  builder: (ctx) {
                                    final dlSvc = _tryDownloadService(ctx);
                                    if (dlSvc == null)
                                      return const SizedBox.shrink();
                                    final task = dlSvc.findTask(
                                      _currentMediaId,
                                      episodeId: _currentEpisodeId,
                                    );
                                    final isDone =
                                        task?.status ==
                                            DownloadStatus.completed &&
                                        task?.localVideoPath != null;
                                    final isActive = task?.isActive ?? false;
                                    return OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: isDone
                                            ? Colors.greenAccent
                                            : Colors.white,
                                        backgroundColor: isDone
                                            ? Colors.greenAccent.withValues(
                                                alpha: 0.14,
                                              )
                                            : Colors.white.withValues(
                                                alpha: 0.06,
                                              ),
                                        side: BorderSide(
                                          color: isDone
                                              ? Colors.greenAccent.withValues(
                                                  alpha: 0.5,
                                                )
                                              : AppColors.surfaceBorder,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                        ),
                                      ),
                                      icon: isActive
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: AppColors.accentBright,
                                              ),
                                            )
                                          : Icon(
                                              isDone
                                                  ? Icons.offline_pin_rounded
                                                  : Icons.download_rounded,
                                              size: 17,
                                            ),
                                      label: Text(
                                        isDone
                                            ? 'Downloaded'
                                            : (isActive
                                                  ? '${((task?.progress ?? 0) * 100).round()}%'
                                                  : 'Download'),
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      onPressed: isDone || isActive
                                          ? null
                                          : _openInPlayerDownloadSheet,
                                    );
                                  },
                                ),
                              if (Theme.of(context).brightness ==
                                  Brightness.dark)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: settings.ambientMode
                                        ? AppColors.accentBright
                                        : Colors.white70,
                                    backgroundColor: settings.ambientMode
                                        ? AppColors.accent.withValues(
                                            alpha: 0.20,
                                          )
                                        : Colors.white.withValues(alpha: 0.05),
                                    side: BorderSide(
                                      color: settings.ambientMode
                                          ? AppColors.accentBright.withValues(
                                              alpha: 0.55,
                                            )
                                          : AppColors.surfaceBorder,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.blur_on_rounded,
                                    size: 17,
                                  ),
                                  label: const Text(
                                    'Ambient',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  onPressed: () => settings.setAmbientMode(
                                    !settings.ambientMode,
                                  ),
                                ),
                              if (!isRoomActive && !_isOffline)
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppColors.accent
                                        .withOpacity(0.28),
                                    foregroundColor: Colors.white,
                                    elevation: 0,
                                    side: const BorderSide(
                                      color: AppColors.accentMid,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.group_add_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Watch Party'),
                                  onPressed: _createRoomOnDemand,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // TV Series Seasons & Episodes Grid
                    if (_isSeries) ...[
                      const Divider(color: Colors.white10),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            const Text(
                              'Seasons & Episodes',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(width: 16),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.white12),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<int>(
                                  value: _selectedSeason,
                                  dropdownColor: AppColors.surfaceElevated,
                                  icon: const Icon(
                                    Icons.arrow_drop_down,
                                    color: AppColors.accent,
                                  ),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                  items: _availableSeasons.map((s) {
                                    return DropdownMenuItem<int>(
                                      value: s,
                                      child: Text('Season $s'),
                                    );
                                  }).toList(),
                                  onChanged: (val) {
                                    if (val != null && val != _selectedSeason) {
                                      setState(() => _selectedSeason = val);
                                      _loadSeriesData();
                                    }
                                  },
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _buildEpisodeGridSearchBar(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: _loadingEpisodes
                            ? const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: EpisodeGridSkeleton(
                                  crossAxisCount: 6,
                                  count: 12,
                                ),
                              )
                            : _episodes.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.all(16),
                                child: Text(
                                  'No episodes found.',
                                  style: TextStyle(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              )
                            : filteredEps.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text(
                                  'No episodes match "$_episodeGridQuery".',
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              )
                            : GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 6,
                                      childAspectRatio: 1.4,
                                      crossAxisSpacing: 8,
                                      mainAxisSpacing: 8,
                                    ),
                                itemCount: filteredEps.length,
                                itemBuilder: (ctx, idx) {
                                  final ep = filteredEps[idx];
                                  final isPlaying =
                                      ep.id == _currentEpisodeId ||
                                      (_currentEpisodeId == null &&
                                          idx == 0 &&
                                          _episodeGridQuery.isEmpty);
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => _selectEpisode(ep),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: isPlaying
                                            ? AppColors.accent
                                            : AppColors.surfaceElevated,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: isPlaying
                                              ? AppColors.accent
                                              : Colors.white12,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        'EP ${ep.number}',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: isPlaying
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ],
                ),
              ),
            ),

            // Right Sidebar: Tabs for Recommended & Chat
            Container(
              width: 360,
              decoration: const BoxDecoration(
                color: AppColors.surface,
                border: Border(
                  left: BorderSide(color: AppColors.surfaceBorder),
                ),
              ),
              child: Column(
                children: [
                  Container(
                    height: 48,
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: AppColors.surfaceBorder),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _selectedRightTab = 1),
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                border: Border(
                                  bottom: BorderSide(
                                    color: _selectedRightTab == 1
                                        ? AppColors.accent
                                        : Colors.transparent,
                                    width: 2,
                                  ),
                                ),
                              ),
                              child: Text(
                                'Recommended',
                                style: TextStyle(
                                  color: _selectedRightTab == 1
                                      ? AppColors.accentBright
                                      : Colors.white70,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (isRoomActive)
                          Expanded(
                            child: InkWell(
                              onTap: () =>
                                  setState(() => _selectedRightTab = 2),
                              child: Container(
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      color: _selectedRightTab == 2
                                          ? AppColors.accent
                                          : Colors.transparent,
                                      width: 2,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  'Chat',
                                  style: TextStyle(
                                    color: _selectedRightTab == 2
                                        ? AppColors.accentBright
                                        : Colors.white70,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Sidebar Body
                  Expanded(
                    child: _selectedRightTab == 2 && isRoomActive
                        ? RoomChatDrawer(
                            roomService: roomService,
                            onClose: () =>
                                setState(() => _selectedRightTab = 1),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: _recommended.length,
                            itemBuilder: (context, i) =>
                                _buildRecommendedItemCard(_recommended[i]),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // --- Layout: YouTube-Style Mobile / Narrow View ---
  Widget _buildYouTubeMobileLayout(
    RoomService roomService,
    bool isRoomActive, {
    Widget? videoSlot,
  }) {
    final settings = Provider.of<SettingsService>(context);
    final ambientOn = settings.ambientMode && !_isFullscreen;
    final filteredEps = _filteredEpisodeGridList;

    final topInset = MediaQuery.of(context).padding.top;
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          top: topInset,
          left: 0,
          right: 0,
          height: 540,
          child: AmbientVideoBackdrop(
            imageUrl: _effectivePoster,
            player: _player,
            enabled: ambientOn,
            isPlaying: _player.state.playing,
          ),
        ),
        if (topInset > 0)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: topInset,
            child: const ColoredBox(color: Colors.black),
          ),
        SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Top 16:9 Video Player (Sticky)
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  color: Colors.black,
                  child:
                      videoSlot ??
                      _buildVideoPlayerWithHUD(roomService, isRoomActive),
                ),
              ),

              // Scrollable Bottom Body
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _currentTitle,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (_currentSubtitle != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                _currentSubtitle!,
                                style: const TextStyle(
                                  color: AppColors.accentBright,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.accent.withValues(
                                      alpha: 0.25,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    _isOffline
                                        ? 'Offline Ready'
                                        : _effectiveQualityDisplay,
                                    style: const TextStyle(
                                      color: AppColors.accentBright,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (!_isOffline)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(
                                        alpha: 0.08,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: Colors.white12),
                                    ),
                                    child: Text(
                                      _activeSourceLabel,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                if (!_isOffline && !kIsWeb)
                                  Builder(
                                    builder: (ctx) {
                                      final dlSvc = _tryDownloadService(ctx);
                                      if (dlSvc == null)
                                        return const SizedBox.shrink();
                                      final task = dlSvc.findTask(
                                        _currentMediaId,
                                        episodeId: _currentEpisodeId,
                                      );
                                      final isDone =
                                          task?.status ==
                                              DownloadStatus.completed &&
                                          task?.localVideoPath != null;
                                      final isActive = task?.isActive ?? false;
                                      return InkWell(
                                        borderRadius: BorderRadius.circular(18),
                                        onTap: isDone || isActive
                                            ? null
                                            : _openInPlayerDownloadSheet,
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDone
                                                ? Colors.greenAccent.withValues(
                                                    alpha: 0.14,
                                                  )
                                                : Colors.white.withValues(
                                                    alpha: 0.08,
                                                  ),
                                            borderRadius: BorderRadius.circular(
                                              18,
                                            ),
                                            border: Border.all(
                                              color: isDone
                                                  ? Colors.greenAccent
                                                        .withValues(alpha: 0.5)
                                                  : AppColors.surfaceBorder,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (isActive)
                                                const SizedBox(
                                                  width: 12,
                                                  height: 12,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                        color: AppColors
                                                            .accentBright,
                                                      ),
                                                )
                                              else
                                                Icon(
                                                  isDone
                                                      ? Icons
                                                            .offline_pin_rounded
                                                      : Icons.download_rounded,
                                                  color: isDone
                                                      ? Colors.greenAccent
                                                      : Colors.white,
                                                  size: 15,
                                                ),
                                              const SizedBox(width: 5),
                                              Text(
                                                isDone
                                                    ? 'Saved'
                                                    : (isActive
                                                          ? '${((task?.progress ?? 0) * 100).round()}%'
                                                          : 'Download'),
                                                style: TextStyle(
                                                  color: isDone
                                                      ? Colors.greenAccent
                                                      : Colors.white,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                if (Theme.of(context).brightness ==
                                    Brightness.dark)
                                  InkWell(
                                    borderRadius: BorderRadius.circular(18),
                                    onTap: () => settings.setAmbientMode(
                                      !settings.ambientMode,
                                    ),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: settings.ambientMode
                                            ? AppColors.accent.withValues(
                                                alpha: 0.22,
                                              )
                                            : Colors.white.withValues(
                                                alpha: 0.06,
                                              ),
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                          color: settings.ambientMode
                                              ? AppColors.accentBright
                                                    .withValues(alpha: 0.55)
                                              : AppColors.surfaceBorder,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.blur_on_rounded,
                                            color: settings.ambientMode
                                                ? AppColors.accentBright
                                                : Colors.white70,
                                            size: 15,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            'Ambient',
                                            style: TextStyle(
                                              color: settings.ambientMode
                                                  ? AppColors.accentBright
                                                  : Colors.white70,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // Live Chat Bar on Mobile if Room is Active
                      if (isRoomActive)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 4,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => _openMobileChatSheet(roomService),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: AppColors.surfaceBorder,
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    color: AppColors.accentBright,
                                    size: 16,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Watch Party Chat (${roomService.state?.recentChat.length ?? 0})',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const Spacer(),
                                  const Text(
                                    'Open',
                                    style: TextStyle(
                                      color: AppColors.accentBright,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    color: AppColors.accentBright,
                                    size: 12,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                      // Seasons & Episodes Grid (Inline below player - NO modal)
                      if (_isSeries) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Episodes',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (_availableSeasons.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.surfaceElevated,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: Colors.white12),
                                  ),
                                  child: DropdownButtonHideUnderline(
                                    child: DropdownButton<int>(
                                      value: _selectedSeason,
                                      dropdownColor: AppColors.surfaceElevated,
                                      icon: const Icon(
                                        Icons.arrow_drop_down,
                                        color: AppColors.accent,
                                      ),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                      items: _availableSeasons.map((s) {
                                        return DropdownMenuItem<int>(
                                          value: s,
                                          child: Text('Season $s'),
                                        );
                                      }).toList(),
                                      onChanged: (val) {
                                        if (val != null &&
                                            val != _selectedSeason) {
                                          setState(() => _selectedSeason = val);
                                          _loadSeriesData();
                                        }
                                      },
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _buildEpisodeGridSearchBar(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _loadingEpisodes
                              ? const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 8),
                                  child: EpisodeGridSkeleton(
                                    crossAxisCount: 5,
                                    count: 10,
                                  ),
                                )
                              : _episodes.isEmpty
                              ? const Padding(
                                  padding: EdgeInsets.all(12),
                                  child: Text(
                                    'No episodes found.',
                                    style: TextStyle(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                )
                              : filteredEps.isEmpty
                              ? Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(
                                    'No episodes match "$_episodeGridQuery".',
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                )
                              : GridView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  gridDelegate:
                                      const SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: 5,
                                        childAspectRatio: 1.3,
                                        crossAxisSpacing: 8,
                                        mainAxisSpacing: 8,
                                      ),
                                  itemCount: filteredEps.length,
                                  itemBuilder: (ctx, idx) {
                                    final ep = filteredEps[idx];
                                    final isPlaying =
                                        ep.id == _currentEpisodeId ||
                                        (_currentEpisodeId == null &&
                                            idx == 0 &&
                                            _episodeGridQuery.isEmpty);
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(8),
                                      onTap: () => _selectEpisode(ep),
                                      child: Container(
                                        decoration: BoxDecoration(
                                          color: isPlaying
                                              ? AppColors.accent
                                              : AppColors.surfaceElevated,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: isPlaying
                                                ? AppColors.accent
                                                : Colors.white12,
                                          ),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          'EP ${ep.number}',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: isPlaying
                                                ? FontWeight.bold
                                                : FontWeight.w600,
                                            fontSize: 12.5,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],

                      const SizedBox(height: 16),
                      const Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Text(
                          'Recommended',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _recommended.length,
                        itemBuilder: (context, i) =>
                            _buildRecommendedItemCard(_recommended[i]),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final roomService = Provider.of<RoomService>(context);
    final playbackService = Provider.of<PlaybackService>(context);
    final isRoomActive =
        roomService.isConnected ||
        (_currentRoomCode != null && _currentRoomCode!.isNotEmpty);

    if (!kIsWeb && Platform.isAndroid && playbackService.isInAndroidPip) {
      if (playbackService.effectivePipController == _controller) {
        return const Scaffold(
          backgroundColor: Colors.black,
          body: SizedBox.shrink(),
        );
      }
      return Scaffold(
        backgroundColor: Colors.black,
        body: _buildVideoPlayerWithHUD(
          roomService,
          isRoomActive,
          isAndroidPip: true,
        ),
      );
    }

    final Widget videoPlayerBox = (_isPinnedOnTop && _detachedSession != null)
        ? Container(
            key: _videoSurfaceHostKey,
            color: const Color(0xFF0E0509),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.22),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.accentBright.withValues(alpha: 0.45),
                        ),
                      ),
                      child: const Icon(
                        Icons.picture_in_picture_alt_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Playing in Detached Window',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Video is floating above all windows.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(
                            Icons.open_in_full_rounded,
                            size: 18,
                          ),
                          label: const Text('Return to Main Window'),
                          onPressed: _togglePinOnTop,
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.close_rounded, size: 18),
                          label: const Text('Close Detached'),
                          onPressed: () => _detachedSession?.requestClose(),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          )
        : KeyedSubtree(
            key: _videoSurfaceHostKey,
            child: _isDetachingMorph
                ? AnimatedBuilder(
                    animation: _detachMorphController,
                    builder: (context, child) {
                      final t = Curves.easeInOutCubic.transform(
                        _detachMorphController.value.clamp(0.0, 1.0),
                      );
                      final sz = MediaQuery.of(context).size;
                      final scale = lerpDouble(1.0, 0.36, t)!;
                      final dx = lerpDouble(0.0, sz.width * 0.28, t)!;
                      final dy = lerpDouble(0.0, sz.height * 0.28, t)!;
                      final opacity = lerpDouble(1.0, 0.15, t)!;
                      return Transform.translate(
                        offset: Offset(dx, dy),
                        child: Transform.scale(
                          scale: scale,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18.0 * t),
                            child: Opacity(opacity: opacity, child: child),
                          ),
                        ),
                      );
                    },
                    child: _buildVideoPlayerWithHUD(roomService, isRoomActive),
                  )
                : _buildVideoPlayerWithHUD(roomService, isRoomActive),
          );

    final bool isMinimizingOrRestoring =
        _isMinimizing || _minimizeController.value > 0.0;

    Widget buildNonFullscreenBody({Widget? slot}) {
      return LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 950) {
            return _buildYouTubeDesktopLayout(
              roomService,
              isRoomActive,
              videoSlot: slot,
            );
          }
          return _buildYouTubeMobileLayout(
            roomService,
            isRoomActive,
            videoSlot: slot,
          );
        },
      );
    }

    final mqBuild = MediaQuery.of(context);
    final bool isHardwareLandscape =
        !_isDesktop && mqBuild.size.width > mqBuild.size.height;

    Widget bodyContent;
    if (isMinimizingOrRestoring) {
      final mq = MediaQuery.of(context);
      final screenSize = mq.size;
      final targets = FloatingMiniPlayer.computeTargetRects(
        screenSize,
        mq.padding,
      );
      final nonFsRect = _computeNonFullscreenPlayerRect(context);

      bodyContent = AnimatedBuilder(
        animation: _minimizeController,
        builder: (context, _) {
          final t = _minimizeController.value.clamp(0.0, 1.0);
          final startRect = _minimizeStartRect ?? nonFsRect;
          final currentRect =
              Rect.lerp(startRect, targets.videoRect, t) ?? startRect;
          final bgOpacity = (1.0 - t * 1.4).clamp(0.0, 1.0);
          final barReveal = ((t - 0.35) / 0.65).clamp(0.0, 1.0);

          return Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: Opacity(
                  opacity: bgOpacity,
                  child: Container(
                    color: Colors.black,
                    child: Transform.translate(
                      offset: Offset(0, 26.0 * t),
                      child: buildNonFullscreenBody(
                        slot: const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ),
              ),
              if (barReveal > 0.0)
                Positioned.fromRect(
                  rect: targets.barRect,
                  child: Opacity(
                    opacity: barReveal,
                    child: LiquidGlassCard(
                      borderRadius: targets.barHeight / 2.0,
                      height: targets.barHeight,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          targets.thumbWidth + 14,
                          10,
                          16,
                          10,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _currentTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (_currentSubtitle != null &&
                                _currentSubtitle!.isNotEmpty)
                              Text(
                                _currentSubtitle!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.accentBright,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned.fromRect(
                rect: currentRect,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(13.0 * t),
                  child: videoPlayerBox,
                ),
              ),
            ],
          );
        },
      );
    } else if (_isDesktop && _isFullscreenMorphActive) {
      // Desktop fullscreen uses the single-step _windowCover blackout instead of a double morph.
      bodyContent = _isFullscreen
          ? _buildFullscreenLayout(
              roomService,
              isRoomActive,
              videoSlot: videoPlayerBox,
            )
          : buildNonFullscreenBody(slot: videoPlayerBox);
    } else if (!_isDesktop &&
        !isHardwareLandscape &&
        (_isFullscreenMorphActive ||
            (_isFullscreen && !_isNativeMobileLandscape))) {
      // First hybrid implementation: virtual landscape morph stage before OS jumpcut completes
      final mq = mqBuild;
      final screenSize = mq.size;
      final nonFsRect = _computeNonFullscreenPlayerRect(context);

      bodyContent = AnimatedBuilder(
        animation: _fullscreenAnimController,
        builder: (context, _) {
          final rawT = _isFullscreenMorphActive
              ? _fullscreenAnimController.value.clamp(0.0, 1.0)
              : 1.0;
          final t = const Cubic(0.22, 1.0, 0.36, 1.0).transform(rawT);
          final startR = _fullscreenMorphEntering
              ? (_morphStartRect ?? nonFsRect)
              : (_savedPortraitVideoRect ?? nonFsRect);
          final targetCenter = Offset(
            screenSize.width / 2.0,
            screenSize.height / 2.0,
          );
          final curCenter =
              Offset.lerp(startR.center, targetCenter, t) ?? targetCenter;
          final curW =
              lerpDouble(startR.width, screenSize.height, t) ??
              screenSize.height;
          final curH =
              lerpDouble(startR.height, screenSize.width, t) ??
              screenSize.width;
          final angle = (math.pi / 2.0) * t;
          final liftingFromMini =
              _fullscreenMorphEntering && widget.startFromRect != null;
          final cornerRadius = liftingFromMini ? 13.0 * (1.0 - t) : 0.0;
          final detailsOpacity = (1.0 - t * 1.8).clamp(0.0, 1.0);
          final landscapePadding = EdgeInsets.lerp(
            EdgeInsets.zero,
            EdgeInsets.only(
              left: mq.viewPadding.top,
              right: mq.viewPadding.bottom,
            ),
            t,
          )!;

          return Stack(
            fit: StackFit.expand,
            children: [
              if (liftingFromMini)
                IgnorePointer(
                  child: Container(
                    color: Colors.black.withValues(
                      alpha: (t * 1.4).clamp(0.0, 1.0),
                    ),
                  ),
                )
              else ...[
                Container(color: Colors.black),
                if (detailsOpacity > 0.0)
                  IgnorePointer(
                    child: Opacity(
                      opacity: detailsOpacity,
                      child: buildNonFullscreenBody(
                        slot: const SizedBox.shrink(),
                      ),
                    ),
                  ),
              ],
              Positioned(
                left: curCenter.dx - curW / 2.0,
                top: curCenter.dy - curH / 2.0,
                width: curW,
                height: curH,
                child: Transform.rotate(
                  angle: angle,
                  child: MediaQuery(
                    data: mq.copyWith(
                      size: Size(curW, curH),
                      padding: landscapePadding,
                    ),
                    child: Builder(
                      builder: (stageCtx) => ClipRRect(
                        borderRadius: BorderRadius.circular(cornerRadius),
                        child: _buildMobileRotatedStage(
                          stageCtx,
                          roomService,
                          isRoomActive,
                          videoPlayerBox,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    } else if (_isFullscreen ||
        (!_isDesktop && isHardwareLandscape && _isFullscreenMorphActive)) {
      bodyContent = _buildFullscreenLayout(
        roomService,
        isRoomActive,
        videoSlot: videoPlayerBox,
      );
    } else {
      bodyContent = buildNonFullscreenBody(slot: videoPlayerBox);
    }

    return PopScope(
      canPop: _readyToPop,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        await _handleBack();
      },
      child: Scaffold(
        backgroundColor:
            (isMinimizingOrRestoring ||
                (_fullscreenMorphEntering &&
                    _isFullscreenMorphActive &&
                    widget.startFromRect != null))
            ? Colors.transparent
            : Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            bodyContent,
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_windowCover,
                child: AnimatedOpacity(
                  opacity: _windowCover ? 1.0 : 0.0,
                  duration: Duration(milliseconds: _windowCover ? 160 : 240),
                  curve: Curves.easeInOut,
                  child: const ColoredBox(color: Colors.black),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CastTvDialog extends StatefulWidget {
  final DLNAManager searcher;
  final String streamUrl;
  final String title;
  final ValueChanged<String> onCastStarted;

  const _CastTvDialog({
    required this.searcher,
    required this.streamUrl,
    required this.title,
    required this.onCastStarted,
  });

  @override
  State<_CastTvDialog> createState() => _CastTvDialogState();
}

class _CastTvDialogState extends State<_CastTvDialog> {
  Map<String, DLNADevice> _devices = {};
  bool _scanning = true;
  String? _connectingId;

  @override
  void initState() {
    super.initState();
    _startScan();
  }

  Future<void> _startScan() async {
    try {
      final mgr = await widget.searcher.start();
      mgr.devices.stream.listen((deviceList) {
        if (mounted) {
          setState(() {
            _devices = Map<String, DLNADevice>.from(deviceList);
            _scanning = false;
          });
        }
      });
      Future.delayed(const Duration(seconds: 6), () {
        if (mounted && _scanning) {
          setState(() => _scanning = false);
        }
      });
    } catch (_) {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  void dispose() {
    try {
      widget.searcher.stop();
    } catch (_) {}
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _devices.entries.toList();
    return buildAppAlertDialog(
      context: context,
      width: 340,
      title: Row(
        children: [
          const Icon(
            Icons.cast_connected_rounded,
            color: AppColors.accentBright,
            size: 22,
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Cast to TV',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          if (_scanning)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.accentBright,
              ),
            ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!kIsWeb && Platform.isMacOS)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppColors.accent.withValues(alpha: 0.3),
                ),
              ),
              child: const Text(
                'macOS Tip: You can also use Control Center -> Screen Mirroring / AirPlay for Apple TV.',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                _scanning
                    ? 'Scanning local Wi-Fi for Smart TVs & DLNA receivers...'
                    : 'No DLNA TVs found on Wi-Fi. Make sure your TV is on the same network.',
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
            )
          else
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (MediaQuery.of(context).size.height * 0.42).clamp(
                  110.0,
                  240.0,
                ),
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: entries.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (ctx, idx) {
                  final key = entries[idx].key;
                  final dev = entries[idx].value;
                  final name = dev.info.friendlyName.isNotEmpty
                      ? dev.info.friendlyName
                      : key;
                  final isConnecting = _connectingId == key;
                  return Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.tv_rounded,
                        color: AppColors.accentBright,
                        size: 20,
                      ),
                      title: Text(
                        name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: Text(
                        dev.info.deviceType,
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 11,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: isConnecting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.accentBright,
                              ),
                            )
                          : const Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white70,
                            ),
                      onTap: isConnecting
                          ? null
                          : () async {
                              setState(() => _connectingId = key);
                              try {
                                await dev.setUrl(
                                  widget.streamUrl,
                                  title: widget.title,
                                );
                                await dev.play();
                                if (ctx.mounted) Navigator.of(ctx).pop();
                                widget.onCastStarted(name);
                              } catch (e) {
                                if (mounted) {
                                  setState(() => _connectingId = null);
                                  AppToast.show(
                                    context,
                                    'Cast failed: $e',
                                    type: ToastType.error,
                                  );
                                }
                              }
                            },
                    ),
                  );
                },
              ),
            ),
        ],
      ),
      actions: [
        buildAppDialogAction(
          context: context,
          label: 'Rescan',
          isPrimary: true,
          onPressed: () {
            setState(() => _scanning = true);
            _startScan();
          },
        ),
        buildAppDialogAction(
          context: context,
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
