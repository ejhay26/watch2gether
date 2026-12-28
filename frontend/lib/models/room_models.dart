const String kAppSyncVersion = '1.1.67';
const int kSyncProtocolVersion = 3;

/// Watch-along control mode when a regular member hosts their own side-video inside a room.
enum SideStreamControlMode { privateSolo, viewOnly, canPlayPause, coControl }

extension SideStreamControlModeX on SideStreamControlMode {
  String get wireKey {
    switch (this) {
      case SideStreamControlMode.privateSolo:
        return 'private_solo';
      case SideStreamControlMode.viewOnly:
        return 'view_only';
      case SideStreamControlMode.canPlayPause:
        return 'can_play_pause';
      case SideStreamControlMode.coControl:
        return 'co_control';
    }
  }

  String get label {
    switch (this) {
      case SideStreamControlMode.privateSolo:
        return 'Private Solo';
      case SideStreamControlMode.viewOnly:
        return 'View Only';
      case SideStreamControlMode.canPlayPause:
        return 'Play/Pause';
      case SideStreamControlMode.coControl:
        return 'Co-Control';
    }
  }

  static SideStreamControlMode fromWire(String? raw) {
    switch (raw) {
      case 'private_solo':
        return SideStreamControlMode.privateSolo;
      case 'can_play_pause':
        return SideStreamControlMode.canPlayPause;
      case 'co_control':
        return SideStreamControlMode.coControl;
      default:
        return SideStreamControlMode.viewOnly;
    }
  }
}

/// 8-capability atomic Watch Party permission set (configurable as room default + per-member override).
class MemberPermissions {
  final bool canPlayPause;
  final bool canSeek;
  final bool canChangeSource;
  final bool canChangeEpisode;
  final bool canChangeMedia;
  final bool canSetSpeed;
  final bool canChat;
  final bool canReact;

  const MemberPermissions({
    this.canPlayPause = true,
    this.canSeek = true,
    this.canChangeSource = true,
    this.canChangeEpisode = false,
    this.canChangeMedia = false,
    this.canSetSpeed = false,
    this.canChat = true,
    this.canReact = true,
  });

  /// Preset 1: Co-Watch (Balanced default for friends).
  static const MemberPermissions coWatch = MemberPermissions(
    canPlayPause: true,
    canSeek: true,
    canChangeSource: true,
    canChangeEpisode: false,
    canChangeMedia: false,
    canSetSpeed: false,
    canChat: true,
    canReact: true,
  );

  /// Preset 2: Play/Pause Only (bathroom/snack breaks allowed, timeline locked).
  static const MemberPermissions playPauseOnly = MemberPermissions(
    canPlayPause: true,
    canSeek: false,
    canChangeSource: false,
    canChangeEpisode: false,
    canChangeMedia: false,
    canSetSpeed: false,
    canChat: true,
    canReact: true,
  );

  /// Preset 3: Cinema / Host-Only (strict theater screening).
  static const MemberPermissions cinemaHostOnly = MemberPermissions(
    canPlayPause: false,
    canSeek: false,
    canChangeSource: false,
    canChangeEpisode: false,
    canChangeMedia: false,
    canSetSpeed: false,
    canChat: true,
    canReact: true,
  );

  /// Preset 4: Open Control (equal co-DJ).
  static const MemberPermissions openControl = MemberPermissions(
    canPlayPause: true,
    canSeek: true,
    canChangeSource: true,
    canChangeEpisode: true,
    canChangeMedia: true,
    canSetSpeed: true,
    canChat: true,
    canReact: true,
  );

  /// Host always possesses 100% full permissions.
  static const MemberPermissions fullHost = openControl;

  String get shortSummary {
    if (!canChat && !canPlayPause && !canSeek) return 'Muted • View Only';
    if (canPlayPause &&
        canSeek &&
        canChangeSource &&
        canChangeEpisode &&
        canChangeMedia &&
        canSetSpeed) {
      return 'Open Control';
    }
    if (canPlayPause && canSeek && canChangeSource && !canChangeMedia) {
      return 'Co-Watch';
    }
    if (canPlayPause && !canSeek && !canChangeSource && !canChangeMedia) {
      return 'Play/Pause Only';
    }
    if (!canPlayPause && !canSeek && !canChangeSource && !canChangeMedia) {
      return 'Cinema (View Only)';
    }
    return 'Custom';
  }

  MemberPermissions copyWith({
    bool? canPlayPause,
    bool? canSeek,
    bool? canChangeSource,
    bool? canChangeEpisode,
    bool? canChangeMedia,
    bool? canSetSpeed,
    bool? canChat,
    bool? canReact,
  }) {
    return MemberPermissions(
      canPlayPause: canPlayPause ?? this.canPlayPause,
      canSeek: canSeek ?? this.canSeek,
      canChangeSource: canChangeSource ?? this.canChangeSource,
      canChangeEpisode: canChangeEpisode ?? this.canChangeEpisode,
      canChangeMedia: canChangeMedia ?? this.canChangeMedia,
      canSetSpeed: canSetSpeed ?? this.canSetSpeed,
      canChat: canChat ?? this.canChat,
      canReact: canReact ?? this.canReact,
    );
  }

  factory MemberPermissions.fromJson(Map<String, dynamic> json) {
    return MemberPermissions(
      canPlayPause: json['can_play_pause'] as bool? ?? true,
      canSeek: json['can_seek'] as bool? ?? true,
      canChangeSource: json['can_change_source'] as bool? ?? true,
      canChangeEpisode: json['can_change_episode'] as bool? ?? false,
      canChangeMedia: json['can_change_media'] as bool? ?? false,
      canSetSpeed: json['can_set_speed'] as bool? ?? false,
      canChat: json['can_chat'] as bool? ?? true,
      canReact: json['can_react'] as bool? ?? true,
    );
  }

  Map<String, dynamic> toJson() => {
    'can_play_pause': canPlayPause,
    'can_seek': canSeek,
    'can_change_source': canChangeSource,
    'can_change_episode': canChangeEpisode,
    'can_change_media': canChangeMedia,
    'can_set_speed': canSetSpeed,
    'can_chat': canChat,
    'can_react': canReact,
  };
}

/// Metadata advertised by a member playing a video so others in Members/Chat can see & join.
class ActiveMemberStream {
  final String ownerId;
  final String ownerName;
  final String mediaId;
  final String title;
  final String streamUrl;
  final String episodeId;
  final String? serverId;
  final String? serverName;
  final Map<String, String>? headers;
  final double positionSeconds;
  final bool isPlaying;
  final bool isBuffering;
  final SideStreamControlMode controlMode;

  const ActiveMemberStream({
    required this.ownerId,
    required this.ownerName,
    required this.mediaId,
    required this.title,
    required this.streamUrl,
    this.episodeId = '',
    this.serverId,
    this.serverName,
    this.headers,
    this.positionSeconds = 0.0,
    this.isPlaying = true,
    this.isBuffering = false,
    this.controlMode = SideStreamControlMode.viewOnly,
  });

  bool get isJoinable =>
      mediaId.isNotEmpty &&
      streamUrl.isNotEmpty &&
      controlMode != SideStreamControlMode.privateSolo;

  factory ActiveMemberStream.fromJson(Map<String, dynamic> json) {
    return ActiveMemberStream(
      ownerId: json['owner_id']?.toString() ?? '',
      ownerName: json['owner_name']?.toString() ?? '',
      mediaId: json['media_id']?.toString() ?? '',
      title: json['title']?.toString() ?? '',
      streamUrl: json['stream_url']?.toString() ?? '',
      episodeId: json['episode_id']?.toString() ?? '',
      serverId: json['server_id']?.toString(),
      serverName: json['server_name']?.toString(),
      headers: (json['headers'] as Map<String, dynamic>?)?.map(
        (k, v) => MapEntry(k, v.toString()),
      ),
      positionSeconds: (json['position_seconds'] as num?)?.toDouble() ?? 0.0,
      isPlaying: json['is_playing'] as bool? ?? true,
      isBuffering: json['is_buffering'] as bool? ?? false,
      controlMode: SideStreamControlModeX.fromWire(
        json['control_mode']?.toString(),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'owner_id': ownerId,
    'owner_name': ownerName,
    'media_id': mediaId,
    'title': title,
    'stream_url': streamUrl,
    'episode_id': episodeId,
    if (serverId != null) 'server_id': serverId,
    if (serverName != null) 'server_name': serverName,
    if (headers != null) 'headers': headers,
    'position_seconds': positionSeconds,
    'is_playing': isPlaying,
    'is_buffering': isBuffering,
    'control_mode': controlMode.wireKey,
  };
}

class Participant {
  final String id;
  final String username;
  final bool isHost;
  final String? appVersion;
  final int syncProtocolVersion;
  final int joinedAtMs;
  final String? activityStatus;
  final ActiveMemberStream? activeStream;

  /// If joined into someone's stream (`hostId` for main room stream, or another member's `ownerId`).
  final String? syncedToOwnerId;

  Participant({
    required this.id,
    required this.username,
    required this.isHost,
    this.appVersion,
    this.syncProtocolVersion = 1,
    int? joinedAtMs,
    this.activityStatus,
    this.activeStream,
    this.syncedToOwnerId,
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
    ActiveMemberStream? activeStream,
    bool clearActiveStream = false,
    String? syncedToOwnerId,
    bool clearSyncedToOwnerId = false,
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
      activeStream: clearActiveStream
          ? null
          : (activeStream ?? this.activeStream),
      syncedToOwnerId: clearSyncedToOwnerId
          ? null
          : (syncedToOwnerId ?? this.syncedToOwnerId),
    );
  }

  factory Participant.fromJson(Map<String, dynamic> json) {
    final rawStream = json['active_stream'];
    return Participant(
      id: json['id']?.toString() ?? '',
      username: json['username']?.toString() ?? 'Anonymous',
      isHost: json['is_host'] as bool? ?? false,
      appVersion: json['app_version']?.toString(),
      syncProtocolVersion:
          (json['sync_protocol_version'] as num?)?.toInt() ?? 1,
      joinedAtMs: (json['joined_at_ms'] as num?)?.toInt(),
      activityStatus: json['activity_status']?.toString(),
      activeStream: rawStream is Map<String, dynamic>
          ? ActiveMemberStream.fromJson(rawStream)
          : null,
      syncedToOwnerId: json['synced_to_owner_id']?.toString(),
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
    if (activeStream != null) 'active_stream': activeStream!.toJson(),
    if (syncedToOwnerId != null && syncedToOwnerId!.isNotEmpty)
      'synced_to_owner_id': syncedToOwnerId,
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

  /// Optional context of what video/timestamp the sender was watching when they sent this chat.
  final String? senderMediaId;
  final String? senderMediaTitle;
  final double? senderPositionSec;
  final String? senderStreamOwnerId;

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
    this.senderMediaId,
    this.senderMediaTitle,
    this.senderPositionSec,
    this.senderStreamOwnerId,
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
    String? senderMediaId,
    String? senderMediaTitle,
    double? senderPositionSec,
    String? senderStreamOwnerId,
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
      senderMediaId: senderMediaId ?? this.senderMediaId,
      senderMediaTitle: senderMediaTitle ?? this.senderMediaTitle,
      senderPositionSec: senderPositionSec ?? this.senderPositionSec,
      senderStreamOwnerId: senderStreamOwnerId ?? this.senderStreamOwnerId,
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
      senderMediaId: json['sender_media_id']?.toString(),
      senderMediaTitle: json['sender_media_title']?.toString(),
      senderPositionSec: (json['sender_position_sec'] as num?)?.toDouble(),
      senderStreamOwnerId: json['sender_stream_owner_id']?.toString(),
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
    if (senderMediaId != null && senderMediaId!.isNotEmpty)
      'sender_media_id': senderMediaId,
    if (senderMediaTitle != null && senderMediaTitle!.isNotEmpty)
      'sender_media_title': senderMediaTitle,
    if (senderPositionSec != null) 'sender_position_sec': senderPositionSec,
    if (senderStreamOwnerId != null && senderStreamOwnerId!.isNotEmpty)
      'sender_stream_owner_id': senderStreamOwnerId,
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
  final double playbackSpeed;
  final List<Participant> participants;
  final List<ChatMessage> recentChat;
  final DateTime lastUpdated;
  final String? hostAppVersion;
  final int syncProtocolVersion;
  final bool bufferWaitEnabled;
  final MemberPermissions defaultPermissions;
  final Map<String, MemberPermissions> memberOverrides;
  final String? activeInviteSessionId;
  final List<String> inviteConfirmedIds;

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
    this.playbackSpeed = 1.0,
    required this.participants,
    required this.recentChat,
    DateTime? lastUpdated,
    this.hostAppVersion,
    this.syncProtocolVersion = kSyncProtocolVersion,
    this.bufferWaitEnabled = true,
    this.defaultPermissions = MemberPermissions.coWatch,
    Map<String, MemberPermissions>? memberOverrides,
    this.activeInviteSessionId,
    List<String>? inviteConfirmedIds,
  }) : lastUpdated = lastUpdated ?? DateTime.now(),
       memberOverrides = memberOverrides ?? const {},
       inviteConfirmedIds = inviteConfirmedIds ?? const [];

  double get currentPosition {
    if (!isPlaying) return playbackPosition;
    final elapsedSec =
        DateTime.now().difference(lastUpdated).inMilliseconds / 1000.0;
    return playbackPosition + (elapsedSec * playbackSpeed);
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
    double? playbackSpeed,
    List<Participant>? participants,
    List<ChatMessage>? recentChat,
    DateTime? lastUpdated,
    String? hostAppVersion,
    int? syncProtocolVersion,
    bool? bufferWaitEnabled,
    MemberPermissions? defaultPermissions,
    Map<String, MemberPermissions>? memberOverrides,
    String? activeInviteSessionId,
    List<String>? inviteConfirmedIds,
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
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      participants: participants ?? this.participants,
      recentChat: recentChat ?? this.recentChat,
      lastUpdated: lastUpdated ?? this.lastUpdated,
      hostAppVersion: hostAppVersion ?? this.hostAppVersion,
      syncProtocolVersion: syncProtocolVersion ?? this.syncProtocolVersion,
      bufferWaitEnabled: bufferWaitEnabled ?? this.bufferWaitEnabled,
      defaultPermissions: defaultPermissions ?? this.defaultPermissions,
      memberOverrides: memberOverrides ?? this.memberOverrides,
      activeInviteSessionId:
          activeInviteSessionId ?? this.activeInviteSessionId,
      inviteConfirmedIds: inviteConfirmedIds ?? this.inviteConfirmedIds,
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
    'playback_speed': playbackSpeed,
    'participants': participants.map((e) => e.toJson()).toList(),
    'recent_chat': recentChat.map((e) => e.toJson()).toList(),
    if (hostAppVersion != null) 'host_app_version': hostAppVersion,
    'sync_protocol_version': syncProtocolVersion,
    'buffer_wait_enabled': bufferWaitEnabled,
    'default_permissions': defaultPermissions.toJson(),
    if (memberOverrides.isNotEmpty)
      'member_overrides': memberOverrides.map(
        (k, v) => MapEntry(k, v.toJson()),
      ),
    if (activeInviteSessionId != null)
      'active_invite_session_id': activeInviteSessionId,
    if (inviteConfirmedIds.isNotEmpty)
      'invite_confirmed_ids': inviteConfirmedIds,
  };

  factory RoomStateData.fromJson(Map<String, dynamic> json) {
    final rawParts = (json['participants'] as List<dynamic>?) ?? [];
    final rawChat = (json['recent_chat'] as List<dynamic>?) ?? [];
    final rawOverrides = json['member_overrides'];
    final parsedOverrides = <String, MemberPermissions>{};
    if (rawOverrides is Map) {
      rawOverrides.forEach((k, v) {
        if (v is Map<String, dynamic>) {
          parsedOverrides[k.toString()] = MemberPermissions.fromJson(v);
        }
      });
    }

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
      playbackSpeed: ((json['playback_speed'] as num?)?.toDouble() ?? 1.0)
          .clamp(0.25, 4.0),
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
      bufferWaitEnabled: json['buffer_wait_enabled'] as bool? ?? true,
      defaultPermissions: json['default_permissions'] is Map<String, dynamic>
          ? MemberPermissions.fromJson(
              json['default_permissions'] as Map<String, dynamic>,
            )
          : MemberPermissions.coWatch,
      memberOverrides: parsedOverrides,
      activeInviteSessionId: json['active_invite_session_id']?.toString(),
      inviteConfirmedIds:
          ((json['invite_confirmed_ids'] as List<dynamic>?) ?? const [])
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList(),
    );
  }
}
