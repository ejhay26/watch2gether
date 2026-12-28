const String kAppSyncVersion = '1.1.67';
const int kSyncProtocolVersion = 2;

class Participant {
  final String id;
  final String username;
  final bool isHost;
  final String? appVersion;
  final int syncProtocolVersion;
  final int joinedAtMs;
  final String? activityStatus;

  Participant({
    required this.id,
    required this.username,
    required this.isHost,
    this.appVersion,
    this.syncProtocolVersion = 1,
    int? joinedAtMs,
    this.activityStatus,
  }) : joinedAtMs = joinedAtMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;

  Participant copyWith({
    String? id,
    String? username,
    bool? isHost,
    String? appVersion,
    int? syncProtocolVersion,
    int? joinedAtMs,
    String? activityStatus,
    bool clearActivityStatus = false,
  }) {
    return Participant(
      id: id ?? this.id,
      username: username ?? this.username,
      isHost: isHost ?? this.isHost,
      appVersion: appVersion ?? this.appVersion,
      syncProtocolVersion: syncProtocolVersion ?? this.syncProtocolVersion,
      joinedAtMs: joinedAtMs ?? this.joinedAtMs,
      activityStatus: clearActivityStatus
          ? null
          : (activityStatus ?? this.activityStatus),
    );
  }

  factory Participant.fromJson(Map<String, dynamic> json) {
    return Participant(
      id: json['id']?.toString() ?? '',
      username: json['username']?.toString() ?? 'Anonymous',
      isHost: json['is_host'] as bool? ?? false,
      appVersion: json['app_version']?.toString(),
      syncProtocolVersion:
          (json['sync_protocol_version'] as num?)?.toInt() ?? 1,
      joinedAtMs: (json['joined_at_ms'] as num?)?.toInt(),
      activityStatus: json['activity_status']?.toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'is_host': isHost,
    if (appVersion != null && appVersion!.isNotEmpty) 'app_version': appVersion,
    'sync_protocol_version': syncProtocolVersion,
    'joined_at_ms': joinedAtMs,
    if (activityStatus != null && activityStatus!.isNotEmpty)
      'activity_status': activityStatus,
  };
}

class ChatMessage {
  final String id;
  final String userId;
  final String username;
  final String message;

  /// Always normalized in UTC then converted to the viewer's local timezone on display.
  final DateTime timestamp;
  final String? replyToId;
  final String? replyToUsername;
  final String? replyToPreview;
  final String? stickerId;
  final bool isSystem;
  final bool isSpoiler;
  final Map<String, List<String>> reactions;

  ChatMessage({
    required this.id,
    required this.userId,
    required this.username,
    required this.message,
    DateTime? timestamp,
    this.replyToId,
    this.replyToUsername,
    this.replyToPreview,
    this.stickerId,
    this.isSystem = false,
    this.isSpoiler = false,
    Map<String, List<String>>? reactions,
  }) : timestamp = (timestamp ?? DateTime.now()).toUtc(),
       reactions = reactions ?? const {};

  int get timestampUtcMs => timestamp.toUtc().millisecondsSinceEpoch;

  /// Real local send time formatted in the viewer's own timezone regardless of sender country.
  String get formattedLocalTime {
    final local = timestamp.toLocal();
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final min = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$min $period';
  }

  ChatMessage copyWith({
    String? id,
    String? userId,
    String? username,
    String? message,
    DateTime? timestamp,
    String? replyToId,
    String? replyToUsername,
    String? replyToPreview,
    String? stickerId,
    bool? isSystem,
    bool? isSpoiler,
    Map<String, List<String>>? reactions,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      username: username ?? this.username,
      message: message ?? this.message,
      timestamp: timestamp ?? this.timestamp,
      replyToId: replyToId ?? this.replyToId,
      replyToUsername: replyToUsername ?? this.replyToUsername,
      replyToPreview: replyToPreview ?? this.replyToPreview,
      stickerId: stickerId ?? this.stickerId,
      isSystem: isSystem ?? this.isSystem,
      isSpoiler: isSpoiler ?? this.isSpoiler,
      reactions: reactions ?? this.reactions,
    );
  }

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    DateTime parsedUtc;
    final rawUtcMs = (json['timestamp_utc_ms'] as num?)?.toInt();
    if (rawUtcMs != null && rawUtcMs > 0) {
      parsedUtc = DateTime.fromMillisecondsSinceEpoch(rawUtcMs, isUtc: true);
    } else if (json['timestamp'] != null) {
      parsedUtc =
          (DateTime.tryParse(json['timestamp'].toString()) ?? DateTime.now())
              .toUtc();
    } else {
      parsedUtc = DateTime.now().toUtc();
    }

    final parsedReactions = <String, List<String>>{};
    final rawReacts = json['reactions'];
    if (rawReacts is Map) {
      rawReacts.forEach((k, v) {
        if (v is List) {
          final users = v
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList();
          if (users.isNotEmpty) parsedReactions[k.toString()] = users;
        }
      });
    }

    return ChatMessage(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? '',
      username: json['username']?.toString() ?? 'User',
      message: json['message']?.toString() ?? '',
      timestamp: parsedUtc,
      replyToId: json['reply_to_id']?.toString(),
      replyToUsername: json['reply_to_username']?.toString(),
      replyToPreview: json['reply_to_preview']?.toString(),
      stickerId: json['sticker_id']?.toString(),
      isSystem: json['is_system'] as bool? ?? false,
      isSpoiler: json['is_spoiler'] as bool? ?? false,
      reactions: parsedReactions,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'username': username,
    'message': message,
    'timestamp': timestamp.toUtc().toIso8601String(),
    'timestamp_utc_ms': timestampUtcMs,
    if (replyToId != null && replyToId!.isNotEmpty) 'reply_to_id': replyToId,
    if (replyToUsername != null && replyToUsername!.isNotEmpty)
      'reply_to_username': replyToUsername,
    if (replyToPreview != null && replyToPreview!.isNotEmpty)
      'reply_to_preview': replyToPreview,
    if (stickerId != null && stickerId!.isNotEmpty) 'sticker_id': stickerId,
    if (isSystem) 'is_system': true,
    if (isSpoiler) 'is_spoiler': true,
    if (reactions.isNotEmpty) 'reactions': reactions,
  };
}

class RoomStateData {
  final String roomId;
  final String hostId;
  final String mediaId;
  final String title;
  final String streamUrl;
  final String episodeId;
  final String? serverId;
  final String? serverName;
  final Map<String, String>? headers;
  final double playbackPosition;
  final bool isPlaying;
  final List<Participant> participants;
  final List<ChatMessage> recentChat;
  final DateTime lastUpdated;
  final String? hostAppVersion;
  final int syncProtocolVersion;
  final bool bufferWaitEnabled;

  RoomStateData({
    required this.roomId,
    required this.hostId,
    required this.mediaId,
    required this.title,
    required this.streamUrl,
    required this.episodeId,
    this.serverId,
    this.serverName,
    this.headers,
    required this.playbackPosition,
    required this.isPlaying,
    required this.participants,
    required this.recentChat,
    DateTime? lastUpdated,
    this.hostAppVersion,
    this.syncProtocolVersion = 1,
    this.bufferWaitEnabled = false,
  }) : lastUpdated = lastUpdated ?? DateTime.now();

  double get currentPosition {
    if (!isPlaying) return playbackPosition;
    final elapsedSec =
        DateTime.now().difference(lastUpdated).inMilliseconds / 1000.0;
    return playbackPosition + elapsedSec;
  }

  RoomStateData copyWith({
    String? roomId,
    String? hostId,
    String? mediaId,
    String? title,
    String? streamUrl,
    String? episodeId,
    String? serverId,
    String? serverName,
    Map<String, String>? headers,
    double? playbackPosition,
    bool? isPlaying,
    List<Participant>? participants,
    List<ChatMessage>? recentChat,
    DateTime? lastUpdated,
    String? hostAppVersion,
    int? syncProtocolVersion,
    bool? bufferWaitEnabled,
  }) {
    return RoomStateData(
      roomId: roomId ?? this.roomId,
      hostId: hostId ?? this.hostId,
      mediaId: mediaId ?? this.mediaId,
      title: title ?? this.title,
      streamUrl: streamUrl ?? this.streamUrl,
      episodeId: episodeId ?? this.episodeId,
      serverId: serverId ?? this.serverId,
      serverName: serverName ?? this.serverName,
      headers: headers ?? this.headers,
      playbackPosition: playbackPosition ?? this.playbackPosition,
      isPlaying: isPlaying ?? this.isPlaying,
      participants: participants ?? this.participants,
      recentChat: recentChat ?? this.recentChat,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      hostAppVersion: hostAppVersion ?? this.hostAppVersion,
      syncProtocolVersion: syncProtocolVersion ?? this.syncProtocolVersion,
      bufferWaitEnabled: bufferWaitEnabled ?? this.bufferWaitEnabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'room_id': roomId,
    'host_id': hostId,
    'media_id': mediaId,
    'title': title,
    'stream_url': streamUrl,
    'episode_id': episodeId,
    if (serverId != null) 'server_id': serverId,
    if (serverName != null) 'server_name': serverName,
    if (headers != null) 'headers': headers,
    'playback_position': playbackPosition,
    'is_playing': isPlaying,
    'participants': participants.map((e) => e.toJson()).toList(),
    'recent_chat': recentChat.map((e) => e.toJson()).toList(),
    if (hostAppVersion != null) 'host_app_version': hostAppVersion,
    'sync_protocol_version': syncProtocolVersion,
    'buffer_wait_enabled': bufferWaitEnabled,
  };

  factory RoomStateData.fromJson(Map<String, dynamic> json) {
    final rawParts = (json['participants'] as List<dynamic>?) ?? [];
    final rawChat = (json['recent_chat'] as List<dynamic>?) ?? [];

    return RoomStateData(
      roomId: json['room_id']?.toString() ?? '',
      hostId: json['host_id']?.toString() ?? '',
      mediaId: json['media_id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      streamUrl: json['stream_url']?.toString() ?? '',
      episodeId: json['episode_id']?.toString() ?? '',
      serverId: json['server_id']?.toString(),
      serverName: json['server_name']?.toString(),
      headers: (json['headers'] as Map<String, dynamic>?)?.map(
        (k, v) => MapEntry(k, v.toString()),
      ),
      playbackPosition: (json['playback_position'] as num?)?.toDouble() ?? 0.0,
      isPlaying: json['is_playing'] as bool? ?? false,
      participants: rawParts
          .whereType<Map<String, dynamic>>()
          .map(Participant.fromJson)
          .toList(),
      recentChat: rawChat
          .whereType<Map<String, dynamic>>()
          .map(ChatMessage.fromJson)
          .toList(),
      lastUpdated: DateTime.now(),
      hostAppVersion: json['host_app_version']?.toString(),
      syncProtocolVersion:
          (json['sync_protocol_version'] as num?)?.toInt() ?? 1,
      bufferWaitEnabled: json['buffer_wait_enabled'] as bool? ?? false,
    );
  }
}
