import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;
import 'package:flutter/foundation.dart' show ChangeNotifier, kIsWeb;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/download_model.dart';
import '../models/media_item.dart';
import 'api_service.dart';

class _AbortDownloadException implements Exception {
  final DownloadStatus reasonStatus;
  const _AbortDownloadException(this.reasonStatus);
}

class _RedirectToHlsException implements Exception {
  final String playlistUrl;
  const _RedirectToHlsException(this.playlistUrl);
}

/// Lightweight loopback HTTP server used strictly for local offline HLS playback.
/// Serving `index.m3u8` + AES-128 keys + `.ts` segments over `http://127.0.0.1:<port>`
/// avoids FFmpeg/libmpv rejecting `crypto:` over `file:` paths and Windows backslashes.
class LocalOfflineMediaServer {
  LocalOfflineMediaServer._();
  static final LocalOfflineMediaServer instance = LocalOfflineMediaServer._();

  HttpServer? _server;
  Future<void>? _startFuture;
  final Map<String, Directory> _dirsByToken = {};
  final Map<String, String> _tokensByDirPath = {};
  int _nextTokenId = 1;

  static bool isLoopbackOfflineUrl(String url) {
    final trimmed = url.trim();
    return trimmed.startsWith('http://127.0.0.1:') && trimmed.contains('/offline/');
  }

  static String _contentTypeForPath(String fileName) {
    final low = fileName.toLowerCase();
    if (low.endsWith('.m3u8')) return 'application/vnd.apple.mpegurl';
    if (low.endsWith('.ts')) return 'video/mp2t';
    if (low.endsWith('.m4s') || low.endsWith('.mp4')) return 'video/mp4';
    if (low.endsWith('.aac')) return 'audio/aac';
    if (low.endsWith('.vtt')) return 'text/vtt; charset=utf-8';
    return 'application/octet-stream';
  }

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    _startFuture ??= () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      _server = server;
      unawaited(_serveLoop(server));
    }();
    try {
      await _startFuture;
    } catch (_) {
      _startFuture = null;
      rethrow;
    }
  }

  Future<void> _serveLoop(HttpServer server) async {
    await for (final req in server) {
      unawaited(_handleRequest(req));
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      if (req.method != 'GET' && req.method != 'HEAD') {
        req.response.statusCode = HttpStatus.methodNotAllowed;
        await req.response.close();
        return;
      }

      final segments = req.uri.pathSegments;
      if (segments.length != 3 || segments[0] != 'offline') {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      final token = segments[1];
      final rawName = Uri.decodeComponent(segments[2]);
      if (rawName.isEmpty ||
          rawName.contains('..') ||
          rawName.contains('/') ||
          rawName.contains('\\') ||
          rawName.contains('\x00')) {
        req.response.statusCode = HttpStatus.forbidden;
        await req.response.close();
        return;
      }

      final dir = _dirsByToken[token];
      if (dir == null) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      final file = File('${dir.path}${Platform.pathSeparator}$rawName');
      if (!await file.exists()) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      final fileLen = await file.length();
      req.response.headers.set(HttpHeaders.contentTypeHeader, _contentTypeForPath(rawName));
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');

      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      int start = 0;
      int end = fileLen > 0 ? fileLen - 1 : 0;
      bool isPartial = false;

      if (rangeHeader != null && rangeHeader.startsWith('bytes=') && fileLen > 0) {
        final spec = rangeHeader.substring(6).split(',').first.trim();
        final dash = spec.indexOf('-');
        if (dash != -1) {
          final startStr = spec.substring(0, dash).trim();
          final endStr = spec.substring(dash + 1).trim();
          final parsedStart = startStr.isEmpty ? null : int.tryParse(startStr);
          final parsedEnd = endStr.isEmpty ? null : int.tryParse(endStr);
          if (parsedStart != null) {
            start = parsedStart;
            end = parsedEnd ?? (fileLen - 1);
          } else if (parsedEnd != null) {
            final suffix = parsedEnd;
            start = (fileLen - suffix).clamp(0, fileLen - 1);
            end = fileLen - 1;
          }
          if (start >= fileLen || start < 0 || end < start) {
            req.response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
            req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$fileLen');
            await req.response.close();
            return;
          }
          if (end >= fileLen) end = fileLen - 1;
          isPartial = true;
        }
      }

      final contentLength = fileLen == 0 ? 0 : (end - start + 1);
      req.response.statusCode = isPartial ? HttpStatus.partialContent : HttpStatus.ok;
      req.response.contentLength = contentLength;
      if (isPartial) {
        req.response.headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$fileLen');
      }

      if (req.method == 'HEAD' || contentLength == 0) {
        await req.response.close();
        return;
      }

      await req.response.addStream(file.openRead(start, end + 1));
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  }

  /// Registers [localFilePath]'s parent directory and returns its loopback HTTP URL.
  Future<String> registerPlaylistFile(String localFilePath) async {
    await _ensureStarted();
    final file = File(localFilePath).absolute;
    final dir = file.parent;
    final normalizedKey = Platform.isWindows ? dir.path.toLowerCase() : dir.path;
    final token = _tokensByDirPath.putIfAbsent(normalizedKey, () {
      final t = 'd${_nextTokenId++}';
      _dirsByToken[t] = dir;
      return t;
    });
    final fileName = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : file.path.split(RegExp(r'[\\/]')).last;
    return 'http://127.0.0.1:${_server!.port}/offline/$token/${Uri.encodeComponent(fileName)}';
  }

  Future<void> stop() async {
    final srv = _server;
    _server = null;
    _startFuture = null;
    _dirsByToken.clear();
    _tokensByDirPath.clear();
    if (srv != null) {
      await srv.close(force: true);
    }
  }
}

/// Manages persistent offline downloads for movies and batch-queued series episodes
/// using direct MP4 streaming (with Range resume) and a pure-Dart HLS segment packager.
class DownloadService extends ChangeNotifier {
  static final DownloadService _instance = DownloadService._internal();
  factory DownloadService({Directory? storageDirOverride}) {
    if (storageDirOverride != null) {
      return DownloadService.isolated(storageDirOverride: storageDirOverride);
    }
    return _instance;
  }
  DownloadService._internal() : storageDirOverride = null {
    _init();
  }

  DownloadService.isolated({required this.storageDirOverride}) {
    _init();
  }

  static const String _storageKey = 'tomo_offline_downloads_v1';
  static const MethodChannel _androidChannel = MethodChannel('watch2gether/updater');
  static const int minValidVideoBytes = 64 * 1024;

  static bool looksLikeM3U8Url(String url) {
    final low = url.toLowerCase();
    return low.contains('.m3u8') || low.contains('/playlist/') || low.contains('format=m3u8');
  }

  static bool isCorruptOrPlaylistFile(File file) {
    try {
      if (!file.existsSync()) return true;
      final len = file.lengthSync();
      if (len < minValidVideoBytes) return true;
      if (file.path.toLowerCase().endsWith('.mp4')) {
        final raf = file.openSync(mode: FileMode.read);
        try {
          final headLen = len < 64 ? len : 64;
          final head = utf8.decode(raf.readSync(headLen), allowMalformed: true).trimLeft().toLowerCase();
          if (head.startsWith('#extm3u') || head.startsWith('<!doctype') || head.startsWith('<html')) {
            return true;
          }
        } finally {
          raf.closeSync();
        }
      }
      return false;
    } catch (_) {
      return true;
    }
  }

  final Directory? storageDirOverride;
  final List<DownloadTask> _tasks = [];
  final Map<String, DownloadStatus> _abortRequests = {};
  final Set<HttpClient> _activeClients = {};
  String? _activeTaskId;
  bool _initialized = false;

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  bool get isInitialized => _initialized;

  List<DownloadTask> get activeTasks =>
      _tasks.where((t) => t.status == DownloadStatus.downloading || t.status == DownloadStatus.resolving || t.status == DownloadStatus.queued || t.status == DownloadStatus.paused || t.status == DownloadStatus.failed).toList();

  List<DownloadTask> get completedTasks =>
      _tasks.where((t) => t.status == DownloadStatus.completed).toList();

  int get activeCount =>
      _tasks.where((t) => t.isActive).length;

  int get totalDownloadedBytes => _tasks
      .where((t) => t.status == DownloadStatus.completed)
      .fold<int>(0, (acc, t) => acc + t.bytesDownloaded);

  DownloadTask? findTask(String mediaId, {String? episodeId}) {
    final id = DownloadTask.taskKey(mediaId, episodeId: episodeId);
    for (final t in _tasks) {
      if (t.id == id) return t;
    }
    return null;
  }

  DownloadTask? findCompleted(String mediaId, {String? episodeId}) {
    final t = findTask(mediaId, episodeId: episodeId);
    if (t != null && t.status == DownloadStatus.completed && t.localVideoPath != null) {
      final file = File(t.localVideoPath!);
      final isPlaylist = t.localVideoPath!.toLowerCase().endsWith('.m3u8');
      if (file.existsSync()) {
        if (!isPlaylist && isCorruptOrPlaylistFile(file)) {
          return null;
        }
        if (isPlaylist && t.bytesDownloaded > 0 && t.bytesDownloaded < minValidVideoBytes) {
          return null;
        }
        return t;
      }
    }
    return null;
  }

  /// Returns the completed offline task matching [server], or any completed task
  /// when [server] is null / Auto (`__auto__`). Explicit online servers only match
  /// when the download recorded that same server id or name.
  DownloadTask? findCompletedForServer(
    String mediaId, {
    String? episodeId,
    Server? server,
  }) {
    final task = findCompleted(mediaId, episodeId: episodeId);
    if (task == null) return null;
    if (server == null || server.id == '__auto__') return task;
    final hasTag = (task.serverId != null &&
            task.serverId!.isNotEmpty &&
            !task.serverId!.startsWith('__')) ||
        (task.serverName != null && task.serverName!.trim().isNotEmpty);
    if (!hasTag) return null;
    return task.matchesServerIdOrName(server.id, server.name) ? task : null;
  }

  Future<void> _init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw != null && raw.isNotEmpty) {
        final list = (jsonDecode(raw) as List<dynamic>?) ?? const [];
        for (final item in list) {
          if (item is Map) {
            var task = DownloadTask.fromJson(Map<String, dynamic>.from(item));
            // Pause any interrupted downloads on restart so user can resume cleanly
            if (task.status == DownloadStatus.downloading ||
                task.status == DownloadStatus.resolving ||
                task.status == DownloadStatus.queued) {
              task = task.copyWith(status: DownloadStatus.paused);
            } else if (task.status == DownloadStatus.completed &&
                task.localVideoPath != null &&
                task.localVideoPath!.isNotEmpty) {
              final f = File(task.localVideoPath!);
              final isPlaylist = task.localVideoPath!.toLowerCase().endsWith('.m3u8');
              if ((!isPlaylist && isCorruptOrPlaylistFile(f)) ||
                  (isPlaylist && (!f.existsSync() || (task.bytesDownloaded > 0 && task.bytesDownloaded < minValidVideoBytes)))) {
                task = task.copyWith(
                  status: DownloadStatus.failed,
                  progress: 0.0,
                  error: 'Incomplete playlist file — tap Retry to re-download',
                );
              }
            }
            _tasks.add(task);
          }
        }
      }
    } catch (_) {}
    _initialized = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _storageKey,
        jsonEncode(_tasks.map((t) => t.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<String> getDownloadsDirectoryPath() async {
    final root = await _resolveRootDir();
    return root.path;
  }

  Future<bool> openDownloadsFolder() async {
    if (kIsWeb) return false;
    try {
      final root = await _resolveRootDir();
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [root.path], runInShell: true);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [root.path]);
        return true;
      }
      if (Platform.isLinux) {
        await Process.start('xdg-open', [root.path]);
        return true;
      }
    } catch (_) {}
    return false;
  }

  Future<Directory> _resolveRootDir() async {
    if (storageDirOverride != null) {
      await storageDirOverride!.create(recursive: true);
      return storageDirOverride!;
    }
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final nativeDir = await _androidChannel.invokeMethod<String>('getOfflineDownloadsDir');
        if (nativeDir != null && nativeDir.isNotEmpty) {
          final d = Directory(nativeDir);
          await d.create(recursive: true);
          return d;
        }
      } catch (_) {}
    }
    final home = Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      final d = Directory('$home${Platform.pathSeparator}Downloads${Platform.pathSeparator}Tomo');
      await d.create(recursive: true);
      return d;
    }
    final fallback = Directory('${Directory.systemTemp.path}${Platform.pathSeparator}TomoDownloads');
    await fallback.create(recursive: true);
    return fallback;
  }

  Directory _taskDir(Directory root, DownloadTask task) {
    final slug = task.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return Directory('${root.path}${Platform.pathSeparator}$slug');
  }

  void _upsertTask(DownloadTask updated, {bool save = true}) {
    final idx = _tasks.indexWhere((t) => t.id == updated.id);
    if (idx != -1) {
      _tasks[idx] = updated;
    } else {
      _tasks.insert(0, updated);
    }
    notifyListeners();
    if (save) {
      unawaited(_persist());
    }
  }

  Future<void> enqueueMovieDownload({
    required MediaItem item,
    String quality = 'Best',
    String? serverId,
    String? serverName,
    StreamResult? preResolvedStream,
  }) async {
    if (kIsWeb) return;
    final id = DownloadTask.taskKey(item.id);
    final existing = findCompleted(item.id);
    if (existing != null) return;

    final selectedSource = preResolvedStream != null && preResolvedStream.sources.isNotEmpty
        ? pickPreferredQualitySource(preResolvedStream.sources, quality, preferConcrete: true)
        : null;
    final resolvedProvider = preResolvedStream?.provider?.trim();
    final effectiveServerName =
        (serverName != null && serverName.trim().isNotEmpty)
            ? serverName.trim()
            : (resolvedProvider != null && resolvedProvider.isNotEmpty ? resolvedProvider : null);

    final task = DownloadTask(
      id: id,
      mediaId: item.id,
      title: item.title,
      subtitle: item.year,
      poster: item.poster,
      preferredQuality: quality,
      resolvedQuality: selectedSource?.quality ?? '',
      status: DownloadStatus.queued,
      streamUrl: selectedSource?.url ?? '',
      isM3U8: selectedSource?.isM3U8 ?? false,
      headers: preResolvedStream?.headers ?? const {},
      serverId: serverId,
      serverName: effectiveServerName,
      createdAt: DateTime.now(),
    );
    _abortRequests.remove(id);
    _upsertTask(task);
    _pumpQueue();
  }

  Future<void> enqueueEpisodeDownload({
    required MediaItem item,
    required Episode episode,
    String quality = 'Best',
    String? serverId,
    String? serverName,
  }) async {
    if (kIsWeb) return;
    final id = DownloadTask.taskKey(item.id, episodeId: episode.id);
    final existing = findCompleted(item.id, episodeId: episode.id);
    if (existing != null) return;

    final epLabel = episode.title.isNotEmpty
        ? 'S${episode.season} E${episode.number} • ${episode.title}'
        : 'Season ${episode.season} Episode ${episode.number}';

    final task = DownloadTask(
      id: id,
      mediaId: item.id,
      title: item.title,
      subtitle: epLabel,
      poster: item.poster,
      episodeId: episode.id,
      season: episode.season,
      episodeNumber: episode.number,
      preferredQuality: quality,
      status: DownloadStatus.queued,
      serverId: serverId,
      serverName: (serverName != null && serverName.trim().isNotEmpty) ? serverName.trim() : null,
      createdAt: DateTime.now(),
    );
    _abortRequests.remove(id);
    _upsertTask(task);
    _pumpQueue();
  }

  Future<int> enqueueBatchSeasonDownload({
    required MediaItem item,
    required List<Episode> episodes,
    String quality = 'Best',
    String? serverId,
    String? serverName,
  }) async {
    if (kIsWeb) return 0;
    int added = 0;
    // Iterate in reverse when inserting at index 0, or append in order so E1 downloads first
    for (final ep in episodes) {
      final id = DownloadTask.taskKey(item.id, episodeId: ep.id);
      final done = findCompleted(item.id, episodeId: ep.id);
      if (done != null) continue;
      final existingIdx = _tasks.indexWhere((t) => t.id == id);
      if (existingIdx != -1 && _tasks[existingIdx].isActive) continue;

      final epLabel = ep.title.isNotEmpty
          ? 'S${ep.season} E${ep.number} • ${ep.title}'
          : 'Season ${ep.season} Episode ${ep.number}';
      final task = DownloadTask(
        id: id,
        mediaId: item.id,
        title: item.title,
        subtitle: epLabel,
        poster: item.poster,
        episodeId: ep.id,
        season: ep.season,
        episodeNumber: ep.number,
        preferredQuality: quality,
        status: DownloadStatus.queued,
        serverId: serverId,
        serverName: (serverName != null && serverName.trim().isNotEmpty) ? serverName.trim() : null,
        createdAt: DateTime.now(),
      );
      _abortRequests.remove(id);
      if (existingIdx != -1) {
        _tasks[existingIdx] = task;
      } else {
        _tasks.add(task);
      }
      added++;
    }
    if (added > 0) {
      notifyListeners();
      unawaited(_persist());
      _pumpQueue();
    }
    return added;
  }

  void pauseTask(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    if (_activeTaskId == taskId) {
      _abortRequests[taskId] = DownloadStatus.paused;
      _abortHttpClients();
    } else if (_tasks[idx].status == DownloadStatus.queued) {
      _upsertTask(_tasks[idx].copyWith(status: DownloadStatus.paused));
    }
  }

  void pauseAll() {
    for (final t in _tasks.toList()) {
      if (t.isActive) pauseTask(t.id);
    }
  }

  void resumeTask(String taskId) {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    final t = _tasks[idx];
    if (t.status == DownloadStatus.paused || t.status == DownloadStatus.failed) {
      _abortRequests.remove(taskId);
      _upsertTask(t.copyWith(status: DownloadStatus.queued, error: null));
      _pumpQueue();
    }
  }

  Future<void> cancelTask(String taskId) async {
    final idx = _tasks.indexWhere((t) => t.id == taskId);
    if (idx == -1) return;
    if (_activeTaskId == taskId) {
      _abortRequests[taskId] = DownloadStatus.cancelled;
      _abortHttpClients();
    } else {
      final task = _tasks[idx];
      _tasks.removeAt(idx);
      notifyListeners();
      unawaited(_persist());
      await _cleanupTaskFiles(task);
    }
  }

  Future<void> deleteDownload(String taskId) async {
    await cancelTask(taskId);
  }

  Future<void> _cleanupTaskFiles(DownloadTask task) async {
    try {
      final root = await _resolveRootDir();
      final dir = _taskDir(root, task);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  void _abortHttpClients() {
    for (final c in _activeClients.toList()) {
      try {
        c.close(force: true);
      } catch (_) {}
    }
    _activeClients.clear();
  }

  void _checkAborted(String taskId) {
    final reason = _abortRequests[taskId];
    if (reason != null) {
      throw _AbortDownloadException(reason);
    }
  }

  void _pumpQueue() {
    if (_activeTaskId != null) return;
    final nextIdx = _tasks.indexWhere((t) => t.status == DownloadStatus.queued);
    if (nextIdx == -1) return;
    final nextTask = _tasks[nextIdx];
    _activeTaskId = nextTask.id;
    unawaited(_executeTask(nextTask));
  }

  Future<void> _executeTask(DownloadTask initialTask) async {
    final taskId = initialTask.id;
    var task = initialTask;

    try {
      _checkAborted(taskId);
      final rootDir = await _resolveRootDir();
      final outDir = _taskDir(rootDir, task);
      await outDir.create(recursive: true);

      String streamUrl = task.streamUrl;
      Map<String, String> headers = Map<String, String>.from(task.headers);
      String resolvedQuality = task.resolvedQuality;
      bool isM3U8 = task.isM3U8 || looksLikeM3U8Url(streamUrl);
      String? subUrl;

      if (streamUrl.isEmpty) {
        task = task.copyWith(status: DownloadStatus.resolving, progress: 0.01);
        _upsertTask(task);

        final epId = (task.episodeId != null && task.episodeId!.isNotEmpty) ? task.episodeId! : task.mediaId;
        final servers = await ApiService().getServers(epId, title: task.title);
        _checkAborted(taskId);

        if (servers.isEmpty) {
          throw Exception('No streaming servers available for "${task.title}"');
        }

        final orderedServers = <Server>[];
        if (task.serverId != null && !task.serverId!.startsWith('__')) {
          final prefSrv = servers.where((s) => s.id == task.serverId);
          orderedServers.addAll(prefSrv);
        }
        orderedServers.addAll(
          servers.where((s) => s.id != task.serverId && !s.id.contains('-dub-')),
        );

        StreamResult? resolved;
        Server? resolvedServer;
        String? lastErr;
        for (final srv in orderedServers.take(5)) {
          _checkAborted(taskId);
          final detailed = await ApiService().getSourcesDetailed(srv.id, title: task.title);
          if (detailed.result != null && detailed.result!.sources.isNotEmpty) {
            resolved = detailed.result;
            resolvedServer = srv;
            break;
          }
          if (detailed.error != null && detailed.error!.isNotEmpty) {
            lastErr = detailed.error;
          }
        }

        if (resolved == null || resolved.sources.isEmpty) {
          throw Exception(lastErr ?? 'Could not resolve downloadable stream.');
        }

        final picked = pickPreferredQualitySource(
          resolved.sources,
          task.preferredQuality,
          preferConcrete: true,
        );
        streamUrl = picked.url;
        isM3U8 = picked.isM3U8 || looksLikeM3U8Url(streamUrl);
        resolvedQuality = picked.quality;
        headers = Map<String, String>.from(resolved.headers);

        if (resolved.subtitles.isNotEmpty) {
          final enSub = resolved.subtitles.firstWhere(
            (s) => s.url.trim().isNotEmpty && s.lang.toLowerCase().contains('en'),
            orElse: () => resolved!.subtitles.firstWhere(
              (s) => s.url.trim().isNotEmpty,
              orElse: () => SubtitleTrack(url: '', lang: ''),
            ),
          );
          if (enSub.url.trim().isNotEmpty) {
            subUrl = enSub.url.trim();
          }
        }

        final providerName = resolved.provider?.trim();
        task = task.copyWith(
          streamUrl: streamUrl,
          isM3U8: isM3U8,
          headers: headers,
          resolvedQuality: resolvedQuality,
          serverId: resolvedServer?.id ?? task.serverId,
          serverName: (providerName != null && providerName.isNotEmpty)
              ? providerName
              : (resolvedServer?.name ?? task.serverName),
          status: DownloadStatus.downloading,
        );
        _upsertTask(task);
      } else {
        task = task.copyWith(status: DownloadStatus.downloading);
        _upsertTask(task);
      }

      // Download optional subtitle alongside offline video
      String? localSubPath;
      if (subUrl != null && subUrl.isNotEmpty) {
        localSubPath = await _downloadSubtitleToDir(subUrl, outDir, headers);
      }

      int lastNotifyMs = 0;
      final sw = Stopwatch()..start();

      void handleProgress(double ratio, int doneBytes, int estTotalBytes) {
        final now = sw.elapsedMilliseconds;
        if (now - lastNotifyMs >= 200 || ratio >= 1.0) {
          lastNotifyMs = now;
          task = task.copyWith(
            progress: ratio.clamp(0.0, 1.0),
            bytesDownloaded: doneBytes,
            totalBytes: estTotalBytes,
          );
          _upsertTask(task, save: false);
        }
      }

      late final String localVideoPath;
      if (isM3U8) {
        localVideoPath = await downloadHlsPlaylistToDir(
          playlistUrl: streamUrl,
          outputDir: outDir,
          preferredQuality: task.preferredQuality,
          headers: headers,
          taskId: taskId,
          onProgress: handleProgress,
        );
      } else {
        try {
          localVideoPath = await _downloadDirectBinary(
            url: streamUrl,
            outputFile: File('${outDir.path}${Platform.pathSeparator}video.mp4'),
            headers: headers,
            taskId: taskId,
            onProgress: handleProgress,
          );
        } on _RedirectToHlsException catch (redirect) {
          task = task.copyWith(streamUrl: redirect.playlistUrl, isM3U8: true);
          _upsertTask(task);
          localVideoPath = await downloadHlsPlaylistToDir(
            playlistUrl: redirect.playlistUrl,
            outputDir: outDir,
            preferredQuality: task.preferredQuality,
            headers: headers,
            taskId: taskId,
            onProgress: handleProgress,
          );
        }
      }

      _checkAborted(taskId);
      final finalBytes = await _computeDirectorySize(outDir);
      if (finalBytes < minValidVideoBytes) {
        throw Exception('Incomplete stream ($finalBytes bytes) — try another server');
      }
      task = task.copyWith(
        status: DownloadStatus.completed,
        progress: 1.0,
        bytesDownloaded: finalBytes,
        totalBytes: finalBytes,
        localVideoPath: localVideoPath,
        localSubtitlePath: localSubPath,
        error: null,
      );
      _upsertTask(task);
    } on _AbortDownloadException catch (abort) {
      if (abort.reasonStatus == DownloadStatus.cancelled) {
        _tasks.removeWhere((t) => t.id == taskId);
        notifyListeners();
        unawaited(_persist());
        await _cleanupTaskFiles(task);
      } else {
        _upsertTask(task.copyWith(status: DownloadStatus.paused, error: null));
      }
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      _upsertTask(task.copyWith(status: DownloadStatus.failed, error: msg));
    } finally {
      _abortRequests.remove(taskId);
      if (_activeTaskId == taskId) {
        _activeTaskId = null;
      }
      _pumpQueue();
    }
  }

  Future<String?> _downloadSubtitleToDir(
    String rawUrl,
    Directory outDir,
    Map<String, String> headers,
  ) async {
    try {
      String fetchUrl = rawUrl.trim();
      if (fetchUrl.startsWith('/')) {
        fetchUrl = '${ApiService().baseUrl}$fetchUrl';
      }
      final bytes = await _httpGetBytes(fetchUrl, headers: headers);
      var text = utf8.decode(bytes, allowMalformed: true);
      if (text.trim().isEmpty) return null;
      if (!text.trimLeft().startsWith('WEBVTT')) {
        final reSRT = RegExp(r'(\d{2}:\d{2}:\d{2}),(\d{3})');
        text = 'WEBVTT\n\n${text.replaceAllMapped(reSRT, (m) => '${m[1]}.${m[2]}')}';
      }
      final subFile = File('${outDir.path}${Platform.pathSeparator}subtitle.vtt');
      await subFile.writeAsString(text);
      return subFile.path;
    } catch (_) {
      return null;
    }
  }

  Future<int> _computeDirectorySize(Directory dir) async {
    int total = 0;
    try {
      await for (final entity in dir.list(recursive: true)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
    } catch (_) {}
    return total;
  }

  Future<List<int>> _httpGetBytes(
    String url, {
    Map<String, String> headers = const {},
    String? taskId,
  }) async {
    Object? lastErr;
    const backoffs = [Duration(milliseconds: 400), Duration(milliseconds: 900)];
    for (int attempt = 0; attempt < 3; attempt++) {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
      _activeClients.add(client);
      try {
        Uri current = Uri.parse(url);
        for (int hop = 0; hop < 8; hop++) {
          if (taskId != null) _checkAborted(taskId);
          final req = await client.getUrl(current).timeout(const Duration(seconds: 20));
          req.followRedirects = false;
          headers.forEach((k, v) {
            if (k.isNotEmpty && v.isNotEmpty) req.headers.set(k, v);
          });
          if (req.headers.value(HttpHeaders.userAgentHeader) == null) {
            req.headers.set(
              HttpHeaders.userAgentHeader,
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            );
          }
          final resp = await req.close().timeout(const Duration(seconds: 25));
          if (resp.statusCode >= 300 && resp.statusCode < 400) {
            final loc = resp.headers.value(HttpHeaders.locationHeader);
            await resp.drain<void>();
            if (loc == null || loc.isEmpty) {
              throw HttpException('Redirect ${resp.statusCode} without location', uri: current);
            }
            current = current.resolve(loc);
            continue;
          }
          if (resp.statusCode != HttpStatus.ok) {
            await resp.drain<void>();
            throw HttpException('HTTP ${resp.statusCode} fetching segment/playlist', uri: current);
          }
          final builder = BytesBuilder(copy: false);
          await for (final chunk in resp.timeout(const Duration(seconds: 30))) {
            if (taskId != null) _checkAborted(taskId);
            builder.add(chunk);
          }
          return builder.takeBytes();
        }
        throw HttpException('Too many redirects', uri: current);
      } on _AbortDownloadException {
        rethrow;
      } catch (e) {
        lastErr = e;
        if (attempt < backoffs.length) {
          await Future.delayed(backoffs[attempt]);
        }
      } finally {
        _activeClients.remove(client);
        try {
          client.close(force: true);
        } catch (_) {}
      }
    }
    throw lastErr ?? const HttpException('Segment download failed after retries');
  }

  String? _parseMasterAudioRendition(String body, Uri baseUri) {
    final lines = const LineSplitter().convert(body);
    final uriRe = RegExp(r'URI="([^"]+)"');
    String? firstAudio;
    String? englishAudio;
    String? defaultAudio;
    for (final raw in lines) {
      final line = raw.trim();
      if (!line.startsWith('#EXT-X-MEDIA:') || !line.toUpperCase().contains('TYPE=AUDIO')) continue;
      final m = uriRe.firstMatch(line);
      if (m == null) continue;
      final resolved = baseUri.resolve(m.group(1)!).toString();
      firstAudio ??= resolved;
      final upper = line.toUpperCase();
      if (upper.contains('DEFAULT=YES')) {
        defaultAudio ??= resolved;
      }
      if (upper.contains('LANGUAGE="EN') || upper.contains('NAME="ENGLISH')) {
        englishAudio ??= resolved;
      }
    }
    return defaultAudio ?? englishAudio ?? firstAudio;
  }

  Future<({String playlistPath, int bytesDownloaded})> _downloadMediaPlaylist({
    required Uri playlistUri,
    required String body,
    required Directory outputDir,
    required String filePrefix,
    required String playlistFileName,
    required Map<String, String> headers,
    String? taskId,
    required void Function(double ratio, int doneBytes, int estTotalBytes) onProgress,
  }) async {
    final lines = const LineSplitter().convert(body);
    final outLines = <String>[];
    final assetJobs = <({Uri remoteUri, File localFile})>[];
    final uriPattern = RegExp(r'URI="([^"]+)"');
    int segIdx = 0;
    int keyIdx = 0;
    int mapIdx = 0;

    bool expectSegmentUri = false;
    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        outLines.add(rawLine);
        continue;
      }

      if (line.startsWith('#EXT-X-KEY') || line.startsWith('#EXT-X-MAP')) {
        final match = uriPattern.firstMatch(line);
        if (match != null) {
          final relUri = match.group(1)!;
          final remoteUri = playlistUri.resolve(relUri);
          final localName = line.startsWith('#EXT-X-KEY')
              ? '${filePrefix}key_${keyIdx++}.bin'
              : '${filePrefix}init_${mapIdx++}.mp4';
          final localFile = File('${outputDir.path}${Platform.pathSeparator}$localName');
          assetJobs.add((remoteUri: remoteUri, localFile: localFile));
          outLines.add(line.replaceRange(match.start, match.end, 'URI="$localName"'));
          continue;
        }
        outLines.add(line);
        continue;
      }

      if (line.startsWith('#EXTINF')) {
        expectSegmentUri = true;
        outLines.add(line);
        continue;
      }

      if (line.startsWith('#')) {
        outLines.add(line);
        continue;
      }

      if (expectSegmentUri || !line.startsWith('#')) {
        expectSegmentUri = false;
        final remoteUri = playlistUri.resolve(line);
        final pathLower = remoteUri.path.toLowerCase();
        final ext = pathLower.endsWith('.m4s')
            ? '.m4s'
            : (pathLower.endsWith('.aac') ? '.aac' : '.ts');
        final localName = '${filePrefix}seg_${segIdx.toString().padLeft(5, '0')}$ext';
        segIdx++;
        final localFile = File('${outputDir.path}${Platform.pathSeparator}$localName');
        assetJobs.add((remoteUri: remoteUri, localFile: localFile));
        outLines.add(localName);
      }
    }

    if (assetJobs.isEmpty) {
      throw const HttpException('HLS playlist contained 0 downloadable segments');
    }

    int completedCount = 0;
    int downloadedBytes = 0;
    int nextJobIdx = 0;
    const int workerCount = 4;

    Future<void> worker() async {
      while (true) {
        if (taskId != null) _checkAborted(taskId);
        if (nextJobIdx >= assetJobs.length) return;
        final job = assetJobs[nextJobIdx++];

        if (await job.localFile.exists() && await job.localFile.length() > 0) {
          downloadedBytes += await job.localFile.length();
          completedCount++;
          final ratio = completedCount / assetJobs.length;
          final estTotal = ((downloadedBytes / completedCount) * assetJobs.length).round();
          onProgress(ratio, downloadedBytes, estTotal);
          continue;
        }

        final segBytes = await _httpGetBytes(
          job.remoteUri.toString(),
          headers: headers,
          taskId: taskId,
        );
        final partFile = File('${job.localFile.path}.part');
        await partFile.writeAsBytes(segBytes);
        await partFile.rename(job.localFile.path);

        downloadedBytes += segBytes.length;
        completedCount++;
        final ratio = completedCount / assetJobs.length;
        final estTotal = ((downloadedBytes / completedCount) * assetJobs.length).round();
        onProgress(ratio, downloadedBytes, estTotal);
      }
    }

    await Future.wait(List.generate(workerCount, (_) => worker()));
    if (taskId != null) _checkAborted(taskId);

    final outPlaylist = File('${outputDir.path}${Platform.pathSeparator}$playlistFileName');
    await outPlaylist.writeAsString('${outLines.join('\n')}\n');
    return (playlistPath: outPlaylist.path, bytesDownloaded: downloadedBytes);
  }

  /// Packages an online HLS `.m3u8` (including master playlist variant + separate audio rendition)
  /// into a self-contained local folder playable completely offline via media_kit.
  Future<String> downloadHlsPlaylistToDir({
    required String playlistUrl,
    required Directory outputDir,
    String preferredQuality = 'Best',
    Map<String, String> headers = const {},
    String? taskId,
    void Function(double ratio, int doneBytes, int totalBytes)? onProgress,
  }) async {
    await outputDir.create(recursive: true);

    Uri currentUri = Uri.parse(playlistUrl);
    String body = utf8.decode(
      await _httpGetBytes(currentUri.toString(), headers: headers, taskId: taskId),
      allowMalformed: true,
    );

    String? separateAudioUrl;
    String? chosenStreamInf;
    // Resolve master playlist down to concrete video variant + optional separate audio rendition.
    for (int depth = 0; depth < 2 && body.contains('#EXT-X-STREAM-INF'); depth++) {
      separateAudioUrl ??= _parseMasterAudioRendition(body, currentUri);
      final variants = _parseMasterVariants(body, currentUri);
      if (variants.isEmpty) break;
      final chosen = pickPreferredQualitySource(variants, preferredQuality, preferConcrete: true);
      chosenStreamInf = '#EXT-X-STREAM-INF:BANDWIDTH=2500000,AUDIO="audio"';
      currentUri = Uri.parse(chosen.url);
      body = utf8.decode(
        await _httpGetBytes(currentUri.toString(), headers: headers, taskId: taskId),
        allowMalformed: true,
      );
    }

    if (separateAudioUrl != null && separateAudioUrl.isNotEmpty) {
      final videoRes = await _downloadMediaPlaylist(
        playlistUri: currentUri,
        body: body,
        outputDir: outputDir,
        filePrefix: 'v_',
        playlistFileName: 'video.m3u8',
        headers: headers,
        taskId: taskId,
        onProgress: (r, done, est) => onProgress?.call(r * 0.78, done, (est * 1.25).round()),
      );

      final audioUri = Uri.parse(separateAudioUrl);
      final audioBody = utf8.decode(
        await _httpGetBytes(audioUri.toString(), headers: headers, taskId: taskId),
        allowMalformed: true,
      );
      final audioRes = await _downloadMediaPlaylist(
        playlistUri: audioUri,
        body: audioBody,
        outputDir: outputDir,
        filePrefix: 'a_',
        playlistFileName: 'audio.m3u8',
        headers: headers,
        taskId: taskId,
        onProgress: (r, done, est) => onProgress?.call(
          0.78 + (r * 0.22),
          videoRes.bytesDownloaded + done,
          videoRes.bytesDownloaded + est,
        ),
      );

      final totalBytes = videoRes.bytesDownloaded + audioRes.bytesDownloaded;
      if (totalBytes < minValidVideoBytes) {
        throw Exception('Incomplete HLS download ($totalBytes bytes) — try another server');
      }

      final masterFile = File('${outputDir.path}${Platform.pathSeparator}index.m3u8');
      await masterFile.writeAsString(
        '#EXTM3U\n'
        '#EXT-X-VERSION:3\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="Audio",DEFAULT=YES,AUTOSELECT=YES,URI="audio.m3u8"\n'
        '${chosenStreamInf ?? '#EXT-X-STREAM-INF:BANDWIDTH=2500000,AUDIO="audio"'}\n'
        'video.m3u8\n',
      );
      onProgress?.call(1.0, totalBytes, totalBytes);
      return masterFile.path;
    }

    final singleRes = await _downloadMediaPlaylist(
      playlistUri: currentUri,
      body: body,
      outputDir: outputDir,
      filePrefix: '',
      playlistFileName: 'index.m3u8',
      headers: headers,
      taskId: taskId,
      onProgress: (r, done, est) => onProgress?.call(r, done, est),
    );
    if (singleRes.bytesDownloaded < minValidVideoBytes) {
      throw Exception('Incomplete HLS download (${singleRes.bytesDownloaded} bytes) — try another server');
    }
    onProgress?.call(1.0, singleRes.bytesDownloaded, singleRes.bytesDownloaded);
    return singleRes.playlistPath;
  }

  List<StreamSource> _parseMasterVariants(String body, Uri baseUri) {
    final lines = const LineSplitter().convert(body);
    final resRe = RegExp(r'RESOLUTION=(\d+)x(\d+)');
    final bwRe = RegExp(r'BANDWIDTH=(\d+)');
    final variants = <StreamSource>[];

    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
      String? uriLine;
      for (int j = i + 1; j < lines.length; j++) {
        final cand = lines[j].trim();
        if (cand.isEmpty) continue;
        if (cand.startsWith('#')) break;
        uriLine = cand;
        i = j;
        break;
      }
      if (uriLine == null) continue;
      final resM = resRe.firstMatch(line);
      final bwM = bwRe.firstMatch(line);
      final h = resM != null ? int.tryParse(resM.group(2)!) ?? 0 : 0;
      final bw = bwM != null ? int.tryParse(bwM.group(1)!) ?? 0 : 0;
      final label = h > 0 ? '${h}p' : (bw > 0 ? '${bw ~/ 1000}kbps' : 'Auto');
      variants.add(StreamSource(
        url: baseUri.resolve(uriLine).toString(),
        quality: label,
        isM3U8: true,
      ));
    }
    return variants;
  }

  Future<String> _downloadDirectBinary({
    required String url,
    required File outputFile,
    Map<String, String> headers = const {},
    String? taskId,
    void Function(double ratio, int doneBytes, int totalBytes)? onProgress,
  }) async {
    await outputFile.parent.create(recursive: true);
    final partFile = File('${outputFile.path}.part');
    int existingLen = await partFile.exists() ? await partFile.length() : 0;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..autoUncompress = false;
    _activeClients.add(client);

    IOSink? sink;
    try {
      Uri current = Uri.parse(url);
      HttpClientResponse? finalResp;
      for (int hop = 0; hop < 8; hop++) {
        if (taskId != null) _checkAborted(taskId);
        final req = await client.getUrl(current).timeout(const Duration(seconds: 20));
        req.followRedirects = false;
        headers.forEach((k, v) {
          if (k.isNotEmpty && v.isNotEmpty) req.headers.set(k, v);
        });
        if (req.headers.value(HttpHeaders.userAgentHeader) == null) {
          req.headers.set(
            HttpHeaders.userAgentHeader,
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          );
        }
        if (existingLen > 0) {
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=$existingLen-');
        }
        final resp = await req.close().timeout(const Duration(seconds: 25));
        if (resp.statusCode >= 300 && resp.statusCode < 400) {
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          await resp.drain<void>();
          if (loc == null || loc.isEmpty) {
            throw HttpException('Redirect ${resp.statusCode} missing location', uri: current);
          }
          current = current.resolve(loc);
          continue;
        }
        if (resp.statusCode != HttpStatus.ok && resp.statusCode != HttpStatus.partialContent) {
          await resp.drain<void>();
          throw HttpException('HTTP ${resp.statusCode} downloading video', uri: current);
        }
        finalResp = resp;
        break;
      }

      if (finalResp == null) {
        throw HttpException('Too many redirects', uri: current);
      }

      final contentType = (finalResp.headers.value(HttpHeaders.contentTypeHeader) ?? '').toLowerCase();
      if (contentType.contains('mpegurl') || contentType.contains('vnd.apple.mpegurl')) {
        await finalResp.drain<void>();
        if (await partFile.exists()) {
          await partFile.delete();
        }
        throw _RedirectToHlsException(current.toString());
      }
      if (contentType.contains('text/html')) {
        await finalResp.drain<void>();
        throw Exception('Server returned webpage instead of video stream');
      }

      final isPartial = finalResp.statusCode == HttpStatus.partialContent;
      if (!isPartial) {
        existingLen = 0;
      }
      final respLen = finalResp.contentLength;
      final totalBytes = respLen > 0 ? existingLen + respLen : 0;

      final outSink = partFile.openWrite(mode: isPartial ? FileMode.append : FileMode.write);
      sink = outSink;
      int received = existingLen;
      bool checkedMagic = existingLen > 0;

      await for (final chunk in finalResp.timeout(const Duration(seconds: 30))) {
        if (taskId != null) _checkAborted(taskId);
        if (!checkedMagic && chunk.isNotEmpty) {
          checkedMagic = true;
          final sniffLen = chunk.length < 64 ? chunk.length : 64;
          final sniff = utf8.decode(chunk.sublist(0, sniffLen), allowMalformed: true).trimLeft().toLowerCase();
          if (sniff.startsWith('#extm3u')) {
            await outSink.close();
            sink = null;
            if (await partFile.exists()) {
              await partFile.delete();
            }
            throw _RedirectToHlsException(current.toString());
          }
          if (sniff.startsWith('<!doctype') || sniff.startsWith('<html')) {
            await outSink.close();
            sink = null;
            if (await partFile.exists()) {
              await partFile.delete();
            }
            throw Exception('Server returned webpage instead of video stream');
          }
        }
        outSink.add(chunk);
        received += chunk.length;
        final ratio = totalBytes > 0 ? (received / totalBytes).clamp(0.0, 1.0) : 0.25;
        onProgress?.call(ratio, received, totalBytes);
      }

      await outSink.flush();
      await outSink.close();
      sink = null;

      if (received < minValidVideoBytes) {
        throw Exception('Incomplete stream ($received bytes) — try another server');
      }

      await partFile.rename(outputFile.path);
      onProgress?.call(1.0, received, received);
      return outputFile.path;
    } finally {
      _activeClients.remove(client);
      try {
        await sink?.close();
      } catch (_) {}
      try {
        client.close(force: true);
      } catch (_) {}
    }
  }
}
