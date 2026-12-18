class Participant {
  final String id;
  final String username;
  final bool isHost;

  Participant({
    required this.id,
    required this.username,
    required this.isHost,
  });

  factory Participant.fromJson(Map<String, dynamic> json) {
    return Participant(
      id: json['id'] ?? '',
      username: json['username'] ?? 'Anonymous',
      isHost: json['is_host'] ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'username': username,
    'is_host': isHost,
  };
}

class ChatMessage {
  final String id;
  final String userId;
  final String username;
  final String message;
  final DateTime timestamp;

  ChatMessage({
    required this.id,
    required this.userId,
    required this.username,
    required this.message,
    required this.timestamp,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] ?? '',
      userId: json['user_id'] ?? '',
      username: json['username'] ?? 'User',
      message: json['message'] ?? '',
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse(json['timestamp']) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'username': username,
    'message': message,
    'timestamp': timestamp.toIso8601String(),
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
  }) : lastUpdated = lastUpdated ?? DateTime.now();

  double get currentPosition {
    if (!isPlaying) return playbackPosition;
    final elapsedSec = DateTime.now().difference(lastUpdated).inMilliseconds / 1000.0;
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
      };

  factory RoomStateData.fromJson(Map<String, dynamic> json) {
    final rawParts = (json['participants'] as List<dynamic>?) ?? [];
    final rawChat = (json['recent_chat'] as List<dynamic>?) ?? [];

    return RoomStateData(
      roomId: json['room_id'] ?? '',
      hostId: json['host_id'] ?? '',
      mediaId: json['media_id'] ?? '',
      title: json['title'] ?? '',
      streamUrl: json['stream_url'] ?? '',
      episodeId: json['episode_id'] ?? '',
      serverId: json['server_id']?.toString(),
      serverName: json['server_name']?.toString(),
      headers: (json['headers'] as Map<String, dynamic>?)?.map((k, v) => MapEntry(k, v.toString())),
      playbackPosition: (json['playback_position'] as num?)?.toDouble() ?? 0.0,
      isPlaying: json['is_playing'] ?? false,
      participants: rawParts.map((e) => Participant.fromJson(e)).toList(),
      recentChat: rawChat.map((e) => ChatMessage.fromJson(e)).toList(),
      lastUpdated: DateTime.now(),
    );
  }
}
