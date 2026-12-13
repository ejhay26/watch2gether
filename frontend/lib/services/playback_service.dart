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

  bool get pipExpandedRequested => _pipExpandedRequested;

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
    notifyListeners();
  }

  void stopFloating() {
    isFloating = false;
    _pipExpandedRequested = false;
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
    notifyListeners();
  }
}
