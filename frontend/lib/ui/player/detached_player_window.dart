import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';
import '../../constants/theme.dart';
import '../../services/detached_player_service.dart';
import '../../services/download_service.dart';
import '../../utils/audio_dsp.dart';

/// Standalone always-on-top mini video window launched in its own OS process when detaching
/// playback from the main desktop window.
class DetachedPlayerApp extends StatefulWidget {
  final DetachedPlayerPayload payload;
  final String payloadPath;

  const DetachedPlayerApp({
    super.key,
    required this.payload,
    required this.payloadPath,
  });

  @override
  State<DetachedPlayerApp> createState() => _DetachedPlayerAppState();
}

class _DetachedPlayerAppState extends State<DetachedPlayerApp>
    with WindowListener {
  late final Player _player;
  late final VideoController _controller;
  Timer? _pollTimer;
  Duration _position = Duration.zero;
  Duration _buffered = Duration.zero;
  Duration _duration = Duration.zero;
  bool _isPlaying = true;
  bool _isMuted = false;
  bool _hovering = false;
  bool _appliedInitialSeek = false;
  bool _closing = false;
  late bool _alwaysOnTop;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _position = Duration(milliseconds: widget.payload.positionMs);
    _isPlaying = widget.payload.isPlaying;
    _isMuted = widget.payload.volume <= 0.01;
    _alwaysOnTop = widget.payload.alwaysOnTop;

    _player = Player();
    _controller = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: widget.payload.hardwareAccel,
        hwdec: widget.payload.hardwareAccel ? 'auto-safe' : 'no',
      ),
    );

    _player.stream.position.listen((p) {
      if (mounted) setState(() => _position = p);
    });
    _player.stream.buffer.listen((b) {
      if (mounted &&
          (b - _buffered).abs() >= const Duration(milliseconds: 400)) {
        setState(() => _buffered = b);
      }
    });
    _player.stream.duration.listen((d) async {
      if (mounted) setState(() => _duration = d);
      if (!_appliedInitialSeek &&
          d > Duration.zero &&
          widget.payload.positionMs > 0) {
        _appliedInitialSeek = true;
        await _player.seek(Duration(milliseconds: widget.payload.positionMs));
      }
    });
    _player.stream.playing.listen((playing) {
      if (mounted) setState(() => _isPlaying = playing);
    });

    _openStream();
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => _pollMainCommand(),
    );
  }

  Future<void> _openStream() async {
    if (_player.platform is NativePlayer) {
      try {
        final np = _player.platform as NativePlayer;
        await np.setProperty('demuxer-lavf-o', 'allowed_extensions=ALL');
        await np.setProperty('volume-max', '${AudioDsp.maxVolumeBoostPercent}');
        await np.setProperty(
          'hwdec',
          widget.payload.hardwareAccel ? 'auto-safe' : 'no',
        );
        if (AudioDsp.supportsFullLavfiAudioFilters &&
            widget.payload.audioFilter.isNotEmpty) {
          await np.setProperty('af', widget.payload.audioFilter);
        }
      } catch (_) {}
    }
    String openTarget = widget.payload.streamUrl;
    final trimmed = openTarget.trim();
    final isLocal =
        trimmed.startsWith('file://') ||
        trimmed.startsWith('/') ||
        RegExp(r'^[A-Za-z]:[\\/]').hasMatch(trimmed) ||
        (!trimmed.startsWith('http://') && !trimmed.startsWith('https://'));
    if (isLocal && trimmed.toLowerCase().endsWith('.m3u8')) {
      openTarget = await LocalOfflineMediaServer.instance.registerPlaylistFile(
        trimmed,
      );
    }
    await _player.open(
      Media(openTarget, httpHeaders: isLocal ? null : widget.payload.headers),
      play: widget.payload.isPlaying,
    );
    await _player.setVolume(
      AudioDsp.effectiveMpvVolume(
        baseVolume: widget.payload.volume,
        volumeBoostPercent: widget.payload.volumeBoostPercent,
      ),
    );
    await _player.setRate(widget.payload.speed.clamp(0.5, 2.0));
    if (widget.payload.subtitleUrl != null &&
        widget.payload.subtitleUrl!.isNotEmpty) {
      await _player.setSubtitleTrack(
        SubtitleTrack.uri(widget.payload.subtitleUrl!),
      );
    }
  }

  Future<void> _pollMainCommand() async {
    if (_closing || widget.payload.ipcPort <= 0) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.getUrl(
        Uri.parse('http://127.0.0.1:${widget.payload.ipcPort}/command'),
      );
      final resp = await req.close();
      if (resp.statusCode == HttpStatus.ok) {
        final txt = await utf8.decodeStream(resp);
        final map = jsonDecode(txt) as Map<String, dynamic>;
        final cmd = map['command']?.toString();
        if (cmd == 'reattach') {
          await _reattachToMain();
        } else if (cmd == 'close') {
          await _closeWindowOnly();
        }
      }
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _postIpc(String path, [Map<String, dynamic>? body]) async {
    if (widget.payload.ipcPort <= 0) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.postUrl(
        Uri.parse('http://127.0.0.1:${widget.payload.ipcPort}$path'),
      );
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final resp = await req.close();
      await resp.drain<void>();
    } catch (_) {
    } finally {
      client.close(force: true);
    }
  }

  void _cleanupTempFile() {
    try {
      final f = File(widget.payloadPath);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  Future<void> _toggleAlwaysOnTop() async {
    final next = !_alwaysOnTop;
    setState(() => _alwaysOnTop = next);
    try {
      await windowManager.setAlwaysOnTop(next);
    } catch (_) {}
  }

  Future<void> _reattachToMain() async {
    if (_closing) return;
    _closing = true;
    _pollTimer?.cancel();
    final posMs = _position.inMilliseconds;
    final wasPlaying = _isPlaying;
    await _player.pause();
    await _postIpc('/reattach', {'positionMs': posMs, 'isPlaying': wasPlaying});
    _cleanupTempFile();
    await _player.dispose();
    await windowManager.destroy();
  }

  Future<void> _closeWindowOnly() async {
    if (_closing) return;
    _closing = true;
    _pollTimer?.cancel();
    await _player.pause();
    await _postIpc('/closed');
    _cleanupTempFile();
    await _player.dispose();
    await windowManager.destroy();
  }

  @override
  void onWindowClose() {
    _closeWindowOnly();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _duration.inMilliseconds > 0
        ? (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    final bufferedProgress = _duration.inMilliseconds > 0
        ? (_buffered.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    return MaterialApp(
      title: '${widget.payload.title} • Floating',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme(),
      home: Scaffold(
        backgroundColor: Colors.black,
        body: MouseRegion(
          onEnter: (_) => setState(() => _hovering = true),
          onExit: (_) => setState(() => _hovering = false),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: DragToMoveArea(
                  child: Center(
                    child: Video(
                      controller: _controller,
                      controls: NoVideoControls,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !_hovering,
                  child: AnimatedOpacity(
                    opacity: _hovering ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0xBB000000),
                            Colors.transparent,
                            Colors.transparent,
                            Color(0xCC000000),
                          ],
                          stops: [0.0, 0.28, 0.68, 1.0],
                        ),
                      ),
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 6, 6, 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: DragToMoveArea(
                                    child: Text(
                                      widget.payload.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: Icon(
                                    _alwaysOnTop
                                        ? Icons.push_pin_rounded
                                        : Icons.push_pin_outlined,
                                    color: _alwaysOnTop
                                        ? AppColors.accentBright
                                        : Colors.white70,
                                    size: 16,
                                  ),
                                  tooltip: _alwaysOnTop
                                      ? 'Disable Always on Top'
                                      : 'Enable Always on Top',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _toggleAlwaysOnTop,
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.open_in_full_rounded,
                                    color: Colors.white,
                                    size: 17,
                                  ),
                                  tooltip: 'Return to Main Window',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _reattachToMain,
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    color: Colors.white70,
                                    size: 18,
                                  ),
                                  tooltip: 'Close Floating Player',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _closeWindowOnly,
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                icon: const Icon(
                                  Icons.replay_10_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                                onPressed: () {
                                  final target =
                                      _position - const Duration(seconds: 10);
                                  _player.seek(
                                    target < Duration.zero
                                        ? Duration.zero
                                        : target,
                                  );
                                },
                              ),
                              const SizedBox(width: 8),
                              FloatingActionButton.small(
                                heroTag: 'detach_pp',
                                backgroundColor: AppColors.accent,
                                foregroundColor: Colors.white,
                                onPressed: () => _player.playOrPause(),
                                child: Icon(
                                  _isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                icon: const Icon(
                                  Icons.forward_10_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                                onPressed: () {
                                  final target =
                                      _position + const Duration(seconds: 10);
                                  final maxDur = _duration > Duration.zero
                                      ? _duration
                                      : target;
                                  _player.seek(
                                    target > maxDur ? maxDur : target,
                                  );
                                },
                              ),
                            ],
                          ),
                          const Spacer(),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: Icon(
                                    _isMuted
                                        ? Icons.volume_off_rounded
                                        : Icons.volume_up_rounded,
                                    color: Colors.white,
                                    size: 16,
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  onPressed: () {
                                    setState(() => _isMuted = !_isMuted);
                                    _player.setVolume(_isMuted ? 0 : 100);
                                  },
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 3,
                                      thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 5,
                                      ),
                                      overlayShape:
                                          const RoundSliderOverlayShape(
                                            overlayRadius: 10,
                                          ),
                                    ),
                                    child: Slider(
                                      value: progress,
                                      activeColor: AppColors.accentBright,
                                      inactiveColor: Colors.white24,
                                      onChanged: _duration.inMilliseconds > 0
                                          ? (v) => _player.seek(
                                              Duration(
                                                milliseconds:
                                                    (v *
                                                            _duration
                                                                .inMilliseconds)
                                                        .round(),
                                              ),
                                            )
                                          : null,
                                    ),
                                  ),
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
              // Persistent flush bottom seekbar line when hover controls are hidden
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: 0,
                right: 0,
                bottom: _hovering ? -4.0 : 0.0,
                child: IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: (!_hovering && _duration > Duration.zero)
                        ? 1.0
                        : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: SizedBox(
                      height: 2.5,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final maxW = constraints.maxWidth;
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              const ColoredBox(color: Color(0x33FFFFFF)),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: maxW * bufferedProgress,
                                  height: 2.5,
                                  child: const ColoredBox(
                                    color: Color(0x55FFFFFF),
                                  ),
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: SizedBox(
                                  width: maxW * progress,
                                  height: 2.5,
                                  child: const ColoredBox(
                                    color: AppColors.accentBright,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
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
