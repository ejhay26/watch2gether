import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

/// Serializable hand-off state passed from the main JakiFlix window to the detached floating window.
class DetachedPlayerPayload {
  final int ipcPort;
  final String streamUrl;
  final Map<String, String> headers;
  final String title;
  final String? subtitle;
  final int positionMs;
  final bool isPlaying;
  final double volume;
  final int volumeBoostPercent;
  final double speed;
  final String? subtitleUrl;
  final String mediaId;
  final String? episodeId;
  final bool alwaysOnTop;
  final bool hardwareAccel;
  final String audioFilter;

  const DetachedPlayerPayload({
    required this.ipcPort,
    required this.streamUrl,
    this.headers = const {},
    required this.title,
    this.subtitle,
    this.positionMs = 0,
    this.isPlaying = true,
    this.volume = 1.0,
    this.volumeBoostPercent = 100,
    this.speed = 1.0,
    this.subtitleUrl,
    required this.mediaId,
    this.episodeId,
    this.alwaysOnTop = true,
    this.hardwareAccel = true,
    this.audioFilter = '',
  });

  Map<String, dynamic> toJson() => {
        'ipcPort': ipcPort,
        'streamUrl': streamUrl,
        'headers': headers,
        'title': title,
        'subtitle': subtitle,
        'positionMs': positionMs,
        'isPlaying': isPlaying,
        'volume': volume,
        'volumeBoostPercent': volumeBoostPercent,
        'speed': speed,
        'subtitleUrl': subtitleUrl,
        'mediaId': mediaId,
        'episodeId': episodeId,
        'alwaysOnTop': alwaysOnTop,
        'hardwareAccel': hardwareAccel,
        'audioFilter': audioFilter,
      };

  factory DetachedPlayerPayload.fromJson(Map<String, dynamic> json) {
    final rawHeaders = json['headers'];
    final parsedHeaders = <String, String>{};
    if (rawHeaders is Map) {
      rawHeaders.forEach((k, v) {
        if (k != null && v != null) parsedHeaders[k.toString()] = v.toString();
      });
    }
    return DetachedPlayerPayload(
      ipcPort: (json['ipcPort'] as num?)?.toInt() ?? 0,
      streamUrl: (json['streamUrl'] ?? '').toString(),
      headers: parsedHeaders,
      title: (json['title'] ?? 'JakiFlix Player').toString(),
      subtitle: json['subtitle']?.toString(),
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      isPlaying: json['isPlaying'] as bool? ?? true,
      volume: (json['volume'] as num?)?.toDouble() ?? 1.0,
      volumeBoostPercent: (json['volumeBoostPercent'] as num?)?.toInt() ?? 100,
      speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
      subtitleUrl: json['subtitleUrl']?.toString(),
      mediaId: (json['mediaId'] ?? '').toString(),
      episodeId: json['episodeId']?.toString(),
      alwaysOnTop: json['alwaysOnTop'] as bool? ?? true,
      hardwareAccel: json['hardwareAccel'] as bool? ?? true,
      audioFilter: (json['audioFilter'] ?? '').toString(),
    );
  }
}

/// Active IPC session owned by the main window while playback is hosted in a detached process.
class DetachedPlayerSession {
  final HttpServer _server;
  final Process? _process;
  final File _payloadFile;
  final Future<void> Function(int positionMs, bool wasPlaying) onReattach;
  final VoidCallback onClosed;
  String _pendingCommand = 'none';
  bool _disposed = false;

  int get port => _server.port;

  DetachedPlayerSession._({
    required HttpServer server,
    required Process? process,
    required File payloadFile,
    required this.onReattach,
    required this.onClosed,
  })  : _server = server,
        _process = process,
        _payloadFile = payloadFile {
    _listen();
  }

  void _listen() {
    _server.listen((req) async {
      try {
        if (req.method == 'GET' && req.uri.path == '/command') {
          final cmd = _pendingCommand;
          _pendingCommand = 'none';
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'command': cmd}));
          await req.response.close();
          return;
        }
        if (req.method == 'POST' && req.uri.path == '/reattach') {
          final body = await utf8.decodeStream(req);
          final data = body.isNotEmpty ? jsonDecode(body) as Map<String, dynamic> : <String, dynamic>{};
          final pos = (data['positionMs'] as num?)?.toInt() ?? 0;
          final playing = data['isPlaying'] as bool? ?? true;
          req.response.statusCode = HttpStatus.ok;
          await req.response.close();
          await dispose();
          await onReattach(pos, playing);
          return;
        }
        if (req.method == 'POST' && req.uri.path == '/closed') {
          req.response.statusCode = HttpStatus.ok;
          await req.response.close();
          await dispose();
          onClosed();
          return;
        }
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      } catch (_) {
        try {
          await req.response.close();
        } catch (_) {}
      }
    });
  }

  void requestReattach() {
    _pendingCommand = 'reattach';
  }

  void requestClose() {
    _pendingCommand = 'close';
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await _server.close(force: true);
    } catch (_) {}
    try {
      if (await _payloadFile.exists()) {
        await _payloadFile.delete();
      }
    } catch (_) {}
  }

  bool get hasProcess => _process != null;
}

class DetachedPlayerService {
  static String? resolveStartupPayloadPath(List<String> args) {
    if (kIsWeb) return null;
    for (int i = 0; i < args.length; i++) {
      if (args[i] == '--detached-player' && i + 1 < args.length) {
        final p = args[i + 1].trim();
        if (p.isNotEmpty) return p;
      }
    }
    final envPath = Platform.environment['TOMO_DETACHED_PAYLOAD']?.trim();
    if (envPath != null && envPath.isNotEmpty) return envPath;
    return null;
  }

  static DetachedPlayerPayload? readPayloadFile(String path) {
    try {
      final f = File(path);
      if (!f.existsSync()) return null;
      final raw = f.readAsStringSync();
      return DetachedPlayerPayload.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<DetachedPlayerSession> launchDetachedWindow({
    required DetachedPlayerPayload payloadWithoutPort,
    required Future<void> Function(int positionMs, bool wasPlaying) onReattach,
    required VoidCallback onClosed,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final tmpBase = Platform.environment['TOMO_DETACHED_TMP']?.trim();
    final tmpDir = (tmpBase != null && tmpBase.isNotEmpty)
        ? Directory(tmpBase)
        : Directory.systemTemp;
    if (!await tmpDir.exists()) {
      await tmpDir.create(recursive: true);
    }
    final payloadFile = File(
      '${tmpDir.path}${Platform.pathSeparator}tomo_detach_${DateTime.now().millisecondsSinceEpoch}.json',
    );
    final payload = DetachedPlayerPayload(
      ipcPort: server.port,
      streamUrl: payloadWithoutPort.streamUrl,
      headers: payloadWithoutPort.headers,
      title: payloadWithoutPort.title,
      subtitle: payloadWithoutPort.subtitle,
      positionMs: payloadWithoutPort.positionMs,
      isPlaying: payloadWithoutPort.isPlaying,
      volume: payloadWithoutPort.volume,
      speed: payloadWithoutPort.speed,
      subtitleUrl: payloadWithoutPort.subtitleUrl,
      mediaId: payloadWithoutPort.mediaId,
      episodeId: payloadWithoutPort.episodeId,
      alwaysOnTop: payloadWithoutPort.alwaysOnTop,
      hardwareAccel: payloadWithoutPort.hardwareAccel,
      audioFilter: payloadWithoutPort.audioFilter,
    );
    await payloadFile.writeAsString(jsonEncode(payload.toJson()));

    final process = await Process.start(
      Platform.resolvedExecutable,
      ['--detached-player', payloadFile.path],
      environment: {'TOMO_DETACHED_PAYLOAD': payloadFile.path},
      mode: ProcessStartMode.detached,
    );

    return DetachedPlayerSession._(
      server: server,
      process: process,
      payloadFile: payloadFile,
      onReattach: onReattach,
      onClosed: onClosed,
    );
  }
}
