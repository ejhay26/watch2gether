import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../models/media_item.dart';

class PlaybackService extends ChangeNotifier {
  static const MethodChannel _pipChannel = MethodChannel('watch2gether/pip');

  Player? player;
  VideoController? controller;
  VideoController? _activePipController;
  String? mediaId;
  String? episodeId;
  String? title;
  String? subtitle;
  String? streamUrl;
  StreamResult? streamResult;
  String? audioTrack;
  bool isFloating = false;
  bool isInAndroidPip = false;
  bool _listenerAttached = false;
  bool _pipExpandedRequested = false;
  StreamSubscription<bool>? _floatingPlayingSub;

  /// Registered by [PlayerScreen] when active so Android PiP play/pause
  /// remote actions trigger party-synced play/pause seamlessly.
  VoidCallback? onPipPlayPauseRequested;

  bool get pipExpandedRequested => _pipExpandedRequested;
  VideoController? get effectivePipController => _activePipController ?? controller;

  void registerPipVideoController(VideoController? ctrl) {
    if (_activePipController == ctrl) return;
    _activePipController = ctrl;
    notifyListeners();
  }

  void unregisterPipVideoController(VideoController? ctrl) {
    if (_activePipController == ctrl) {
      _activePipController = null;
      notifyListeners();
    }
  }

  PlaybackService() {
    _attachPipListener();
  }

  void _attachPipListener() {
    if (_listenerAttached || kIsWeb || !Platform.isAndroid) return;
    _listenerAttached = true;
    _pipChannel.setMethodCallHandler((call) async {
      if (call.method == 'onPipModeChanged') {
        final inPip = call.arguments == true;
        final wasInPip = isInAndroidPip;
        if (isInAndroidPip != inPip) {
          isInAndroidPip = inPip;
          if (wasInPip && !inPip && isFloating) {
            _pipExpandedRequested = true;
          }
          notifyListeners();
        }
      } else if (call.method == 'onPipPlayPause') {
        if (onPipPlayPauseRequested != null) {
          onPipPlayPauseRequested!();
        } else if (player != null) {
          await player!.playOrPause();
          await syncAndroidPipPlaybackState(player!.state.playing);
        }
      }
    });
  }

  void clearPipExpandedRequest() {
    _pipExpandedRequested = false;
  }

  Future<void> syncAndroidAutoPip(bool enabled) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _pipChannel.invokeMethod('setAutoPipEnabled', {'enabled': enabled});
    } catch (_) {}
  }

  Future<void> syncAndroidPipPlaybackState(bool isPlaying) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _pipChannel.invokeMethod('setPlaybackState', {'isPlaying': isPlaying});
    } catch (_) {}
  }

  Future<void> syncAndroidPipSourceRect(Rect physicalRect) async {
    if (kIsWeb || !Platform.isAndroid) return;
    if (physicalRect.width <= 0 || physicalRect.height <= 0) return;
    try {
      await _pipChannel.invokeMethod('setPipSourceRect', {
        'left': physicalRect.left.round(),
        'top': physicalRect.top.round(),
        'right': physicalRect.right.round(),
        'bottom': physicalRect.bottom.round(),
      });
    } catch (_) {}
  }

  Future<bool> enterAndroidPip() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await _pipChannel.invokeMethod<bool>('enterPip') ?? false;
    } catch (_) {
      return false;
    }
  }

  void startFloating({
    required Player activePlayer,
    required VideoController activeController,
    required String activeMediaId,
    String? activeEpisodeId,
    required String activeTitle,
    String? activeSubtitle,
    required String activeStreamUrl,
    StreamResult? activeStreamResult,
    String? activeAudioTrack,
  }) {
    player = activePlayer;
    controller = activeController;
    mediaId = activeMediaId;
    episodeId = activeEpisodeId;
    title = activeTitle;
    subtitle = activeSubtitle;
    streamUrl = activeStreamUrl;
    streamResult = activeStreamResult;
    audioTrack = activeAudioTrack;
    isFloating = true;
    _pipExpandedRequested = false;

    _floatingPlayingSub?.cancel();
    _floatingPlayingSub = activePlayer.stream.playing.listen((playing) {
      syncAndroidPipPlaybackState(playing);
    });
    syncAndroidPipPlaybackState(activePlayer.state.playing);
    notifyListeners();
  }

  void stopFloating() {
    isFloating = false;
    _pipExpandedRequested = false;
    _floatingPlayingSub?.cancel();
    _floatingPlayingSub = null;
    syncAndroidAutoPip(false);
    player?.stop();
    player?.dispose();
    player = null;
    controller = null;
    mediaId = null;
    episodeId = null;
    title = null;
    subtitle = null;
    streamUrl = null;
    streamResult = null;
    audioTrack = null;
    notifyListeners();
  }

  void restore() {
    isFloating = false;
    _pipExpandedRequested = false;
    _floatingPlayingSub?.cancel();
    _floatingPlayingSub = null;
    notifyListeners();
  }
}
