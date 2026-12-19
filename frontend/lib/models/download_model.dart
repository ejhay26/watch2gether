enum DownloadStatus {
  queued,
  resolving,
  downloading,
  paused,
  completed,
  failed,
  cancelled,
}

class DownloadTask {
  final String id;
  final String mediaId;
  final String title;
  final String? subtitle;
  final String poster;
  final String? episodeId;
  final int season;
  final int episodeNumber;
  final String preferredQuality;
  final String resolvedQuality;
  final DownloadStatus status;
  final double progress;
  final int bytesDownloaded;
  final int totalBytes;
  final String? localVideoPath;
  final String? localSubtitlePath;
  final String streamUrl;
  final bool isM3U8;
  final Map<String, String> headers;
  final String? serverId;
  final String? serverName;
  final String? error;
  final DateTime createdAt;

  const DownloadTask({
    required this.id,
    required this.mediaId,
    required this.title,
    this.subtitle,
    this.poster = '',
    this.episodeId,
    this.season = 1,
    this.episodeNumber = 1,
    this.preferredQuality = 'Best',
    this.resolvedQuality = '',
    this.status = DownloadStatus.queued,
    this.progress = 0.0,
    this.bytesDownloaded = 0,
    this.totalBytes = 0,
    this.localVideoPath,
    this.localSubtitlePath,
    this.streamUrl = '',
    this.isM3U8 = false,
    this.headers = const {},
    this.serverId,
    this.serverName,
    this.error,
    required this.createdAt,
  });

  bool matchesServerIdOrName(String srvId, String srvName) {
    if (serverId != null && serverId!.isNotEmpty && !serverId!.startsWith('__')) {
      if (serverId == srvId) return true;
    }
    if (serverName != null && serverName!.trim().isNotEmpty && srvName.trim().isNotEmpty) {
      final a = serverName!.trim().toLowerCase();
      final b = srvName.trim().toLowerCase();
      if (a == b || a.contains(b) || b.contains(a)) return true;
    }
    return false;
  }

  bool get isSeries => episodeId != null && episodeId!.isNotEmpty && episodeId != mediaId;
  bool get isActive =>
      status == DownloadStatus.queued ||
      status == DownloadStatus.resolving ||
      status == DownloadStatus.downloading;

  static String taskKey(String mediaId, {String? episodeId}) {
    final ep = (episodeId != null && episodeId.isNotEmpty) ? episodeId : 'movie';
    return 'dl_${mediaId}_$ep';
  }

  DownloadTask copyWith({
    String? id,
    String? mediaId,
    String? title,
    String? subtitle,
    String? poster,
    String? episodeId,
    int? season,
    int? episodeNumber,
    String? preferredQuality,
    String? resolvedQuality,
    DownloadStatus? status,
    double? progress,
    int? bytesDownloaded,
    int? totalBytes,
    String? localVideoPath,
    String? localSubtitlePath,
    String? streamUrl,
    bool? isM3U8,
    Map<String, String>? headers,
    String? serverId,
    String? serverName,
    String? error,
    DateTime? createdAt,
  }) {
    return DownloadTask(
      id: id ?? this.id,
      mediaId: mediaId ?? this.mediaId,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      poster: poster ?? this.poster,
      episodeId: episodeId ?? this.episodeId,
      season: season ?? this.season,
      episodeNumber: episodeNumber ?? this.episodeNumber,
      preferredQuality: preferredQuality ?? this.preferredQuality,
      resolvedQuality: resolvedQuality ?? this.resolvedQuality,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      bytesDownloaded: bytesDownloaded ?? this.bytesDownloaded,
      totalBytes: totalBytes ?? this.totalBytes,
      localVideoPath: localVideoPath ?? this.localVideoPath,
      localSubtitlePath: localSubtitlePath ?? this.localSubtitlePath,
      streamUrl: streamUrl ?? this.streamUrl,
      isM3U8: isM3U8 ?? this.isM3U8,
      headers: headers ?? this.headers,
      serverId: serverId ?? this.serverId,
      serverName: serverName ?? this.serverName,
      error: error,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    final statusStr = json['status']?.toString() ?? 'queued';
    final status = DownloadStatus.values.firstWhere(
      (s) => s.name == statusStr,
      orElse: () => DownloadStatus.queued,
    );
    final rawHeaders = (json['headers'] as Map<String, dynamic>?) ?? const {};
    return DownloadTask(
      id: json['id']?.toString() ?? '',
      mediaId: json['media_id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      subtitle: json['subtitle']?.toString(),
      poster: json['poster']?.toString() ?? '',
      episodeId: json['episode_id']?.toString(),
      season: (json['season'] as num?)?.toInt() ?? 1,
      episodeNumber: (json['episode_number'] as num?)?.toInt() ?? 1,
      preferredQuality: json['preferred_quality']?.toString() ?? 'Best',
      resolvedQuality: json['resolved_quality']?.toString() ?? '',
      status: status,
      progress: (json['progress'] as num?)?.toDouble() ?? 0.0,
      bytesDownloaded: (json['bytes_downloaded'] as num?)?.toInt() ?? 0,
      totalBytes: (json['total_bytes'] as num?)?.toInt() ?? 0,
      localVideoPath: json['local_video_path']?.toString(),
      localSubtitlePath: json['local_subtitle_path']?.toString(),
      streamUrl: json['stream_url']?.toString() ?? '',
      isM3U8: json['is_m3u8'] == true,
      headers: rawHeaders.map((k, v) => MapEntry(k, v.toString())),
      serverId: json['server_id']?.toString(),
      serverName: json['server_name']?.toString(),
      error: json['error']?.toString(),
      createdAt: DateTime.tryParse(json['created_at']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'media_id': mediaId,
        'title': title,
        'subtitle': subtitle,
        'poster': poster,
        'episode_id': episodeId,
        'season': season,
        'episode_number': episodeNumber,
        'preferred_quality': preferredQuality,
        'resolved_quality': resolvedQuality,
        'status': status.name,
        'progress': progress,
        'bytes_downloaded': bytesDownloaded,
        'total_bytes': totalBytes,
        'local_video_path': localVideoPath,
        'local_subtitle_path': localSubtitlePath,
        'stream_url': streamUrl,
        'is_m3u8': isM3U8,
        'headers': headers,
        'server_id': serverId,
        'server_name': serverName,
        'error': error,
        'created_at': createdAt.toIso8601String(),
      };
}
