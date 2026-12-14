import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;
import 'package:dio/dio.dart';
import 'package:dlna_dart/dlna.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../../constants/theme.dart';
import '../../models/media_item.dart' hide SubtitleTrack;
import '../../models/media_item.dart' as models show SubtitleTrack;
import '../../services/api_service.dart';
import '../../services/auth_service.dart';
import '../../services/local_store_service.dart';
import '../../services/room_service.dart';
import '../../services/playback_service.dart';
import '../../services/settings_service.dart';
import '../../services/volume_control_service.dart';
import '../auth/auth_guard.dart';
import 'desktop_hud.dart';
import 'episodes_drawer.dart';
import 'mobile_gestures.dart';
import 'player_settings_modal.dart';
import 'room_chat_drawer.dart';
import '../components/app_toast.dart';
import '../components/floating_mini_player.dart';
import '../components/liquid_glass.dart';

class PlayerScreen extends StatefulWidget {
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
  final bool startInFullscreen;
  final bool animateFromMiniPlayer;
  final Rect? startFromRect;
  final String? localSubtitlePath;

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
    this.startInFullscreen = false,
    this.animateFromMiniPlayer = false,
    this.startFromRect,
    this.localSubtitlePath,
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
    bool startInFullscreen = false,
    bool animateFromMiniPlayer = false,
    Rect? startFromRect,
    String? localSubtitlePath,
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
        startInFullscreen: startInFullscreen,
        animateFromMiniPlayer: animateFromMiniPlayer,
        startFromRect: startFromRect,
        localSubtitlePath: localSubtitlePath,
      ),
      transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
        if (animateFromMiniPlayer || startFromRect != null) return child;
        final curved = CurvedAnimation(parent: animation, curve: AppMotion.easeOut);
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
  final GlobalKey _videoWidgetKey = GlobalKey();
  final GlobalKey _videoBoundsKey = GlobalKey();
  final GlobalKey _videoSurfaceHostKey = GlobalKey();
  SettingsService? _settingsService;
  PlaybackService? _playbackService;
  double _lastAppliedSubDelay = 0.0;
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
  Rect? _preDetachWindowBounds;
  Duration _buffered = Duration.zero;

  // Per-film transient playback session state (preserved on server switches, reset on film change)
  double _playbackSpeed = 1.0;
  models.SubtitleTrack? _activeOnlineSubtitle;
  String? _uploadedSubName;
  String? _uploadedSubContent;

  late String _currentStreamUrl;
  late String _currentTitle;
  String? _currentSubtitle;
  String? _currentEpisodeId;
  String? _currentRoomCode;
  String _currentQuality = 'Auto';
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
  final Map<String, AudioTrack> _nativeAudioTrackMap = {};
  final Map<String, Server> _serverAudioTrackMap = {};
  final Map<String, SubtitleTrack> _nativeSubtitleTrackMap = {};
  final Map<String, String> _externalSubtitleUrlMap = {};
  Offset? _lastPointerPosition;
  StreamResult? _currentStreamResult;
  MediaItem? _details;
  bool _disposedForPiP = false;
  bool _isPartySynced = true;
  bool _nativePlayerConfigured = false;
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
  bool _isRightEdgeVolumeDrag = false;
  VolumeControlService? _volumeService;
  bool _controlsVisible = true;
  bool _isFullscreen = false;
  bool _isPinnedOnTop = false;
  bool _wasMaximizedBeforeFullscreen = false;
  bool _isChatOpen = false;
  bool _isEpisodesOpen = false;
  bool _isNativeMobileLandscape = false;
  double _landscapeRotationSign = 1.0;
  static const bool _useHybridOsLandscape = true;
  bool _isBuffering = false;

  // Episodes & Recommended State
  List<Episode> _episodes = [];
  bool _loadingEpisodes = false;
  int _selectedSeason = 1;
  List<int> _availableSeasons = [1];
  List<MediaItem> _recommended = [];
  int _selectedRightTab = 0; // 0: Episodes/Up Next, 1: Recommended, 2: Chat

  bool get _isDesktop => !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
  bool get _isOffline => _isLocalFilePath(_currentStreamUrl);
  bool get _isSeries {
    if (widget.mediaId.contains('movie')) return false;
    return widget.mediaId.startsWith('anime-') || widget.mediaId.contains('tv');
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
    _currentStreamUrl = widget.streamUrl;
    _currentTitle = widget.title;
    _currentSubtitle = widget.subtitle;
    _currentEpisodeId = widget.episodeId;
    _currentRoomCode = widget.initialRoomCode;
    _currentStreamResult = widget.streamResult;
    _isPartySynced = widget.isPartySynced;
    if (widget.initialAudioTrack != null && widget.initialAudioTrack!.isNotEmpty) {
      _currentAudioTrack = widget.initialAudioTrack!;
    }

    if (widget.existingPlayer != null && widget.existingController != null) {
      _player = widget.existingPlayer!;
      _controller = widget.existingController!;
      _playbackSpeed = _player.state.rate;
    } else {
      _player = Player();
      _controller = VideoController(_player);
      _openMedia(_currentStreamUrl, headers: widget.streamResult?.headers);
    }

    _settingsService = Provider.of<SettingsService>(context, listen: false);
    _playbackService = Provider.of<PlaybackService>(context, listen: false);
    _lastAppliedSubDelay = _settingsService!.subtitleDelaySeconds;
    _wasInAndroidPip = _playbackService!.isInAndroidPip;
    _settingsService!.addListener(_onSettingsChanged);
    _playbackService!.addListener(_onPlaybackPipChanged);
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
            .animateTo(0.0, duration: const Duration(milliseconds: 290), curve: const Cubic(0.22, 1.0, 0.36, 1.0))
            .whenComplete(() {
          if (mounted) {
            setState(() => _isMinimizing = false);
            WidgetsBinding.instance.addPostFrameCallback((_) => _reportPipSourceRect());
          }
        });
      });
    }

    if (widget.localSubtitlePath != null && widget.localSubtitlePath!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          final subFile = File(widget.localSubtitlePath!);
          if (await subFile.exists()) {
            final content = await subFile.readAsString();
            if (content.trim().isNotEmpty && mounted) {
              await _applyUploadedSubtitle('Offline Subtitles', content, silent: true);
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
      if (mounted && (buf - _buffered).abs() >= const Duration(milliseconds: 400)) {
        setState(() => _buffered = buf);
      }
    });

    _player.stream.buffering.listen((buffering) {
      if (mounted) setState(() => _isBuffering = buffering);
      if (buffering && !_isOffline) {
        _bufferingWatchdog?.cancel();
        _bufferingWatchdog = Timer(const Duration(seconds: 35), () {
          if (mounted && _isBuffering && _player.state.position == Duration.zero) {
            // Player has been stuck buffering for 35 seconds without playback progress
            if (_currentServer != null) {
              setState(() {
                _serverStatuses[_currentServer!.id] = ServerStateStatus.failed;
              });
              AppToast.show(
                context,
                'Stream stalled on ${_currentServer!.name}. Auto-fetching next server...',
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
      if (pos > Duration.zero) {
        _bufferingWatchdog?.cancel();
      }
    });

    _player.stream.error.listen((error) {
      if (mounted && error.isNotEmpty) {
        if (_isOffline) {
          AppToast.show(context, 'Offline playback error: $error', type: ToastType.error);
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
      }
    });

    _player.stream.playing.listen((playing) {
      if (mounted) {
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
        _refreshAudioTracks();
      }
    });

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
      _volumeService = _tryVolumeService(context);
      _volumeService?.attachPlayerVolumeHandler(
        (vol) => _player.setVolume((vol * 100.0).clamp(0.0, 100.0)),
        initialVolume: (_player.state.volume / 100.0).clamp(0.0, 1.0),
      );
    });

    _startHideControlsTimer();
    _initRoomAndSync();
    _startHistorySaving();
    _loadSeriesData();
    _loadRecommended();
    if (!_isOffline) {
      _loadAvailableServers();
    }
  }

  bool _isPlayableMediaUrl(String url) {
    if (url.trim().isEmpty) return false;
    if (_isLocalFilePath(url)) return true;
    final clean = url.trim().toLowerCase();
    if (clean.contains('.m3u8') || clean.contains('.mp4') || clean.contains('/hls/')) {
      return true;
    }
    if (clean.endsWith('.html') || clean.endsWith('.htm') || clean.contains('/embed/') || clean.contains('player.php') || clean.contains('iframe')) {
      return false;
    }
    return true;
  }

  Future<void> _configureNativePlayer() async {
    if (_nativePlayerConfigured) return;
    if (_player.platform is NativePlayer) {
      try {
        final np = _player.platform as NativePlayer;
        await np.setProperty(
          'demuxer-lavf-o',
          'allowed_extensions=ALL',
        );
        final audioLower = _currentAudioTrack.toLowerCase();
        final serverIdLower = (_currentServer?.id ?? _currentEpisodeId ?? '').toLowerCase();
        if (!audioLower.contains('japanese') && !serverIdLower.contains('-srv-dub-')) {
          await np.setProperty('alang', 'en,eng,english');
        }
        _nativePlayerConfigured = true;
      } catch (_) {}
    }
  }

  Future<void> _openMedia(String url, {Map<String, String>? headers, bool play = true}) async {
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
    await _configureNativePlayer();
    await _player.stop();
    await _player.open(Media(url, httpHeaders: headers), play: play);
    await _applySubtitleDelay(_settingsService?.subtitleDelaySeconds ?? 0.0);

    if (!mounted) return;
    final roomService = Provider.of<RoomService>(context, listen: false);
    if (roomService.isInParty && roomService.isHost) {
      roomService.sendChangeMedia(
        widget.mediaId,
        _currentTitle,
        url,
        _currentEpisodeId ?? widget.episodeId ?? '',
        headers: headers,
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
    _syncAutoPip();
  }

  void _onPlaybackPipChanged() {
    final pSvc = _playbackService;
    if (!mounted || pSvc == null) return;
    final nowInPip = pSvc.isInAndroidPip;
    final wasInPip = _wasInAndroidPip;
    _wasInAndroidPip = nowInPip;

    if (wasInPip != nowInPip) {
      setState(() {});
      // User tapped PiP to expand back into app: transition smoothly into landscape fullscreen
      if (wasInPip && !nowInPip && !_isFullscreen && (_player.state.playing || _isBuffering)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_isFullscreen) {
            _setFullscreenAnimated(true);
          }
        });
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
    setState(() => _playbackSpeed = rate);
    await _player.setRate(rate);
  }

  void _resetPerFilmSessionState() {
    _playbackSpeed = 1.0;
    _player.setRate(1.0);
    _activeOnlineSubtitle = null;
    _uploadedSubName = null;
    _uploadedSubContent = null;
    _currentSubtitleTrack = 'Off';
  }

  /// Switches streams mid-playback (mirror/quality/audio change) while restoring exact
  /// timestamp, playing/paused state, active subtitle, and current film's playback speed.
  Future<void> _openMediaPreservingSession(
    String url, {
    Map<String, String>? headers,
  }) async {
    final savedPos = _player.state.position;
    final wasPlaying = _player.state.playing;
    final savedSpeed = _playbackSpeed;
    final savedSubLabel = _currentSubtitleTrack;
    final savedOnlineSub = _activeOnlineSubtitle;
    final savedUploadName = _uploadedSubName;
    final savedUploadContent = _uploadedSubContent;

    await _openMedia(url, headers: headers, play: wasPlaying);
    if (!mounted) return;

    // Wait briefly for new media header/duration so seek lands accurately on mobile & desktop
    if (_player.state.duration == Duration.zero) {
      final completer = Completer<void>();
      late StreamSubscription<Duration> sub;
      sub = _player.stream.duration.listen((dur) {
        if (dur > Duration.zero && !completer.isCompleted) {
          completer.complete();
        }
      });
      await completer.future.timeout(const Duration(seconds: 4), onTimeout: () {});
      await sub.cancel();
    }
    if (!mounted) return;

    if (savedPos > Duration.zero) {
      await _player.seek(savedPos);
    }
    if ((savedSpeed - 1.0).abs() > 0.01) {
      await _player.setRate(savedSpeed);
    }
    await _applySubtitleDelay(_settingsService?.subtitleDelaySeconds ?? 0.0);
    _refreshAudioTracks();

    if (savedUploadName != null && savedUploadContent != null) {
      await _applyUploadedSubtitle(savedUploadName, savedUploadContent, silent: true);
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
          (s) => s.toLowerCase() != 'off' && s.toLowerCase().contains(baseLang),
          orElse: () => '',
        );
        if (fallback.isNotEmpty) {
          await _switchSubtitle(fallback, silent: true);
        }
      }
    }
  }

  Future<void> _loadAvailableServers() async {
    try {
      final epId = _currentEpisodeId ?? widget.episodeId ?? widget.mediaId;
      final srvs = await ApiService().getServers(epId, title: _currentTitle);
      if (mounted) {
        setState(() {
          _availableServers = srvs;
          if (_currentServer == null && srvs.isNotEmpty) {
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

  Widget _buildPlayerSettingsModalWidget({
    required PlayerSettingsTab tab,
    required bool isBottomSheet,
    bool isDrawer = false,
    required VoidCallback onClose,
    ValueChanged<Server>? onSelectServer,
  }) {
    return PlayerSettingsModal(
      player: _player,
      title: _currentTitle,
      servers: _availableServers,
      currentServer: _currentServer,
      sources: _currentStreamResult?.sources ?? [],
      currentQuality: _currentQuality,
      availableSubtitles: _availableSubtitles,
      currentSubtitle: _currentSubtitleTrack,
      availableAudioTracks: _availableAudioTracks,
      currentAudioTrack: _currentAudioTrack,
      serverStatuses: _serverStatuses,
      favoriteServers: _favoriteServers,
      initialTab: tab,
      isBottomSheet: isBottomSheet,
      isDrawer: isDrawer,
      onSelectServer: onSelectServer ?? (srv) => _loadServerAndStream(srv),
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
        _isChatOpen = false;
        _isEpisodesOpen = false;
      });
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetCtx) => FractionallySizedBox(
          heightFactor: 0.70,
          child: _buildPlayerSettingsModalWidget(
            tab: tab,
            isBottomSheet: true,
            onSelectServer: (srv) {
              Navigator.of(sheetCtx).pop();
              _loadServerAndStream(srv);
            },
            onClose: () => Navigator.of(sheetCtx).pop(),
          ),
        ),
      );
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
    if (!_settingsDrawerMounted) return;
    await _settingsDrawerController.reverse();
    if (mounted) {
      setState(() {
        _settingsDrawerMounted = false;
        _isPlayerSettingsOpen = false;
      });
    }
  }

  Future<void> _animateWindowBounds(Rect from, Rect to) async {
    const steps = 14;
    for (int i = 1; i <= steps; i++) {
      final t = Curves.easeOutCubic.transform(i / steps);
      final frame = Rect.lerp(from, to, t);
      if (frame != null) {
        await windowManager.setBounds(frame, animate: false);
      }
      await Future.delayed(const Duration(milliseconds: 12));
    }
  }

  Future<void> _togglePinOnTop() async {
    if (!_isDesktop) return;
    final next = !_isPinnedOnTop;
    if (next) {
      await windowManager.setFullScreen(false);
      final wasMax = await windowManager.isMaximized();
      if (wasMax) {
        await windowManager.unmaximize();
        await Future.delayed(const Duration(milliseconds: 40));
      }
      final currentBounds = await windowManager.getBounds();
      _preDetachWindowBounds = currentBounds;
      const miniSize = Size(480, 270);
      final targetRect = Rect.fromLTWH(
        currentBounds.right - miniSize.width,
        currentBounds.top,
        miniSize.width,
        miniSize.height,
      );
      await windowManager.setAlwaysOnTop(true);
      await _animateWindowBounds(currentBounds, targetRect);
      if (mounted) {
        setState(() {
          _isPinnedOnTop = true;
          _isFullscreen = false;
        });
        AppToast.show(context, 'Player detached & pinned on top', type: ToastType.success);
      }
    } else {
      final currentBounds = await windowManager.getBounds();
      final restoreBounds = _preDetachWindowBounds ??
          Rect.fromCenter(
            center: currentBounds.center,
            width: 1280,
            height: 720,
          );
      await windowManager.setAlwaysOnTop(false);
      await _animateWindowBounds(currentBounds, restoreBounds);
      if (mounted) {
        setState(() => _isPinnedOnTop = false);
        AppToast.show(context, 'Restored normal window', type: ToastType.info);
      }
    }
  }

  void _showCastDialog() {
    final searcher = DLNAManager();
    final needsVirtualRotate = !_isDesktop && _isFullscreen;
    showDialog(
      context: context,
      builder: (ctx) => RotatedBox(
        quarterTurns: needsVirtualRotate ? 1 : 0,
        child: _CastTvDialog(
          searcher: searcher,
          streamUrl: _currentStreamUrl,
          title: _currentTitle,
          onCastStarted: (tvName) {
            _player.pause();
            AppToast.show(context, 'Casting to $tvName', type: ToastType.success);
          },
        ),
      ),
    );
  }

  Future<void> _loadServerAndStream(Server srv, {bool isAutoFailover = false}) async {
    _bufferingWatchdog?.cancel();
    setState(() {
      _currentServer = srv;
      _serverStatuses[srv.id] = ServerStateStatus.loading;
    });

    try {
      final detailed = await ApiService().getSourcesDetailed(srv.id, title: _currentTitle);
      final res = detailed.result;
      if (res == null || res.sources.isEmpty) {
        _lastResolveError = detailed.error ?? 'Server returned 0 playable stream sources.';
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
        if (!mounted) return;
        _autoSelectLanguageAudio(srv);

        AppToast.show(
          context,
          'Connected to ${srv.name} (${srv.audio ?? srv.flag ?? "Stream Active"})',
          type: ToastType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _lastResolveError ??= e.toString().replaceFirst('Exception: ', '');
          _serverStatuses[srv.id] = ServerStateStatus.failed;
        });
        _autoFetchNextSource(srv);
      }
    }
  }

  void _autoFetchNextSource(Server failedServer) {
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
      final errDetail = _lastResolveError != null && _lastResolveError!.isNotEmpty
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
    if (idLower.contains('dub-tl') || nameLower.contains('tagalog') || nameLower.contains('filipino') || audioLower.contains('tagalog') || audioLower.contains('filipino')) {
      targetLang = 'tl';
    } else if (idLower.contains('dub-ko') || nameLower.contains('korean') || audioLower.contains('korean')) {
      targetLang = 'ko';
    } else if (idLower.contains('dub-th') || nameLower.contains('thai') || audioLower.contains('thai')) {
      targetLang = 'th';
    } else if (idLower.contains('dub-zh') || nameLower.contains('chinese') || nameLower.contains('mandarin') || audioLower.contains('chinese') || audioLower.contains('mandarin')) {
      targetLang = 'zh';
    } else if (idLower.contains('dub-id') || nameLower.contains('indonesian') || audioLower.contains('indonesian')) {
      targetLang = 'id';
    } else if (idLower.contains('dub-vi') || nameLower.contains('vietnamese') || audioLower.contains('vietnamese')) {
      targetLang = 'vi';
    } else if (idLower.contains('dub-ms') || nameLower.contains('malay') || audioLower.contains('malay')) {
      targetLang = 'ms';
    } else if (idLower.contains('dub-en') || audioLower.contains('english audio')) {
      targetLang = 'en';
    } else if (idLower.contains('dub-de') || nameLower.contains('killjoy') || audioLower.contains('german')) {
      targetLang = 'de';
    } else if (idLower.contains('dub-hi') || nameLower.contains('fade') || audioLower.contains('hindi')) {
      targetLang = 'hi';
    } else if (idLower.contains('dub-es') || nameLower.contains('omen') || audioLower.contains('spanish')) {
      targetLang = 'es';
    } else if (idLower.contains('dub-pt') || nameLower.contains('raze') || audioLower.contains('portuguese')) {
      targetLang = 'pt';
    } else if (idLower.contains('dub-fr') || nameLower.contains('chamber') || audioLower.contains('french')) {
      targetLang = 'fr';
    } else if (idLower.contains('dub-ja') || nameLower.contains('jett') || audioLower.contains('japanese')) {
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

  Future<void> _applyUploadedSubtitle(String fileName, String content, {bool silent = false}) async {
    try {
      String formattedContent = content;
      if (!formattedContent.trimLeft().startsWith('WEBVTT')) {
        final reSRT = RegExp(r'(\d{2}:\d{2}:\d{2}),(\d{3})');
        formattedContent = 'WEBVTT\n\n${content.replaceAllMapped(reSRT, (m) => '${m[1]}.${m[2]}')}';
      }
      await _player.setSubtitleTrack(SubtitleTrack.data(formattedContent, title: fileName, language: 'Custom'));
      if (mounted) {
        setState(() {
          _uploadedSubName = fileName;
          _uploadedSubContent = content;
          _activeOnlineSubtitle = null;
          _currentSubtitleTrack = fileName;
          if (!_availableSubtitles.contains(fileName)) {
            _availableSubtitles.add(fileName);
          }
        });
        if (!silent) {
          AppToast.show(context, 'Subtitle applied: $fileName', type: ToastType.success);
        }
      }
    } catch (e) {
      if (mounted && !silent) {
        AppToast.show(context, 'Failed to apply uploaded subtitle', type: ToastType.error);
      }
    }
  }

  Future<void> _selectOnlineSubtitle(models.SubtitleTrack item, {bool silent = false}) async {
    String label = item.lang.trim();
    if (label.isEmpty) label = 'External Subtitle';
    if (_availableSubtitles.contains(label) && !_externalSubtitleUrlMap.containsKey(label)) {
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

      if (resp.data != null && resp.data!.trim().isNotEmpty) {
        String content = resp.data!;
        if (!content.trimLeft().startsWith('WEBVTT')) {
          final reSRT = RegExp(r'(\d{2}:\d{2}:\d{2}),(\d{3})');
          content = 'WEBVTT\n\n${content.replaceAllMapped(reSRT, (m) => '${m[1]}.${m[2]}')}';
        }

        await _player.setSubtitleTrack(SubtitleTrack.data(content, title: label, language: label));
        if (mounted) {
          setState(() {
            _activeOnlineSubtitle = item;
            _uploadedSubName = null;
            _uploadedSubContent = null;
            _currentSubtitleTrack = label;
            _externalSubtitleUrlMap[label] = item.url.trim();
            if (!_availableSubtitles.contains(label)) {
              _availableSubtitles.add(label);
            }
          });
          if (!silent) {
            AppToast.show(context, 'Subtitles loaded: $label', type: ToastType.success);
          }
        }
        return;
      }
    } catch (e) {
      // Fallback: direct URI in media_kit
      try {
        await _player.setSubtitleTrack(SubtitleTrack.uri(fetchUrl, title: label, language: label));
        if (mounted) {
          setState(() {
            _activeOnlineSubtitle = item;
            _uploadedSubName = null;
            _uploadedSubContent = null;
            _currentSubtitleTrack = label;
            _externalSubtitleUrlMap[label] = item.url.trim();
            if (!_availableSubtitles.contains(label)) {
              _availableSubtitles.add(label);
            }
          });
          if (!silent) {
            AppToast.show(context, 'Subtitles loaded: $label', type: ToastType.info);
          }
        }
        return;
      } catch (err) {
        if (mounted && !silent) {
          AppToast.show(context, 'Failed to download subtitle: $err', type: ToastType.error);
        }
        if (!silent) rethrow;
      }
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
    } else if (lang == 'zh' || lang == 'zho' || lang == 'chi' || lang == 'yue') {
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
    final nativeAudio = _player.state.tracks.audio.where((a) => a.id != 'no').toList();
    for (int i = 0; i < nativeAudio.length; i++) {
      final a = nativeAudio[i];
      final label = _formatAudioTrackName(a, i, nativeAudio.length);
      _nativeAudioTrackMap[label] = a;
      if (!audioList.contains(label)) {
        audioList.add(label);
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
        final subLabel = _isAnime ? '[SUB] Japanese Audio (Server)' : '[SUB] Original Audio (Server)';
        _serverAudioTrackMap[subLabel] = s;
        if (!audioList.contains(subLabel)) audioList.add(subLabel);
      } else if (idLower.contains('-srv-dub-')) {
        final cleanName = s.name.trim();
        final dubLabel = cleanName.toLowerCase().contains('dub') ? cleanName : '$cleanName (Dub)';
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
    final nativeSubs = _player.state.tracks.subtitle.where((s) => s.id != 'no').toList();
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
        if (extSub.url.trim().isEmpty || extSub.lang.toLowerCase() == 'off') continue;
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
      if (_currentAudioTrack == 'Default' && activeSrv != null && activeSrv.id.toLowerCase().contains('-srv-dub-')) {
        final cleanName = activeSrv.name.trim();
        final dubLabel = cleanName.toLowerCase().contains('dub') ? cleanName : '$cleanName (Dub)';
        if (_availableAudioTracks.contains(dubLabel)) {
          _currentAudioTrack = dubLabel;
        }
      }
      if ((_currentAudioTrack == 'Default' || !_availableAudioTracks.contains(_currentAudioTrack)) &&
          audioList.isNotEmpty) {
        _currentAudioTrack = audioList.first;
      }
    });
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
            if (d.seasons != null && d.seasons!.isNotEmpty) {
              _availableSeasons = d.seasons!;
            }
          });
          _refreshAudioTracks();
        }
      }
      final eps = await ApiService().getEpisodes(widget.mediaId, season: _selectedSeason);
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

    AppToast.show(
      context,
      'Loading ${ep.title.isNotEmpty ? ep.title : "Episode ${ep.number}"}...',
      type: ToastType.info,
      duration: const Duration(seconds: 2),
    );

    try {
      final servers = await ApiService().getServers(ep.id, title: _currentTitle);
      if (servers.isEmpty) {
        throw Exception('No streaming servers available for this episode.');
      }

      final wantsDub = _currentAudioTrack.toUpperCase().contains('[DUB]');
      Server srv = servers.first;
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

      final streamRes = await ApiService().getSources(srv.id, title: _currentTitle);
      if (streamRes == null || streamRes.sources.isEmpty) {
        throw Exception('Episode stream could not be resolved.');
      }

      final preferredQuality = _settingsService?.defaultQuality ?? 'Auto';
      final src = pickPreferredQualitySource(streamRes.sources, preferredQuality);
      if (mounted) {
        _resetPerFilmSessionState();
        setState(() {
          _currentTitle = widget.title;
          _currentSubtitle = ep.title.isNotEmpty ? ep.title : 'Episode ${ep.number}';
          _currentEpisodeId = ep.id;
          _currentStreamUrl = src.url;
          _currentQuality = src.quality;
          _currentStreamResult = streamRes;
        });
        _openMedia(src.url, headers: streamRes.headers);
        _loadAvailableServers();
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

    if (_currentRoomCode != null && _currentRoomCode!.isNotEmpty && !roomService.isConnected) {
      roomService.connect(
        roomId: _currentRoomCode!,
        userId: localStore.peerId,
        username: localStore.username,
      );
      _isChatOpen = true;
    }

    // If host enters player and room is already connected, broadcast media immediately!
    if (roomService.isInParty && roomService.isHost && _currentStreamUrl.isNotEmpty) {
      roomService.sendChangeMedia(
        widget.mediaId,
        _currentTitle,
        _currentStreamUrl,
        _currentEpisodeId ?? widget.episodeId ?? '',
        headers: widget.streamResult?.headers,
      );
    }

    // Handlers for incoming sync events (respecting _isPartySynced)
    roomService.onRoomStateReceived = (roomState) {
      if (!mounted || !_isPartySynced) return;
      if (roomState.streamUrl.isNotEmpty && roomState.streamUrl != _currentStreamUrl) {
        setState(() {
          _currentTitle = roomState.title;
          _currentStreamUrl = roomState.streamUrl;
        });
        _player.stop();
        _player.open(Media(roomState.streamUrl, httpHeaders: roomState.headers));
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

    roomService.onMediaChangedReceived = (mediaId, title, streamUrl) {
      if (!mounted) return;
      setState(() {
        _currentTitle = title;
        _currentStreamUrl = streamUrl;
      });
      roomService.localActiveMediaId = mediaId;
      final headers = roomService.state?.headers;
      _player.stop();
      _player.open(Media(streamUrl, httpHeaders: headers));
      _player.play();
      AppToast.show(
        context,
        'Now playing with party: $title',
        type: ToastType.info,
      );
    };

    // Continuous Sync Drift Guard: Checks every 4 seconds to correct drift > 2.5s
    _syncCheckTimer?.cancel();
    _syncCheckTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!mounted) return;
      final rs = Provider.of<RoomService>(context, listen: false);
      if (!rs.isConnected || rs.state == null) return;
      final st = rs.state!;
      if (st.isPlaying) {
        final targetPos = st.currentPosition;
        final localPos = _player.state.position.inMilliseconds / 1000.0;
        final drift = (localPos - targetPos).abs();
        if (drift > 3.0) {
          _player.seek(Duration(milliseconds: (targetPos * 1000).toInt()));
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
      _player.seek(Duration(milliseconds: (room.currentPosition * 1000).round()));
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

  void _switchSource(StreamSource source) {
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
    setState(() => _currentAudioTrack = trackLabel);

    // 1. If it's a native mpv audio stream
    if (_nativeAudioTrackMap.containsKey(trackLabel)) {
      final targetTrack = _nativeAudioTrackMap[trackLabel]!;
      await _player.setAudioTrack(targetTrack);
      if (mounted) {
        AppToast.show(context, 'Audio switched: $trackLabel', type: ToastType.info);
      }
      return;
    }

    // 2. If it's a server switch (e.g. DUB vs SUB mirror or Asian/Global dub server)
    if (_serverAudioTrackMap.containsKey(trackLabel)) {
      final srv = _serverAudioTrackMap[trackLabel]!;
      final res = await ApiService().getSources(srv.id, title: _currentTitle);
      if (res != null && res.sources.isNotEmpty && mounted) {
        final preferredQuality = _settingsService?.defaultQuality ?? 'Auto';
        final picked = pickPreferredQualitySource(res.sources, preferredQuality);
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
        AppToast.show(context, 'Audio feed switched: $trackLabel', type: ToastType.success);
        return;
      }
      if (mounted) {
        AppToast.show(context, '$trackLabel is unavailable for this title.', type: ToastType.warning);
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
    setState(() => _currentSubtitleTrack = sub);

    if (sub == 'Off') {
      _activeOnlineSubtitle = null;
      _uploadedSubName = null;
      _uploadedSubContent = null;
      await _player.setSubtitleTrack(SubtitleTrack.no());
      if (mounted && !silent) {
        AppToast.show(context, 'Subtitles turned off', type: ToastType.info);
      }
      return;
    }

    // 1. If it's a native mpv subtitle track
    if (_nativeSubtitleTrackMap.containsKey(sub)) {
      _uploadedSubName = null;
      _uploadedSubContent = null;
      await _player.setSubtitleTrack(_nativeSubtitleTrackMap[sub]!);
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
        if (resp.data != null && resp.data!.isNotEmpty) {
          String content = resp.data!;
          // Ensure standard WebVTT formatting if incoming is SRT
          if (!content.trimLeft().startsWith('WEBVTT')) {
            final reSRT = RegExp(r'(\d{2}:\d{2}:\d{2}),(\d{3})');
            content = 'WEBVTT\n\n${content.replaceAllMapped(reSRT, (m) => '${m[1]}.${m[2]}')}';
          }
          await _player.setSubtitleTrack(SubtitleTrack.data(content, title: sub, language: sub));
          if (mounted && !silent) {
            AppToast.show(context, 'Subtitles: $sub', type: ToastType.success);
          }
          return;
        }
      } catch (e) {
        // Fallback: load as direct URI in media_kit
        try {
          await _player.setSubtitleTrack(SubtitleTrack.uri(fetchUrl, title: sub, language: sub));
          if (mounted && !silent) {
            AppToast.show(context, 'Subtitles: $sub', type: ToastType.info);
          }
          return;
        } catch (_) {}
      }
    }

    // Fallback: scan tracks
    final tracks = _player.state.tracks.subtitle;
    for (final t in tracks) {
      if ((t.language != null && t.language!.toLowerCase() == sub.toLowerCase()) ||
          (t.title != null && t.title!.toLowerCase().contains(sub.toLowerCase()))) {
        await _player.setSubtitleTrack(t);
        return;
      }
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
      if (ro is RenderBox && ro.hasSize && ro.size.width > 0 && ro.size.height > 0) {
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
    if (_isFullscreen == enter || (_isFullscreenMorphActive && !forceStart) || _isMinimizing) {
      return;
    }
    final screenSize = MediaQuery.of(context).size;

    if (_isDesktop) {
      if (enter) {
        final startRect = customStartRect ?? _measureVideoRect();
        _savedDesktopVideoRect = _computeNonFullscreenPlayerRect(context);
        setState(() {
          _morphStartRect = startRect;
          _fullscreenMorphEntering = true;
          _isFullscreenMorphActive = true;
          _controlsVisible = false;
          _settingsDrawerMounted = false;
          _isPlayerSettingsOpen = false;
        });

        final isMax = await windowManager.isMaximized();
        _wasMaximizedBeforeFullscreen = isMax;
        if (isMax) {
          await windowManager.unmaximize();
          await Future.delayed(const Duration(milliseconds: 40));
        }
        await windowManager.setFullScreen(true);
        await windowManager.focus();
        if (!mounted) return;
        _fullscreenAnimController.duration = const Duration(milliseconds: 480);
        await _fullscreenAnimController.forward(from: 0.0);
        if (mounted) {
          setState(() {
            _isFullscreen = true;
            _isFullscreenMorphActive = false;
          });
        }
      } else {
        setState(() {
          _morphStartRect = Offset.zero & screenSize;
          _fullscreenMorphEntering = false;
          _isFullscreenMorphActive = true;
          _controlsVisible = false;
          _settingsDrawerMounted = false;
          _isPlayerSettingsOpen = false;
        });
        await windowManager.setFullScreen(false);
        await Future.delayed(const Duration(milliseconds: 40));
        if (_wasMaximizedBeforeFullscreen) {
          await windowManager.maximize();
          _wasMaximizedBeforeFullscreen = false;
        }
        if (!mounted) return;
        _fullscreenAnimController.duration = const Duration(milliseconds: 480);
        await _fullscreenAnimController.forward(from: 0.0);
        if (mounted) {
          setState(() {
            _isFullscreen = false;
            _isFullscreenMorphActive = false;
          });
        }
      }
      return;
    }

    // Mobile: Hybrid 120fps GPU single-surface morph + atomic seamless OS landscape handoff
    if (enter) {
      final startRect = customStartRect ?? _measureVideoRect();
      _savedPortraitVideoRect = _computeNonFullscreenPlayerRect(context);
      setState(() {
        _landscapeRotationSign = 1.0;
        _morphStartRect = startRect;
        _fullscreenMorphEntering = true;
        _isFullscreenMorphActive = true;
        _isNativeMobileLandscape = false;
        _controlsVisible = false;
        _settingsDrawerMounted = false;
        _isPlayerSettingsOpen = false;
      });

      // 1. Animate 120fps GPU portrait morph (+pi/2) BEFORE any OS/chrome changes.
      await _fullscreenAnimController.forward(from: 0.0);
      if (!mounted) return;

      // 2. Hide system bars & arm ROTATION_ANIMATION_SEAMLESS, then flush one frame.
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        try {
          await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        } catch (_) {}
        await _setAndroidRotationAnimation('seamless');
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return;
      }

      // 3. Hand off atomically to strict landscapeLeft (exact match with +pi/2 pixels).
      bool enteredNativeLandscape = false;
      if (_useHybridOsLandscape && !kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        try {
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
          ]);
        } catch (_) {}
        enteredNativeLandscape = await _waitForMobileOrientation(landscape: true);
        if (!mounted) return;
      }

      setState(() {
        _isFullscreen = true;
        _isFullscreenMorphActive = false;
        _isNativeMobileLandscape = enteredNativeLandscape;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _syncVolumeOrientationState();
        _reportPipSourceRect();
      });

      if (enteredNativeLandscape) {
        Future.delayed(const Duration(milliseconds: 350), () {
          if (!mounted || !_isFullscreen || !_isNativeMobileLandscape || _isFullscreenMorphActive) {
            return;
          }
          SystemChrome.setPreferredOrientations([
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        });
      }
    } else {
      _savedPortraitVideoRect ??= _computeNonFullscreenPlayerRect(context);
      final mqSize = MediaQuery.of(context).size;
      final bool wasNativeLandscape = _isNativeMobileLandscape || mqSize.width > mqSize.height;

      double exitSign = 1.0;
      if (wasNativeLandscape && !kIsWeb && Platform.isAndroid) {
        final rot = await _getAndroidDisplayRotation();
        exitSign = (rot == 270) ? -1.0 : 1.0;
      }
      if (!mounted) return;

      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        await _setAndroidRotationAnimation('seamless');
      }
      if (!mounted) return;

      _fullscreenAnimController.value = 1.0;
      setState(() {
        _landscapeRotationSign = exitSign;
        _morphStartRect = _savedPortraitVideoRect;
        _fullscreenMorphEntering = false;
        _isFullscreenMorphActive = true;
        _isNativeMobileLandscape = false;
        _controlsVisible = false;
        _settingsDrawerMounted = false;
        _isPlayerSettingsOpen = false;
      });
      _syncVolumeOrientationState();

      if (_useHybridOsLandscape && wasNativeLandscape && !kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        try {
          await SystemChrome.setPreferredOrientations([
            DeviceOrientation.portraitUp,
          ]);
        } catch (_) {}
        await _waitForMobileOrientation(landscape: false);
        if (!mounted) return;
        await WidgetsBinding.instance.endOfFrame;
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
          _landscapeRotationSign = 1.0;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _syncVolumeOrientationState();
          _reportPipSourceRect();
        });
      }
    }
  }

  VolumeControlService? _tryVolumeService(BuildContext ctx, {bool listen = false}) {
    try {
      return Provider.of<VolumeControlService>(ctx, listen: listen);
    } catch (_) {
      return null;
    }
  }

  void _syncVolumeOrientationState() {
    if (!mounted) return;
    final virtualLand = !_isDesktop &&
        _isFullscreen &&
        !_isNativeMobileLandscape &&
        MediaQuery.of(context).size.width < MediaQuery.of(context).size.height;
    (_volumeService ?? _tryVolumeService(context))?.setVirtualLandscape(virtualLand);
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
                key: Key(_seekFeedbackIsLeft ? 'seek_indicator_left' : 'seek_indicator_right'),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.74),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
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
                      _seekFeedbackIcon(_seekFeedbackIsLeft, _seekFeedbackStepSeconds),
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

  Future<int> _getAndroidDisplayRotation() async {
    if (kIsWeb || !Platform.isAndroid) return 90;
    try {
      final rot = await _pipChannel.invokeMethod<int>('getDisplayRotation');
      return rot ?? 90;
    } catch (_) {
      return 90;
    }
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
            userId: auth.userId ?? 'user_${DateTime.now().millisecondsSinceEpoch}',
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

  void _startHistorySaving() {
    _historyTimer = Timer.periodic(const Duration(seconds: 15), (timer) {
      if (!mounted) return;
      final posSec = _player.state.position.inSeconds;
      final durSec = _player.state.duration.inSeconds;
      if (posSec > 5 && durSec > 0) {
        ApiService().saveWatchHistory(
          mediaId: widget.mediaId,
          title: _currentTitle,
          episodeId: _currentEpisodeId ?? '',
          timestampSeconds: posSec,
          durationSeconds: durSec,
        );
      }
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
    if (_player.state.playing && mounted) {
      double durSecs = 3.5;
      try {
        durSecs = Provider.of<SettingsService>(context, listen: false).autoHideControlsSeconds;
      } catch (_) {}
      if (durSecs <= 0) {
        return; // 'Never' option selected
      }
      _hideControlsTimer = Timer(Duration(milliseconds: (durSecs * 1000).round()), () {
        if (mounted && _player.state.playing) {
          setState(() => _controlsVisible = false);
        }
      });
    }
  }

  void _togglePlayPause() {
    final roomService = Provider.of<RoomService>(context, listen: false);
    if (_player.state.playing) {
      _player.pause();
      if (roomService.isConnected) {
        roomService.sendPause(_player.state.position.inMilliseconds / 1000.0);
      }
    } else {
      _player.play();
      if (roomService.isConnected) {
        roomService.sendPlay(_player.state.position.inMilliseconds / 1000.0);
      }
    }
    setState(() {});
    _onUserInteraction();
  }

  void _seek(Duration target) {
    _player.seek(target);
    final roomService = Provider.of<RoomService>(context, listen: false);
    if (roomService.isConnected) {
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

    if ((event.logicalKey == LogicalKeyboardKey.keyF || event.logicalKey == LogicalKeyboardKey.f11) && !isRepeat) {
      _toggleFullscreen();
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
        _player.setVolume(_player.state.volume > 0 ? 0.0 : 100.0);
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
        _player.setVolume((_player.state.volume + 6).clamp(0.0, 100.0));
      }
      _onUserInteraction();
      return true;
    } else if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      final volSvc = _volumeService ?? _tryVolumeService(context);
      if (volSvc != null) {
        volSvc.adjustByDelta(-0.06, fromContinuousInput: isRepeat);
      } else {
        _player.setVolume((_player.state.volume - 6).clamp(0.0, 100.0));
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
    final playbackService = Provider.of<PlaybackService>(context, listen: false);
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
    if (!kIsWeb && Platform.isAndroid) {
      if (state == AppLifecycleState.inactive) {
        final autoOn = _settingsService?.autoPipEnabled ?? true;
        if (autoOn && (_player.state.playing || _isBuffering) && !_waitingForPipSettingsReturn && !_disposedForPiP) {
          _playbackService?.enterAndroidPip();
        }
      } else if (state == AppLifecycleState.resumed && _waitingForPipSettingsReturn) {
        _waitingForPipSettingsReturn = false;
        _checkAndEnterPipOnReturn();
      }
    }
  }

  Future<void> _checkAndEnterPipOnReturn() async {
    try {
      final allowed = await _pipChannel.invokeMethod<bool>('checkPipPermission') ?? false;
      if (allowed) {
        if (mounted) {
          _syncAutoPip();
          AppToast.show(context, 'Picture-in-Picture enabled!', type: ToastType.success);
        }
        await _pipChannel.invokeMethod('enterPip');
      } else if (mounted) {
        AppToast.show(context, 'Picture-in-Picture permission is still off', type: ToastType.warning);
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
    _bufferingWatchdog?.cancel();
    _hideControlsTimer?.cancel();
    _historyTimer?.cancel();
    _syncCheckTimer?.cancel();
    _seekFeedbackTimer?.cancel();
    _volumeService?.setVirtualLandscape(false);
    _volumeService?.attachPlayerVolumeHandler(null);
    HardwareKeyboard.instance.removeHandler(_handleGlobalKeyEvent);

    final roomService = Provider.of<RoomService>(context, listen: false);
    roomService.localActiveMediaId = null;
    roomService.onRoomStateReceived = null;
    roomService.onPlayReceived = null;
    roomService.onPauseReceived = null;
    roomService.onSeekReceived = null;
    roomService.onMediaChangedReceived = null;

    if (!_disposedForPiP) {
      _playbackService?.syncAndroidAutoPip(false);
      _player.stop();
      _player.dispose();
    }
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
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.65,
          child: RoomChatDrawer(
            roomService: roomService,
            onClose: () => Navigator.pop(ctx),
          ),
        ),
      ),
    );
  }

  // --- UI Building Blocks ---

  Widget _buildVideoPlayerWithHUD(
    RoomService roomService,
    bool isRoomActive, {
    bool isAndroidPip = false,
  }) {
    final videoSurface = Consumer<SettingsService>(
      builder: (context, settings, _) {
        final videoWidget = Container(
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
                  backgroundColor: Colors.black.withValues(alpha: settings.subtitleBackgroundOpacity),
                  shadows: const [
                    Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 1.5)),
                  ],
                ),
                textAlign: TextAlign.center,
                padding: EdgeInsets.fromLTRB(24, 16, 24, settings.subtitleBottomPadding),
              ),
            ),
          ),
        );

        if (isAndroidPip) {
          return videoWidget;
        }

        final bool usesPortraitMinimizeWrapper = !_isFullscreen && !_isFullscreenMorphActive && !_isDesktop;
        final gesturesOverlay = MobileGesturesOverlay(
          seekDurationSeconds: settings.seekDurationSeconds,
          showBuiltinIndicator: false,
          onTap: _handleBackgroundTap,
          onDoubleTapLeft: () => _handleDoubleTapSeek(true),
          onDoubleTapRight: () => _handleDoubleTapSeek(false),
          onVolumeSwipeStart: usesPortraitMinimizeWrapper
              ? null
              : () => (_volumeService ?? _tryVolumeService(context))?.beginDrag(),
          onVolumeSwipeUpdate: usesPortraitMinimizeWrapper
              ? null
              : (delta) => (_volumeService ?? _tryVolumeService(context))?.updateDragDelta(delta),
          onVolumeSwipeEnd: usesPortraitMinimizeWrapper
              ? null
              : () => (_volumeService ?? _tryVolumeService(context))?.endDrag(),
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
                      border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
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

        if (usesPortraitMinimizeWrapper) {
          return LayoutBuilder(
            builder: (ctx, boxConstraints) {
              final width = boxConstraints.maxWidth > 0 ? boxConstraints.maxWidth : MediaQuery.of(ctx).size.width;
              final height = boxConstraints.maxHeight > 0 ? boxConstraints.maxHeight : 220.0;
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onVerticalDragStart: (details) {
                  _isRightEdgeVolumeDrag = details.localPosition.dx >= width * 0.72;
                  if (_isRightEdgeVolumeDrag) {
                    (_volumeService ?? _tryVolumeService(context))?.beginDrag();
                  } else {
                    _minimizeDragAccum = 0.0;
                    _minimizeStartRect = _measureVideoRect();
                  }
                },
                onVerticalDragUpdate: (details) {
                  if (_isRightEdgeVolumeDrag) {
                    (_volumeService ?? _tryVolumeService(context))
                        ?.updateDragDelta(-details.delta.dy / (height * 0.72));
                    return;
                  }
                  _minimizeDragAccum += details.delta.dy;
                  if (_minimizeDragAccum > 8.0) {
                    if (!_isMinimizing) {
                      setState(() {
                        _isMinimizing = true;
                        _controlsVisible = false;
                      });
                    }
                    _minimizeController.value = (_minimizeDragAccum / 230.0).clamp(0.0, 1.0);
                  }
                },
                onVerticalDragEnd: (details) {
                  if (_isRightEdgeVolumeDrag) {
                    _isRightEdgeVolumeDrag = false;
                    (_volumeService ?? _tryVolumeService(context))?.endDrag();
                    return;
                  }
                  if (!_isMinimizing) return;
                  final vel = details.primaryVelocity ?? 0.0;
                  if (vel > 450.0 || _minimizeController.value >= 0.28) {
                    _minimizeToMiniPlayerAnimated();
                  } else {
                    _minimizeController
                        .animateTo(0.0, duration: const Duration(milliseconds: 180), curve: AppMotion.easeOut)
                        .whenComplete(() {
                      if (mounted) setState(() => _isMinimizing = false);
                    });
                  }
                },
                onVerticalDragCancel: () {
                  if (_isRightEdgeVolumeDrag) {
                    _isRightEdgeVolumeDrag = false;
                    (_volumeService ?? _tryVolumeService(context))?.endDrag();
                  }
                },
                child: gesturesOverlay,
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
                      final double volume = (!kIsWeb && Platform.isAndroid && volSvc != null)
                          ? volSvc.volume
                          : (_player.state.volume / 100.0).clamp(0.0, 1.0);

                      return DesktopHUD(
                        isVisible: _controlsVisible,
                        title: _currentTitle,
                        subtitle: _currentSubtitle,
                        isPlaying: isPlaying,
                        isBuffering: _isBuffering,
                        position: position,
                        buffered: _buffered,
                        duration: duration,
                        volume: volume,
                        isMuted: volume == 0.0,
                        isFullscreen: _isFullscreen,
                        isOffline: _isOffline,
                        isRoom: isRoomActive,
                        roomCode: _currentRoomCode ?? roomService.currentRoomId,
                        participantCount: roomService.state?.participants.length ?? 1,
                        isPartySynced: _isPartySynced,
                        onTogglePartySync: isRoomActive ? _togglePartySync : null,
                        isChatOpen: _isChatOpen,
                        hasEpisodes: _isSeries,
                        isEpisodesOpen: _isEpisodesOpen,
                        streamResult: _currentStreamResult,
                        currentQuality: _currentQuality,
                        currentAudioTrack: _currentAudioTrack,
                        currentSubtitle: _currentSubtitleTrack,
                        availableAudioTracks: _availableAudioTracks,
                        availableSubtitles: _availableSubtitles,
                        onPlayPause: _togglePlayPause,
                        onSeek: _seek,
                    onVolumeChange: (val) {
                      final volSvc = _volumeService ?? _tryVolumeService(context);
                      if (volSvc != null) {
                        volSvc.setVolume(val, showHud: true);
                      } else {
                        _player.setVolume(val * 100.0);
                      }
                      _onUserInteraction();
                    },
                    onToggleMute: () {
                      final volSvc = _volumeService ?? _tryVolumeService(context);
                      if (volSvc != null) {
                        volSvc.toggleMute();
                      } else {
                        _player.setVolume(volume > 0 ? 0.0 : 100.0);
                      }
                      _onUserInteraction();
                    },
                    onToggleFullscreen: _toggleFullscreen,
                    onToggleChat: () {
                      final isMobile = MediaQuery.of(context).size.width < 700;
                      if (isMobile && !_isFullscreen) {
                        _openMobileChatSheet(roomService);
                      } else if (!_isFullscreen && _isDesktop) {
                        setState(() {
                          _selectedRightTab = (_selectedRightTab == 2 ? 1 : 2);
                        });
                      } else {
                        setState(() {
                          _isChatOpen = !_isChatOpen;
                          if (_isChatOpen) _isEpisodesOpen = false;
                        });
                      }
                    },
                    onToggleEpisodes: () {
                      setState(() {
                        _isEpisodesOpen = !_isEpisodesOpen;
                        if (_isEpisodesOpen) _isChatOpen = false;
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
                    onOpenVolumeHud: () {
                      (_volumeService ?? _tryVolumeService(context))?.showExpanded();
                      _onUserInteraction();
                    },
                    onVolumeSwipeStart: () => (_volumeService ?? _tryVolumeService(context))?.beginDrag(),
                    onVolumeSwipeUpdate: (delta) =>
                        (_volumeService ?? _tryVolumeService(context))?.updateDragDelta(delta),
                    onVolumeSwipeEnd: () => (_volumeService ?? _tryVolumeService(context))?.endDrag(),
                      );
                    },
                  );
                },
              );
            },
          ),
          _buildSeekFeedbackOverlay(),
          if (_settingsDrawerMounted)
            Positioned.fill(
              child: Builder(
                builder: (drawerCtx) {
                  final screenWidth = MediaQuery.of(drawerCtx).size.width;
                  final drawerWidth = (_isDesktop ? 360.0 : (screenWidth * 0.48)).clamp(280.0, 380.0);
                  final slideAnim = Tween<Offset>(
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
                            child: Container(color: Colors.black.withValues(alpha: 0.50)),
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
      final shouldParty = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.surfaceBorder)),
          title: Text('Switch to "${item.title}"?', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          content: Text(
            'You are currently watching "$_currentTitle". Switch for the whole party or watch alone?',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(null),
              child: const Text('Keep Watching', style: TextStyle(color: Colors.white54)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Watch Alone', style: TextStyle(color: Colors.white70)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Play for Party', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
      if (shouldParty == null) return;
      playForParty = shouldParty;
    } else {
      final confirmSwitch = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surfaceElevated,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.surfaceBorder)),
          title: const Text('Switch video?', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          content: Text(
            'You are currently watching "$_currentTitle". Switch to "${item.title}"?',
            style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep Watching', style: TextStyle(color: Colors.white70)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Switch Video', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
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
      final streamRes = await ApiService().getSources(srv.id, title: item.title);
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
      final picked = pickPreferredQualitySource(streamRes.sources, preferredQuality);
      _resetPerFilmSessionState();
      setState(() {
        _currentTitle = item.title;
        _currentSubtitle = null;
        _currentEpisodeId = null;
        _currentStreamUrl = picked.url;
        _currentQuality = picked.quality;
        _currentStreamResult = streamRes;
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
                          errorBuilder: (_, __, ___) => const Icon(Icons.movie_rounded, color: Colors.white24),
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
                            style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 11),
                          ),
                        if (item.year != null) const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceBorder,
                            borderRadius: BorderRadius.circular(3),
                          ),
                            child: Text(
                              item.quality ?? 'HD',
                              style: const TextStyle(color: AppColors.accentBright, fontSize: 10, fontWeight: FontWeight.bold),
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

  // --- Mobile Rotated Virtual-Landscape Fullscreen Stage ---
  Widget _buildMobileRotatedStage(
    BuildContext stageCtx,
    RoomService roomService,
    bool isRoomActive,
    Widget videoSlot,
  ) {
    final showChat = isRoomActive && _isChatOpen;
    final showEpisodes = _isEpisodesOpen;
    final hasSidebar = !_isFullscreenMorphActive && _isFullscreen && (showChat || showEpisodes);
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
              }),
              child: Container(color: Colors.black54),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: (logicalWidth * 0.44).clamp(280.0, 340.0),
            child: Container(
              decoration: BoxDecoration(
                color: AppColors.surface.withValues(alpha: 0.96),
                border: const Border(left: BorderSide(color: AppColors.surfaceBorder)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.6),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: showEpisodes
                  ? _buildEpisodesDrawer()
                  : RoomChatDrawer(
                      roomService: roomService,
                      onClose: () => setState(() => _isChatOpen = false),
                    ),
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
    final showChat = isRoomActive && _isChatOpen;
    final showEpisodes = _isEpisodesOpen;
    final hasSidebar = showChat || showEpisodes;
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 700;

    if (isMobile) {
      // Mobile Overlay Drawer (does not squeeze 16:9 video or overflow)
      return Stack(
        children: [
          Positioned.fill(
            child: videoSlot ?? _buildVideoPlayerWithHUD(roomService, isRoomActive),
          ),
          if (hasSidebar) ...[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() {
                  _isChatOpen = false;
                  _isEpisodesOpen = false;
                }),
                child: Container(color: Colors.black54),
              ),
            ),
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: (screenWidth * 0.82).clamp(260.0, 320.0),
              child: Container(
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.96),
                  border: const Border(left: BorderSide(color: AppColors.surfaceBorder)),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.6),
                      blurRadius: 20,
                    ),
                  ],
                ),
                child: showEpisodes
                    ? _buildEpisodesDrawer()
                    : RoomChatDrawer(
                        roomService: roomService,
                        onClose: () => setState(() => _isChatOpen = false),
                      ),
              ),
            ),
          ],
        ],
      );
    }

    // Desktop Two-Pane Side-by-Side in Fullscreen
    return Row(
      children: [
        Expanded(
          child: videoSlot ?? _buildVideoPlayerWithHUD(roomService, isRoomActive),
        ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 420),
          curve: AppMotion.easeOut,
          width: hasSidebar ? 360 : 0,
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(left: BorderSide(color: AppColors.surfaceBorder)),
          ),
          child: ClipRect(
            child: OverflowBox(
              minWidth: 360,
              maxWidth: 360,
              alignment: Alignment.topRight,
              child: hasSidebar
                  ? (showEpisodes
                      ? _buildEpisodesDrawer()
                      : RoomChatDrawer(
                          roomService: roomService,
                          onClose: () => setState(() => _isChatOpen = false),
                        ))
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }

  // --- Layout: YouTube-Style Windowed Desktop ---
  Widget _buildYouTubeDesktopLayout(
    RoomService roomService,
    bool isRoomActive, {
    Widget? videoSlot,
  }) {
    return Row(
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
                    child: videoSlot ?? _buildVideoPlayerWithHUD(roomService, isRoomActive),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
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
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppColors.accent.withOpacity(0.28),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _isOffline ? 'Offline Ready' : _currentQuality,
                              style: const TextStyle(color: AppColors.accentBright, fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const Spacer(),
                          if (!isRoomActive && !_isOffline)
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.accent.withOpacity(0.28),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                side: const BorderSide(color: AppColors.accentMid),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                              ),
                              icon: const Icon(Icons.group_add_rounded, size: 18),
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
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    child: Row(
                      children: [
                        const Text(
                          'Seasons & Episodes',
                          style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 16),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              value: _selectedSeason,
                              dropdownColor: AppColors.surfaceElevated,
                              icon: const Icon(Icons.arrow_drop_down, color: AppColors.accent),
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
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
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: _loadingEpisodes
                        ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.accent)))
                        : _episodes.isEmpty
                            ? const Padding(padding: EdgeInsets.all(16), child: Text('No episodes found.', style: TextStyle(color: AppColors.textSecondary)))
                            : GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 6,
                                  childAspectRatio: 1.4,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8,
                                ),
                                itemCount: _episodes.length,
                                itemBuilder: (ctx, idx) {
                                  final ep = _episodes[idx];
                                  final isPlaying = ep.id == _currentEpisodeId || (_currentEpisodeId == null && idx == 0);
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => _selectEpisode(ep),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: isPlaying ? AppColors.accent : AppColors.surfaceElevated,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: isPlaying ? AppColors.accent : Colors.white12,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        'EP ${ep.number}',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: isPlaying ? FontWeight.bold : FontWeight.normal,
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
            border: Border(left: BorderSide(color: AppColors.surfaceBorder)),
          ),
          child: Column(
            children: [
              Container(
                height: 48,
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: AppColors.surfaceBorder)),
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
                                color: _selectedRightTab == 1 ? AppColors.accent : Colors.transparent,
                                width: 2,
                              ),
                            ),
                          ),
                          child: Text(
                            'Recommended',
                            style: TextStyle(
                              color: _selectedRightTab == 1 ? AppColors.accentBright : Colors.white70,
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
                          onTap: () => setState(() => _selectedRightTab = 2),
                          child: Container(
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: _selectedRightTab == 2 ? AppColors.accent : Colors.transparent,
                                  width: 2,
                                ),
                              ),
                            ),
                            child: Text(
                              'Chat',
                              style: TextStyle(
                                color: _selectedRightTab == 2 ? AppColors.accentBright : Colors.white70,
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
                        onClose: () => setState(() => _selectedRightTab = 1),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: _recommended.length,
                        itemBuilder: (context, i) => _buildRecommendedItemCard(_recommended[i]),
                      ),
              ),
            ],
          ),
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
    return SafeArea(
      bottom: false,
      child: Column(
      children: [
        // Top 16:9 Video Player (Sticky)
        AspectRatio(
          aspectRatio: 16 / 9,
          child: Container(
            color: Colors.black,
            child: videoSlot ?? _buildVideoPlayerWithHUD(roomService, isRoomActive),
          ),
        ),

        // Scrollable Bottom Body
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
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
                          style: const TextStyle(color: AppColors.accentBright, fontSize: 13),
                        ),
                      ],
                    ],
                  ),
                ),

                // Live Chat Bar on Mobile if Room is Active
                if (isRoomActive)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _openMobileChatSheet(roomService),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.surfaceBorder),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.chat_bubble_outline_rounded, color: AppColors.accentBright, size: 16),
                            const SizedBox(width: 8),
                            Text(
                              'Watch Party Chat (${roomService.state?.recentChat.length ?? 0})',
                              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            const Spacer(),
                            const Text('Open', style: TextStyle(color: AppColors.accentBright, fontSize: 12, fontWeight: FontWeight.bold)),
                            const SizedBox(width: 4),
                            const Icon(Icons.arrow_forward_ios_rounded, color: AppColors.accentBright, size: 12),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Seasons & Episodes Grid (Inline below player - NO modal)
                if (_isSeries) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Episodes',
                          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                        if (_availableSeasons.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<int>(
                                value: _selectedSeason,
                                dropdownColor: AppColors.surfaceElevated,
                                icon: const Icon(Icons.arrow_drop_down, color: AppColors.accent),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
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
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _loadingEpisodes
                        ? const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator(color: AppColors.accent)))
                        : _episodes.isEmpty
                            ? const Padding(padding: EdgeInsets.all(12), child: Text('No episodes found.', style: TextStyle(color: AppColors.textSecondary)))
                            : GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 5,
                                  childAspectRatio: 1.3,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8,
                                ),
                                itemCount: _episodes.length,
                                itemBuilder: (ctx, idx) {
                                  final ep = _episodes[idx];
                                  final isPlaying = ep.id == _currentEpisodeId || (_currentEpisodeId == null && idx == 0);
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => _selectEpisode(ep),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: isPlaying ? AppColors.accent : AppColors.surfaceElevated,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: isPlaying ? AppColors.accent : Colors.white12,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        'EP ${ep.number}',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontWeight: isPlaying ? FontWeight.bold : FontWeight.w600,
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
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Text(
                    'Recommended',
                    style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
                ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _recommended.length,
                  itemBuilder: (context, i) => _buildRecommendedItemCard(_recommended[i]),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roomService = Provider.of<RoomService>(context);
    final playbackService = Provider.of<PlaybackService>(context);
    final isRoomActive = roomService.isConnected || (_currentRoomCode != null && _currentRoomCode!.isNotEmpty);

    if (!kIsWeb && Platform.isAndroid && playbackService.isInAndroidPip) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: _buildVideoPlayerWithHUD(roomService, isRoomActive, isAndroidPip: true),
      );
    }

    // Single persistent video host so VideoController never re-attaches or flashes across morphs.
    final Widget videoPlayerBox = KeyedSubtree(
      key: _videoSurfaceHostKey,
      child: _buildVideoPlayerWithHUD(roomService, isRoomActive),
    );

    final bool isMinimizingOrRestoring = _isMinimizing || _minimizeController.value > 0.0;

    Widget buildNonFullscreenBody({Widget? slot}) {
      return LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 950) {
            return _buildYouTubeDesktopLayout(roomService, isRoomActive, videoSlot: slot);
          }
          return _buildYouTubeMobileLayout(roomService, isRoomActive, videoSlot: slot);
        },
      );
    }

    final mqBuild = MediaQuery.of(context);
    final bool isHardwareLandscape = !_isDesktop && mqBuild.size.width > mqBuild.size.height;

    Widget bodyContent;
    if (isMinimizingOrRestoring) {
      final mq = MediaQuery.of(context);
      final screenSize = mq.size;
      final targets = FloatingMiniPlayer.computeTargetRects(screenSize, mq.padding);
      final nonFsRect = _computeNonFullscreenPlayerRect(context);

      bodyContent = AnimatedBuilder(
        animation: _minimizeController,
        builder: (context, _) {
          final t = _minimizeController.value.clamp(0.0, 1.0);
          final startRect = _minimizeStartRect ?? nonFsRect;
          final currentRect = Rect.lerp(startRect, targets.videoRect, t) ?? startRect;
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
                      child: buildNonFullscreenBody(slot: const SizedBox.shrink()),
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
                      borderRadius: 18,
                      blurSigma: 14,
                      height: targets.barHeight,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(targets.thumbWidth + 14, 10, 16, 10),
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
                            if (_currentSubtitle != null && _currentSubtitle!.isNotEmpty)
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
      final screenSize = MediaQuery.of(context).size;
      bodyContent = AnimatedBuilder(
        animation: _fullscreenAnimController,
        builder: (context, _) {
          final rawT = _fullscreenAnimController.value.clamp(0.0, 1.0);
          final t = const Cubic(0.22, 1.0, 0.36, 1.0).transform(rawT);
          final startR = _morphStartRect ?? _computeNonFullscreenPlayerRect(context);
          final endR = _fullscreenMorphEntering
              ? (Offset.zero & screenSize)
              : (_savedDesktopVideoRect ?? _computeNonFullscreenPlayerRect(context));
          final curRect = Rect.lerp(startR, endR, t) ?? endR;
          final detailsOpacity = _fullscreenMorphEntering
              ? (1.0 - t * 1.8).clamp(0.0, 1.0)
              : t;
          final liftingFromMini = _fullscreenMorphEntering && widget.startFromRect != null;
          return Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: liftingFromMini
                    ? Container(color: Colors.black.withValues(alpha: (t * 1.4).clamp(0.0, 1.0)))
                    : Opacity(
                        opacity: detailsOpacity,
                        child: Container(
                          color: Colors.black,
                          child: buildNonFullscreenBody(slot: const SizedBox.shrink()),
                        ),
                      ),
              ),
              Positioned.fromRect(
                rect: curRect,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(liftingFromMini ? 13.0 * (1.0 - t) : 0.0),
                  child: videoPlayerBox,
                ),
              ),
            ],
          );
        },
      );
    } else if (!_isDesktop && (_isFullscreenMorphActive || _isFullscreen || isHardwareLandscape)) {
      // Unified mobile fullscreen host keeping videoPlayerBox under one widget spine across OS orientation swaps.
      final mq = mqBuild;
      final screenSize = mq.size;
      final nonFsRect = _computeNonFullscreenPlayerRect(context);

      bodyContent = AnimatedBuilder(
        animation: _fullscreenAnimController,
        builder: (context, _) {
          final rawT = _isFullscreenMorphActive ? _fullscreenAnimController.value.clamp(0.0, 1.0) : 1.0;
          final t = const Cubic(0.22, 1.0, 0.36, 1.0).transform(rawT);
          final startR = _fullscreenMorphEntering
              ? (_morphStartRect ?? nonFsRect)
              : (_savedPortraitVideoRect ?? nonFsRect);
          final targetCenter = Offset(screenSize.width / 2.0, screenSize.height / 2.0);
          final double curW;
          final double curH;
          final Offset curCenter;
          final double angle;
          final double cornerRadius;
          final double detailsOpacity;
          final EdgeInsets stagePadding;

          if (isHardwareLandscape) {
            curCenter = targetCenter;
            curW = screenSize.width;
            curH = screenSize.height;
            angle = 0.0;
            cornerRadius = 0.0;
            detailsOpacity = 0.0;
            stagePadding = mq.viewPadding;
          } else {
            curCenter = Offset.lerp(startR.center, targetCenter, t) ?? targetCenter;
            curW = lerpDouble(startR.width, screenSize.height, t) ?? screenSize.height;
            curH = lerpDouble(startR.height, screenSize.width, t) ?? screenSize.width;
            angle = _landscapeRotationSign * (math.pi / 2.0) * t;
            final liftingFromMini = _fullscreenMorphEntering && widget.startFromRect != null;
            cornerRadius = liftingFromMini ? 13.0 * (1.0 - t) : 0.0;
            detailsOpacity = liftingFromMini ? 0.0 : (1.0 - t * 1.8).clamp(0.0, 1.0);
            stagePadding = EdgeInsets.lerp(
              EdgeInsets.zero,
              EdgeInsets.only(left: mq.viewPadding.top, right: mq.viewPadding.bottom),
              t,
            )!;
          }

          final liftingFromMini = _fullscreenMorphEntering && widget.startFromRect != null;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (!isHardwareLandscape && liftingFromMini)
                IgnorePointer(
                  child: Container(
                    color: Colors.black.withValues(alpha: (t * 1.4).clamp(0.0, 1.0)),
                  ),
                )
              else if (!isHardwareLandscape) ...[
                Container(color: Colors.black),
                if (detailsOpacity > 0.0)
                  IgnorePointer(
                    child: Opacity(
                      opacity: detailsOpacity,
                      child: buildNonFullscreenBody(slot: const SizedBox.shrink()),
                    ),
                  ),
              ] else
                const ColoredBox(color: Colors.black),
              Positioned(
                key: const ValueKey('mobile_fullscreen_stage_box'),
                left: curCenter.dx - curW / 2.0,
                top: curCenter.dy - curH / 2.0,
                width: curW,
                height: curH,
                child: Transform.rotate(
                  angle: angle,
                  child: MediaQuery(
                    data: mq.copyWith(
                      size: Size(curW, curH),
                      padding: stagePadding,
                    ),
                    child: Builder(
                      builder: (stageCtx) => ClipRRect(
                        borderRadius: BorderRadius.circular(cornerRadius),
                        child: _buildMobileRotatedStage(stageCtx, roomService, isRoomActive, videoPlayerBox),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    } else if (_isFullscreen) {
      bodyContent = _buildFullscreenLayout(roomService, isRoomActive, videoSlot: videoPlayerBox);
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
        backgroundColor: (isMinimizingOrRestoring || (_fullscreenMorphEntering && _isFullscreenMorphActive && widget.startFromRect != null))
            ? Colors.transparent
            : Colors.black,
        body: bodyContent,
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
    return AlertDialog(
      backgroundColor: AppColors.surfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: AppColors.surfaceBorder),
      ),
      title: Row(
        children: [
          const Icon(Icons.cast_connected_rounded, color: AppColors.accent, size: 22),
          const SizedBox(width: 10),
          const Expanded(
            child: Text('Cast to TV', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
          ),
          if (_scanning)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent),
            ),
        ],
      ),
      content: SizedBox(
        width: 340,
        child: Column(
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
                  border: Border.all(color: AppColors.accent.withValues(alpha: 0.3)),
                ),
                child: const Text(
                  'macOS Tip: You can also use Control Center → Screen Mirroring / AirPlay for Apple TV.',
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
                constraints: const BoxConstraints(maxHeight: 240),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: entries.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, idx) {
                    final key = entries[idx].key;
                    final dev = entries[idx].value;
                    final name = dev.info.friendlyName.isNotEmpty ? dev.info.friendlyName : key;
                    final isConnecting = _connectingId == key;
                    return Container(
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.05),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: ListTile(
                        dense: true,
                        leading: const Icon(Icons.tv_rounded, color: AppColors.accent, size: 20),
                        title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13.5)),
                        subtitle: Text(dev.info.deviceType, style: const TextStyle(color: Colors.white38, fontSize: 11), overflow: TextOverflow.ellipsis),
                        trailing: isConnecting
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.accent))
                            : const Icon(Icons.play_arrow_rounded, color: Colors.white70),
                        onTap: isConnecting
                            ? null
                            : () async {
                                setState(() => _connectingId = key);
                                try {
                                  await dev.setUrl(widget.streamUrl, title: widget.title);
                                  await dev.play();
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                  widget.onCastStarted(name);
                                } catch (e) {
                                  if (mounted) {
                                    setState(() => _connectingId = null);
                                    AppToast.show(context, 'Cast failed: $e', type: ToastType.error);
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
      ),
      actions: [
        TextButton(
          onPressed: () {
            setState(() => _scanning = true);
            _startScan();
          },
          child: const Text('Rescan', style: TextStyle(color: AppColors.accentBright)),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close', style: TextStyle(color: Colors.white54)),
        ),
      ],
    );
  }
}
