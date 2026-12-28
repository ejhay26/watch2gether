import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/room_models.dart';
import 'local_store_service.dart';
import 'online_room_service.dart';
import 'p2p_mesh_service.dart';

enum RoomEngineMode { onlineCloud, localLan }

class RoomReplyDraft {
  final String messageId;
  final String username;
  final String preview;

  const RoomReplyDraft({
    required this.messageId,
    required this.username,
    required this.preview,
  });
}

class RoomService extends ChangeNotifier {
  final OnlineRoomService _online = OnlineRoomService();
  final P2PMeshService _mesh = P2PMeshService();

  RoomEngineMode _activeEngine = RoomEngineMode.onlineCloud;
  String? _currentRoomId;
  String? _userId;
  String? _username;
  RoomStateData? _state;
  bool _isConnected = false;

  // Draft, unread bookmark, popup, and typing state
  final Map<String, String> _draftByRoom = {};
  final Map<String, RoomReplyDraft?> _replyDraftByRoom = {};
  final Map<String, String> _typingUsers = {};
  final Map<String, Timer> _typingExpiryTimers = {};
  bool _isChatVisible = false;
  int _unreadCount = 0;
  String? _firstUnreadMessageId;
  ChatMessage? _latestPopupMessage;
  bool _bufferWaitEnabled = true;
  DateTime? _lastJoinNoticeAt;
  String? _lastJoinNoticePeerId;

  // Active video & side-stream tracking
  String? localActiveMediaId;
  String? localActiveMediaTitle;
  String?
  syncedStreamOwnerId; // null or hostId = main stream, other = member side-stream
  SideStreamControlMode mySideStreamControlMode =
      SideStreamControlMode.viewOnly;

  // Slow-net Ready-Check & Buffer-Wait state
  String? _readyCheckSessionId;
  final Set<String> _readyPeerIds = {};
  Timer? _readyCheckGraceTimer;
  bool _waitingOnInitialReadyCheck = false;
  final Map<String, String> _bufferingPeers = {}; // userId -> username
  Timer? _bufferWaitSafetyTimer;
  bool _pausedForBufferWait = false;

  // Playback sync event callbacks consumed by PlayerScreen & HomeScreen
  ValueChanged<RoomStateData>? onRoomStateReceived;
  Function(double position, int executeAtMs)? onPlayReceived;
  Function(double position)? onPauseReceived;
  Function(double position, int executeAtMs)? onSeekReceived;
  ValueChanged<double>? onSpeedChangedReceived;
  Function(bool holding, String? waitingOnName)? onBufferWaitHoldChanged;
  Function(bool holding, int readyCount, int expectedCount)?
  onReadyCheckStateChanged;
  VoidCallback? onKickedFromRoom;
  Function(ActiveMemberStream stream)? onJoinMemberStreamRequested;
  Function(
    String mediaId,
    String title,
    String streamUrl, {
    String? serverId,
    String? serverName,
    double? position,
    String? episodeId,
  })?
  onMediaChangedReceived;
  Function(
    String mediaId,
    String title,
    String streamUrl,
    String episodeId,
    Map<String, String>? headers, {
    String? serverId,
    String? serverName,
    String? hostName,
    String? sessionId,
  })?
  onPartyPlayPrompt;
  ValueChanged<double>? onJumpToTimestampRequested;
  double Function()? currentPlaybackSecondsProvider;

  bool get isInParty => _isConnected && _currentRoomId != null;
  String? get currentRoomId => _currentRoomId;
  String get currentUserId => _userId ?? LocalStoreService().peerId;
  String? get username => _username ?? LocalStoreService().username;
  RoomStateData? get state => _state;
  bool get isConnected => _isConnected;
  RoomEngineMode get activeEngine => _activeEngine;
  bool get isOnlineCloud => _activeEngine == RoomEngineMode.onlineCloud;
  bool get isHost => _activeEngine == RoomEngineMode.onlineCloud
      ? _online.isHost
      : _mesh.isHost;
  double get currentPosition => _state?.currentPosition ?? 0.0;
  String? get hostIpAddress => _mesh.localIpAddress;
  List<String> get availableHostIps => _mesh.availableIps;
  bool get isChatVisible => _isChatVisible;
  int get unreadCount => _unreadCount;
  String? get firstUnreadMessageId => _firstUnreadMessageId;
  ChatMessage? get latestPopupMessage => _latestPopupMessage;
  bool get bufferWaitEnabled => _state?.bufferWaitEnabled ?? _bufferWaitEnabled;
  List<String> get typingUsernames => List.unmodifiable(_typingUsers.values);
  bool get isWaitingOnInitialReadyCheck => _waitingOnInitialReadyCheck;
  bool get isPausedForBufferWait => _pausedForBufferWait;
  String? get bufferingPeerSummary =>
      _bufferingPeers.isEmpty ? null : _bufferingPeers.values.join(', ');

  int get readyPeerCount => _readyPeerIds.length;
  int get expectedReadyPeerCount {
    final confirmed = _state?.inviteConfirmedIds ?? const [];
    if (confirmed.length >= 2) return confirmed.length;
    return (_state?.participants.length ?? 1).clamp(1, 32);
  }

  /// Live confirmed join count (`1/2`, `4/6`) for the sticky top invitation banner.
  int get inviteConfirmedCount {
    final ids = _state?.inviteConfirmedIds ?? const [];
    return ids.isEmpty ? 1 : ids.length;
  }

  int get totalMemberCount => (_state?.participants.length ?? 1).clamp(1, 99);

  // --- Atomic Permission Resolution ---

  /// Effective room-level permissions for [userId] (Host always gets fullHost).
  MemberPermissions permissionsFor(String userId) {
    final st = _state;
    if (st == null) return MemberPermissions.fullHost;
    if (userId == st.hostId) return MemberPermissions.fullHost;
    final parts = st.participants.where((p) => p.id == userId).toList();
    if (parts.isNotEmpty && parts.first.isHost) {
      return MemberPermissions.fullHost;
    }
    return st.memberOverrides[userId] ?? st.defaultPermissions;
  }

  /// My effective playback permissions for the stream I am currently watching:
  /// - Watching solo (`!isPartySynced`) or my OWN side-stream -> 100% full freedom!
  /// - Synced to another member's side-stream -> governed by their [SideStreamControlMode]!
  /// - Synced to the main room stream -> governed by my [MemberPermissions]!
  MemberPermissions effectivePlaybackPermissions({
    required bool isPartySynced,
  }) {
    final myPerms = permissionsFor(currentUserId);
    if (!isInParty || !isPartySynced) {
      return MemberPermissions.fullHost.copyWith(
        canChat: myPerms.canChat,
        canReact: myPerms.canReact,
      );
    }
    final st = _state;
    if (st == null) return MemberPermissions.fullHost;
    final owner = syncedStreamOwnerId ?? st.hostId;
    if (owner == currentUserId) {
      // I am the owner/leader of this video stream!
      return MemberPermissions.fullHost.copyWith(
        canChat: myPerms.canChat,
        canReact: myPerms.canReact,
      );
    }
    if (owner != st.hostId) {
      // Synced to another member's side-stream -> check their SideStreamControlMode.
      final leader = st.participants.where((p) => p.id == owner).toList();
      final mode = leader.isNotEmpty && leader.first.activeStream != null
          ? leader.first.activeStream!.controlMode
          : SideStreamControlMode.viewOnly;
      switch (mode) {
        case SideStreamControlMode.coControl:
          return MemberPermissions.openControl.copyWith(
            canChat: myPerms.canChat,
            canReact: myPerms.canReact,
          );
        case SideStreamControlMode.canPlayPause:
          return MemberPermissions.playPauseOnly.copyWith(
            canChat: myPerms.canChat,
            canReact: myPerms.canReact,
          );
        case SideStreamControlMode.viewOnly:
        case SideStreamControlMode.privateSolo:
          return MemberPermissions.cinemaHostOnly.copyWith(
            canChat: myPerms.canChat,
            canReact: myPerms.canReact,
          );
      }
    }
    // Synced to main room stream -> apply my independent/default room permissions.
    return myPerms;
  }

  bool get canSendChat => !isInParty || permissionsFor(currentUserId).canChat;
  bool get canSendReaction =>
      !isInParty || permissionsFor(currentUserId).canReact;
  bool get canBroadcastNewRoomMedia =>
      !isInParty || isHost || permissionsFor(currentUserId).canChangeMedia;

  /// Returns peers running a different app or sync protocol version.
  List<Participant> get versionMismatchPeers {
    final parts = _state?.participants ?? const [];
    final myId = currentUserId;
    return parts.where((p) {
      if (p.id == myId) return false;
      final peerVer = (p.appVersion ?? '').trim();
      final protoDiff = p.syncProtocolVersion != kSyncProtocolVersion;
      final verDiff = peerVer.isNotEmpty && peerVer != kAppSyncVersion;
      return protoDiff || verDiff;
    }).toList();
  }

  /// Groups active streams across participants so Members & Chat can display live streams + watcher counts.
  List<({ActiveMemberStream stream, List<Participant> watchers})>
  get activeRoomStreams {
    final st = _state;
    if (st == null) return const [];
    final result =
        <({ActiveMemberStream stream, List<Participant> watchers})>[];
    final byOwner = <String, ActiveMemberStream>{};

    // Main room stream if active
    if (st.mediaId.isNotEmpty && st.streamUrl.isNotEmpty) {
      final hostPart = st.participants.where((p) => p.id == st.hostId).toList();
      final hostName = hostPart.isNotEmpty ? hostPart.first.username : 'Host';
      byOwner[st.hostId] = ActiveMemberStream(
        ownerId: st.hostId,
        ownerName: hostName,
        mediaId: st.mediaId,
        title: st.title,
        streamUrl: st.streamUrl,
        episodeId: st.episodeId,
        serverId: st.serverId,
        serverName: st.serverName,
        headers: st.headers,
        positionSeconds: st.currentPosition,
        isPlaying: st.isPlaying,
        controlMode: SideStreamControlMode.coControl,
      );
    }

    // Individual member streams (if watching a different video than the main room stream)
    for (final p in st.participants) {
      final s = p.activeStream;
      if (s != null && s.mediaId.isNotEmpty) {
        if (p.id == st.hostId && s.mediaId == st.mediaId) {
          byOwner[st.hostId] = s;
        } else if (s.mediaId != st.mediaId || p.syncedToOwnerId == p.id) {
          byOwner[p.id] = s;
        }
      }
    }

    byOwner.forEach((ownerId, stream) {
      final watchers = st.participants.where((p) {
        if (p.id == ownerId) return true;
        if (p.syncedToOwnerId != null && p.syncedToOwnerId!.isNotEmpty) {
          return p.syncedToOwnerId == ownerId;
        }
        return ownerId == st.hostId &&
            p.activeStream?.mediaId == stream.mediaId &&
            stream.mediaId.isNotEmpty;
      }).toList();
      result.add((stream: stream, watchers: watchers));
    });
    return result;
  }

  String get draftText =>
      _currentRoomId == null ? '' : (_draftByRoom[_currentRoomId!] ?? '');

  RoomReplyDraft? get replyDraft =>
      _currentRoomId == null ? null : _replyDraftByRoom[_currentRoomId!];

  void setDraft(String text) {
    final room = _currentRoomId;
    if (room == null) return;
    _draftByRoom[room] = text;
  }

  void setReplyDraft(RoomReplyDraft? draft) {
    final room = _currentRoomId;
    if (room == null) return;
    _replyDraftByRoom[room] = draft;
    notifyListeners();
  }

  void setChatVisible(bool visible) {
    if (_isChatVisible == visible) return;
    _isChatVisible = visible;
    if (visible) {
      _latestPopupMessage = null;
    } else {
      sendTyping(false);
    }
    notifyListeners();
  }

  void markAllRead() {
    _unreadCount = 0;
    _firstUnreadMessageId = null;
    _latestPopupMessage = null;
    notifyListeners();
  }

  void dismissPopup() {
    if (_latestPopupMessage == null) return;
    _latestPopupMessage = null;
    notifyListeners();
  }

  void _sendCustom(Map<String, dynamic> packet) {
    if (!isInParty) return;
    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendCustomPacket(packet);
    } else {
      _mesh.sendCustomPacket(packet);
    }
  }

  void _syncEngineState(RoomStateData next, {bool broadcastFull = false}) {
    _state = next;
    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.updateLocalState(next, broadcastFullState: broadcastFull);
    } else {
      _mesh.updateLocalState(next, broadcastFullState: broadcastFull);
    }
    notifyListeners();
  }

  // --- Host Permission Management & Kick ---

  void setRoomDefaultPermissions(
    MemberPermissions perms, {
    String? presetLabel,
    bool clearIndividualOverrides = false,
  }) {
    if (!isInParty || !isHost || _state == null) return;
    final nextOverrides = clearIndividualOverrides
        ? <String, MemberPermissions>{}
        : _state!.memberOverrides;
    final next = _state!.copyWith(
      defaultPermissions: perms,
      memberOverrides: nextOverrides,
    );
    _syncEngineState(next);
    _sendCustom({
      'type': 'UPDATE_PERMISSIONS',
      'default_permissions': perms.toJson(),
      'clear_overrides': clearIndividualOverrides,
      if (presetLabel != null) 'preset_label': presetLabel,
    });
    if (presetLabel != null && presetLabel.isNotEmpty) {
      _appendLocalSystemMessage('Host set room permissions to $presetLabel');
    }
  }

  void setMemberPermissionOverride(
    String targetUserId,
    MemberPermissions? overridePerms,
  ) {
    if (!isInParty || !isHost || _state == null) return;
    if (targetUserId == _state!.hostId) return;
    final nextMap = Map<String, MemberPermissions>.from(
      _state!.memberOverrides,
    );
    if (overridePerms == null) {
      nextMap.remove(targetUserId);
    } else {
      nextMap[targetUserId] = overridePerms;
    }
    final next = _state!.copyWith(memberOverrides: nextMap);
    _syncEngineState(next);
    _sendCustom({
      'type': 'UPDATE_PERMISSIONS',
      'target_user_id': targetUserId,
      'member_permissions': overridePerms?.toJson(),
    });
    final match = _state!.participants
        .where((p) => p.id == targetUserId)
        .toList();
    if (match.isNotEmpty) {
      final summary =
          (overridePerms ?? _state!.defaultPermissions).shortSummary;
      _appendLocalSystemMessage(
        'Host updated ${match.first.username} ($summary)',
      );
    }
  }

  void kickMember(String targetUserId) {
    if (!isInParty || !isHost || _state == null) return;
    if (targetUserId == currentUserId) return;
    final match = _state!.participants
        .where((p) => p.id == targetUserId)
        .toList();
    final kickedName = match.isNotEmpty ? match.first.username : 'Member';
    final remaining = _state!.participants
        .where((p) => p.id != targetUserId)
        .toList();
    _syncEngineState(_state!.copyWith(participants: remaining));
    _sendCustom({'type': 'KICK_MEMBER', 'target_user_id': targetUserId});
    _appendLocalSystemMessage('$kickedName was removed from the party');
  }

  // --- Invite Confirmation Counter (1/2, 4/6) ---

  void confirmPartyInviteJoin({String? sessionId}) {
    if (!isInParty || _state == null) return;
    final sid = sessionId ?? _state!.activeInviteSessionId ?? _state!.mediaId;
    final myId = currentUserId;
    final confirmed = List<String>.from(_state!.inviteConfirmedIds);
    if (!confirmed.contains(myId)) confirmed.add(myId);
    syncedStreamOwnerId = _state!.hostId;
    _syncEngineState(
      _state!.copyWith(
        activeInviteSessionId: sid,
        inviteConfirmedIds: confirmed,
      ),
    );
    _sendCustom({
      'type': 'PARTY_INVITE_ACK',
      'session_id': sid,
      'user_id': myId,
    });
  }

  // --- Side-Stream Advertising & Joining Any Member's Video ---

  void setMySideStreamMode(SideStreamControlMode mode) {
    mySideStreamControlMode = mode;
    notifyListeners();
  }

  void advertiseMyActiveStream(
    ActiveMemberStream? stream, {
    String? syncedOwnerId,
  }) {
    localActiveMediaId = stream?.mediaId;
    localActiveMediaTitle = stream?.title;
    syncedStreamOwnerId = syncedOwnerId;
    if (!isInParty || _state == null) return;
    final myId = currentUserId;
    final updatedParts = _state!.participants.map((p) {
      if (p.id == myId) {
        return p.copyWith(
          activeStream: stream,
          clearActiveStream: stream == null,
          syncedToOwnerId: syncedOwnerId,
          clearSyncedToOwnerId: syncedOwnerId == null || syncedOwnerId.isEmpty,
        );
      }
      return p;
    }).toList();
    _syncEngineState(_state!.copyWith(participants: updatedParts));
    _sendCustom({
      'type': 'SIDE_STREAM_UPDATE',
      'user_id': myId,
      'active_stream': stream?.toJson(),
      'synced_to_owner_id': syncedOwnerId,
    });
  }

  void requestJoinMemberStream(ActiveMemberStream stream) {
    syncedStreamOwnerId = stream.ownerId;
    if (stream.ownerId == _state?.hostId) {
      confirmPartyInviteJoin();
    }
    notifyListeners();
    onJoinMemberStreamRequested?.call(stream);
  }

  // --- Slow-Net Sync: Ready-Check Start & Real Buffer-Wait ---

  void setBufferWaitEnabled(bool enabled) {
    _bufferWaitEnabled = enabled;
    if (_state != null) {
      _syncEngineState(_state!.copyWith(bufferWaitEnabled: enabled));
      _sendCustom({'type': 'SET_BUFFER_WAIT', 'enabled': enabled});
    } else {
      notifyListeners();
    }
  }

  void beginInitialReadyCheck(String sessionId) {
    if (!isInParty || totalMemberCount < 2) return;
    _readyCheckSessionId = sessionId;
    _readyPeerIds
      ..clear()
      ..add(currentUserId);
    _waitingOnInitialReadyCheck = true;
    onReadyCheckStateChanged?.call(
      true,
      _readyPeerIds.length,
      expectedReadyPeerCount,
    );
    notifyListeners();
    _readyCheckGraceTimer?.cancel();
    _readyCheckGraceTimer = Timer(const Duration(seconds: 8), () {
      releaseInitialReadyCheck();
    });
  }

  void reportLocalStreamReady() {
    if (!isInParty || _state == null) return;
    final sid =
        _readyCheckSessionId ??
        _state!.activeInviteSessionId ??
        _state!.mediaId;
    _readyPeerIds.add(currentUserId);
    _sendCustom({
      'type': 'PEER_READY',
      'session_id': sid,
      'user_id': currentUserId,
    });
    _checkReadyThreshold();
  }

  void _checkReadyThreshold() {
    if (!_waitingOnInitialReadyCheck) return;
    final needed = expectedReadyPeerCount;
    onReadyCheckStateChanged?.call(true, _readyPeerIds.length, needed);
    if (_readyPeerIds.length >= needed) {
      releaseInitialReadyCheck();
    }
    notifyListeners();
  }

  void releaseInitialReadyCheck() {
    if (!_waitingOnInitialReadyCheck) return;
    _readyCheckGraceTimer?.cancel();
    _waitingOnInitialReadyCheck = false;
    onReadyCheckStateChanged?.call(
      false,
      _readyPeerIds.length,
      expectedReadyPeerCount,
    );
    notifyListeners();
  }

  void reportPeerBuffering({
    required bool isBuffering,
    required double position,
  }) {
    if (!isInParty || !bufferWaitEnabled) return;
    final myId = currentUserId;
    final myName = username ?? 'Member';
    _sendCustom({
      'type': 'PEER_BUFFERING',
      'user_id': myId,
      'username': myName,
      'is_buffering': isBuffering,
      'position': position,
      'stream_owner_id': syncedStreamOwnerId ?? _state?.hostId ?? '',
    });
  }

  void dismissBufferWaitHold() {
    _bufferWaitSafetyTimer?.cancel();
    _bufferingPeers.clear();
    if (_pausedForBufferWait) {
      _pausedForBufferWait = false;
      onBufferWaitHoldChanged?.call(false, null);
      notifyListeners();
    }
  }

  void requestJumpToTimestamp(double seconds) {
    onJumpToTimestampRequested?.call(seconds);
  }

  RoomService() {
    _initEngineHooks();
  }

  void _recordIncomingChat(ChatMessage chatMsg) {
    if (_state == null) return;
    if (!permissionsFor(chatMsg.userId).canChat && !chatMsg.isSystem) {
      return;
    }
    final myId = currentUserId;
    final updatedChat = List<ChatMessage>.from(_state!.recentChat);
    if (!updatedChat.any((m) => m.id == chatMsg.id)) {
      updatedChat.add(chatMsg);
      if (updatedChat.length > 150) updatedChat.removeAt(0);
    }
    _state = _state!.copyWith(recentChat: updatedChat);

    if (!chatMsg.isSystem && chatMsg.userId != myId) {
      _handleTypingEvent(chatMsg.userId, chatMsg.username, false);
      if (!_isChatVisible) {
        _unreadCount++;
        _firstUnreadMessageId ??= chatMsg.id;
        _latestPopupMessage = chatMsg;
      }
    }
    notifyListeners();
  }

  void _handleTypingEvent(String uid, String uname, bool isTyping) {
    if (uid == currentUserId) return;
    _typingExpiryTimers[uid]?.cancel();
    if (isTyping) {
      _typingUsers[uid] = uname.isNotEmpty ? uname : 'Someone';
      _typingExpiryTimers[uid] = Timer(const Duration(seconds: 4), () {
        if (_typingUsers.remove(uid) != null) notifyListeners();
      });
    } else {
      _typingUsers.remove(uid);
    }
    notifyListeners();
  }

  void _appendLocalSystemMessage(String text) {
    if (_state == null) return;
    final nowUtc = DateTime.now().toUtc();
    final sysMsg = ChatMessage(
      id: 'sys_${nowUtc.millisecondsSinceEpoch}_${text.hashCode.abs()}',
      userId: 'system',
      username: 'Party',
      message: text,
      timestamp: nowUtc,
      isSystem: true,
    );
    final updated = List<ChatMessage>.from(_state!.recentChat)..add(sysMsg);
    if (updated.length > 150) updated.removeAt(0);
    _state = _state!.copyWith(recentChat: updated);
    notifyListeners();
  }

  void _handleCustomPacket(Map<String, dynamic> msg) {
    if (_state == null) return;
    final type = msg['type']?.toString() ?? '';
    final senderId = msg['sender_id']?.toString() ?? '';

    switch (type) {
      case 'UPDATE_PERMISSIONS':
        // Only accept permission edits from the true Room Host!
        if (senderId.isNotEmpty && senderId != _state!.hostId) return;
        MemberPermissions nextDefault = _state!.defaultPermissions;
        final nextOverrides = Map<String, MemberPermissions>.from(
          _state!.memberOverrides,
        );
        if (msg['clear_overrides'] == true) {
          nextOverrides.clear();
        }
        if (msg['default_permissions'] is Map<String, dynamic>) {
          nextDefault = MemberPermissions.fromJson(
            msg['default_permissions'] as Map<String, dynamic>,
          );
        }
        final targetUid = msg['target_user_id']?.toString();
        if (targetUid != null && targetUid.isNotEmpty) {
          if (msg['member_permissions'] is Map<String, dynamic>) {
            nextOverrides[targetUid] = MemberPermissions.fromJson(
              msg['member_permissions'] as Map<String, dynamic>,
            );
          } else {
            nextOverrides.remove(targetUid);
          }
        }
        _syncEngineState(
          _state!.copyWith(
            defaultPermissions: nextDefault,
            memberOverrides: nextOverrides,
          ),
        );
        final preset = msg['preset_label']?.toString();
        if (preset != null && preset.isNotEmpty) {
          _appendLocalSystemMessage('Host set room permissions to $preset');
        } else if (targetUid == currentUserId) {
          _appendLocalSystemMessage(
            'Your permissions updated (${permissionsFor(currentUserId).shortSummary})',
          );
        }
        break;

      case 'KICK_MEMBER':
        if (senderId.isNotEmpty && senderId != _state!.hostId) return;
        final targetUid = msg['target_user_id']?.toString() ?? '';
        if (targetUid == currentUserId) {
          disconnect();
          onKickedFromRoom?.call();
        } else if (targetUid.isNotEmpty) {
          final remaining = _state!.participants
              .where((p) => p.id != targetUid)
              .toList();
          _syncEngineState(_state!.copyWith(participants: remaining));
        }
        break;

      case 'PARTY_INVITE_ACK':
        final uid = msg['user_id']?.toString() ?? senderId;
        final sid = msg['session_id']?.toString();
        if (uid.isNotEmpty) {
          final confirmed = List<String>.from(_state!.inviteConfirmedIds);
          if (!confirmed.contains(uid)) confirmed.add(uid);
          _syncEngineState(
            _state!.copyWith(
              activeInviteSessionId: sid ?? _state!.activeInviteSessionId,
              inviteConfirmedIds: confirmed,
            ),
          );
        }
        break;

      case 'SIDE_STREAM_UPDATE':
        final uid = msg['user_id']?.toString() ?? senderId;
        final rawStream = msg['active_stream'];
        final syncedOwner = msg['synced_to_owner_id']?.toString();
        final stream = rawStream is Map<String, dynamic>
            ? ActiveMemberStream.fromJson(rawStream)
            : null;
        final updatedParts = _state!.participants.map((p) {
          if (p.id == uid) {
            return p.copyWith(
              activeStream: stream,
              clearActiveStream: stream == null,
              syncedToOwnerId: syncedOwner,
              clearSyncedToOwnerId: syncedOwner == null || syncedOwner.isEmpty,
            );
          }
          return p;
        }).toList();
        _syncEngineState(_state!.copyWith(participants: updatedParts));
        break;

      case 'SIDE_PLAY':
      case 'SIDE_PAUSE':
      case 'SIDE_SEEK':
      case 'SIDE_SPEED':
        final ownerId = msg['stream_owner_id']?.toString() ?? '';
        if (ownerId.isEmpty || syncedStreamOwnerId != ownerId) return;
        // Validate sender is allowed on this side-stream
        if (senderId != ownerId) {
          final leader = _state!.participants
              .where((p) => p.id == ownerId)
              .toList();
          final mode = leader.isNotEmpty && leader.first.activeStream != null
              ? leader.first.activeStream!.controlMode
              : SideStreamControlMode.viewOnly;
          if (mode == SideStreamControlMode.viewOnly ||
              mode == SideStreamControlMode.privateSolo) {
            return;
          }
          if ((type == 'SIDE_SEEK' || type == 'SIDE_SPEED') &&
              mode != SideStreamControlMode.coControl) {
            return;
          }
        }
        final pos = (msg['position'] as num?)?.toDouble() ?? 0.0;
        final execAt =
            (msg['execute_at_ms'] as num?)?.toInt() ??
            DateTime.now().millisecondsSinceEpoch;
        if (type == 'SIDE_PLAY') onPlayReceived?.call(pos, execAt);
        if (type == 'SIDE_PAUSE') onPauseReceived?.call(pos);
        if (type == 'SIDE_SEEK') onSeekReceived?.call(pos, execAt);
        if (type == 'SIDE_SPEED') {
          final spd = ((msg['speed'] as num?)?.toDouble() ?? 1.0).clamp(
            0.25,
            4.0,
          );
          onSpeedChangedReceived?.call(spd);
        }
        break;

      case 'SPEED_SYNC':
        if (senderId.isNotEmpty && !permissionsFor(senderId).canSetSpeed) {
          return;
        }
        if ((syncedStreamOwnerId ?? _state!.hostId) != _state!.hostId) return;
        final spd = ((msg['speed'] as num?)?.toDouble() ?? 1.0).clamp(
          0.25,
          4.0,
        );
        _syncEngineState(_state!.copyWith(playbackSpeed: spd));
        onSpeedChangedReceived?.call(spd);
        break;

      case 'SET_BUFFER_WAIT':
        if (senderId.isNotEmpty && senderId != _state!.hostId) return;
        final en = msg['enabled'] as bool? ?? true;
        _bufferWaitEnabled = en;
        _syncEngineState(_state!.copyWith(bufferWaitEnabled: en));
        if (!en) dismissBufferWaitHold();
        break;

      case 'CHAT_CONTEXT':
        final raw = msg['msg'];
        if (raw is Map<String, dynamic>) {
          final enriched = ChatMessage.fromJson(raw);
          final updated = _state!.recentChat
              .map(
                (m) => m.id == enriched.id
                    ? enriched.copyWith(reactions: m.reactions)
                    : m,
              )
              .toList();
          _syncEngineState(_state!.copyWith(recentChat: updated));
        }
        break;

      case 'PEER_READY':
        final uid = msg['user_id']?.toString() ?? senderId;
        if (uid.isNotEmpty) {
          _readyPeerIds.add(uid);
          _checkReadyThreshold();
        }
        break;

      case 'PEER_BUFFERING':
        if (!bufferWaitEnabled) return;
        final targetOwner = msg['stream_owner_id']?.toString() ?? '';
        final myOwner = syncedStreamOwnerId ?? _state!.hostId;
        if (targetOwner.isNotEmpty && targetOwner != myOwner) return;
        final uid = msg['user_id']?.toString() ?? senderId;
        if (uid.isEmpty || uid == currentUserId) return;
        final uname = msg['username']?.toString() ?? 'Member';
        final buffering = msg['is_buffering'] as bool? ?? false;
        if (buffering) {
          _bufferingPeers[uid] = uname;
          if (!_pausedForBufferWait) {
            _pausedForBufferWait = true;
            onBufferWaitHoldChanged?.call(true, bufferingPeerSummary);
          }
          _bufferWaitSafetyTimer?.cancel();
          _bufferWaitSafetyTimer = Timer(const Duration(seconds: 15), () {
            dismissBufferWaitHold();
          });
        } else {
          _bufferingPeers.remove(uid);
          if (_bufferingPeers.isEmpty && _pausedForBufferWait) {
            _bufferWaitSafetyTimer?.cancel();
            _pausedForBufferWait = false;
            onBufferWaitHoldChanged?.call(false, null);
          }
        }
        notifyListeners();
        break;
    }
  }

  void _initEngineHooks() {
    void bindEngine(RoomEngineMode mode, dynamic engine) {
      engine.onRoomStateChanged = (RoomStateData roomState) {
        if (_activeEngine != mode) return;
        _state = roomState;
        _currentRoomId = roomState.roomId;
        _isConnected = true;
        _bufferWaitEnabled = roomState.bufferWaitEnabled;
        notifyListeners();
        onRoomStateReceived?.call(roomState);
      };

      engine.onPlayReceived = (double position, int executeAtMs) {
        if (_activeEngine != mode) return;
        if (_state != null &&
            (syncedStreamOwnerId == null ||
                syncedStreamOwnerId == _state!.hostId)) {
          _state = _state!.copyWith(
            playbackPosition: position,
            isPlaying: true,
            lastUpdated: DateTime.now(),
          );
          notifyListeners();
          onPlayReceived?.call(position, executeAtMs);
        }
      };

      engine.onPauseReceived = (double position) {
        if (_activeEngine != mode) return;
        if (_state != null &&
            (syncedStreamOwnerId == null ||
                syncedStreamOwnerId == _state!.hostId)) {
          _state = _state!.copyWith(
            playbackPosition: position,
            isPlaying: false,
            lastUpdated: DateTime.now(),
          );
          notifyListeners();
          onPauseReceived?.call(position);
        }
      };

      engine.onSeekReceived = (double position, int executeAtMs) {
        if (_activeEngine != mode) return;
        if (_state != null &&
            (syncedStreamOwnerId == null ||
                syncedStreamOwnerId == _state!.hostId)) {
          _state = _state!.copyWith(
            playbackPosition: position,
            lastUpdated: DateTime.now(),
          );
          notifyListeners();
          onSeekReceived?.call(position, executeAtMs);
        }
      };

      engine.onMediaChanged =
          (
            String mediaId,
            String title,
            String streamUrl,
            String episodeId,
            Map<String, String>? headers, {
            String? serverId,
            String? serverName,
            double? position,
          }) {
            if (_activeEngine != mode) return;
            final sessionId =
                '${mediaId}_${DateTime.now().millisecondsSinceEpoch}';
            if (_state != null) {
              _state = _state!.copyWith(
                mediaId: mediaId,
                title: title,
                streamUrl: streamUrl,
                episodeId: episodeId,
                serverId: serverId ?? _state!.serverId,
                serverName: serverName ?? _state!.serverName,
                headers: headers,
                playbackPosition: position ?? 0.0,
                isPlaying: true,
                lastUpdated: DateTime.now(),
                activeInviteSessionId: sessionId,
                inviteConfirmedIds: [_state!.hostId],
              );
              notifyListeners();
            }
            if (syncedStreamOwnerId == null ||
                syncedStreamOwnerId == _state?.hostId) {
              onMediaChangedReceived?.call(
                mediaId,
                title,
                streamUrl,
                serverId: serverId,
                serverName: serverName,
                position: position,
                episodeId: episodeId,
              );
            }
            if (localActiveMediaId != mediaId) {
              final hostPart = _state?.participants
                  .where((p) => p.isHost)
                  .toList();
              onPartyPlayPrompt?.call(
                mediaId,
                title,
                streamUrl,
                episodeId,
                headers,
                serverId: serverId,
                serverName: serverName,
                hostName: hostPart != null && hostPart.isNotEmpty
                    ? hostPart.first.username
                    : 'Host',
                sessionId: sessionId,
              );
            }
          };

      engine.onChatReceived = (ChatMessage chatMsg) {
        if (_activeEngine != mode) return;
        _recordIncomingChat(chatMsg);
      };

      engine.onChatReactionReceived =
          (String messageId, String emoji, String userId) {
            if (_activeEngine != mode) return;
            if (!permissionsFor(userId).canReact) return;
            final updated = _activeEngine == RoomEngineMode.onlineCloud
                ? _online.state
                : _mesh.state;
            if (updated != null) {
              _state = updated;
              notifyListeners();
            }
          };

      engine.onTypingChanged = (String uid, String uname, bool isTyping) {
        if (_activeEngine != mode) return;
        if (!permissionsFor(uid).canChat) return;
        _handleTypingEvent(uid, uname, isTyping);
      };

      engine.onHostTransferred = (String fromId, String toId) {
        if (_activeEngine != mode) return;
        final parts = _state?.participants ?? const [];
        final toMatch = parts.where((p) => p.id == toId).toList();
        final toName = toMatch.isNotEmpty ? toMatch.first.username : 'Member';
        _appendLocalSystemMessage('Host transferred to $toName');
      };

      engine.onMemberStatusChanged = (String uid, String status) {
        if (_activeEngine != mode) return;
        final updated = _activeEngine == RoomEngineMode.onlineCloud
            ? _online.state
            : _mesh.state;
        if (updated != null) {
          _state = updated;
          notifyListeners();
        }
      };

      engine.onCustomPacketReceived = (Map<String, dynamic> packet) {
        if (_activeEngine != mode) return;
        _handleCustomPacket(packet);
      };

      engine.onUserJoined = (Participant participant) {
        if (_activeEngine != mode || _state == null) return;
        final updatedParts = List<Participant>.from(
          _state!.participants.where((p) => p.id != participant.id),
        )..add(participant);
        _state = _state!.copyWith(participants: updatedParts);
        final now = DateTime.now();
        final isSpam =
            _lastJoinNoticePeerId == participant.id &&
            _lastJoinNoticeAt != null &&
            now.difference(_lastJoinNoticeAt!).inSeconds < 12;
        if (!isSpam) {
          _lastJoinNoticePeerId = participant.id;
          _lastJoinNoticeAt = now;
          _appendLocalSystemMessage('${participant.username} joined');
        } else {
          notifyListeners();
        }
      };

      engine.onUserLeft = (String leftId) {
        if (_activeEngine != mode || _state == null) return;
        final leaving = _state!.participants
            .where((p) => p.id == leftId)
            .toList();
        final updatedParts = _state!.participants
            .where((p) => p.id != leftId)
            .toList();
        _state = _state!.copyWith(participants: updatedParts);
        _handleTypingEvent(leftId, '', false);
        _bufferingPeers.remove(leftId);
        if (_bufferingPeers.isEmpty && _pausedForBufferWait) {
          dismissBufferWaitHold();
        }
        if (leaving.isNotEmpty) {
          _appendLocalSystemMessage('${leaving.first.username} left');
        } else {
          notifyListeners();
        }
      };
    }

    bindEngine(RoomEngineMode.onlineCloud, _online);
    bindEngine(RoomEngineMode.localLan, _mesh);
  }

  void setHostIp(String ip) {
    _mesh.setCustomHostIp(ip);
    if (_activeEngine == RoomEngineMode.localLan &&
        _mesh.activeRoomCode != null) {
      _currentRoomId = _mesh.activeRoomCode;
      notifyListeners();
    }
  }

  Future<String?> startParty({
    String? username,
    String? userId,
    String title = "Watch Party",
    bool forceLan = false,
  }) async {
    final uname = username ?? _username ?? LocalStoreService().username;
    final uid = userId ?? _userId ?? LocalStoreService().peerId;
    _username = uname;
    _userId = uid;

    if (forceLan) {
      _activeEngine = RoomEngineMode.localLan;
      final code = await _mesh.hostDirectParty(
        hostUserId: uid,
        hostUsername: uname,
        title: title,
      );
      if (code != null) {
        _currentRoomId = code;
        _state = _mesh.state;
        _isConnected = true;
        syncedStreamOwnerId = uid;
        notifyListeners();
      }
      return code;
    } else {
      _activeEngine = RoomEngineMode.onlineCloud;
      final code = await _online.hostRoom(
        userId: uid,
        username: uname,
        title: title,
      );
      if (code != null) {
        _currentRoomId = code;
        _state = _online.state;
        _isConnected = true;
        syncedStreamOwnerId = uid;
        notifyListeners();
      }
      return code;
    }
  }

  Future<bool> joinParty(
    String code, {
    String? username,
    String? userId,
  }) async {
    final cleanCode = code.trim().toUpperCase();
    if (cleanCode.isEmpty) return false;

    final uname = username ?? _username ?? LocalStoreService().username;
    final uid = userId ?? _userId ?? LocalStoreService().peerId;
    _username = uname;
    _userId = uid;

    final isLan =
        cleanCode.contains('.') ||
        cleanCode.contains(':') ||
        cleanCode.startsWith('LAN-') ||
        (cleanCode.length == 7 &&
            RegExp(r'^[0-9A-Z]{7}$').hasMatch(cleanCode) &&
            P2PMeshService.decodeCodeToIp(cleanCode)?.contains('.') == true);

    if (isLan) {
      _activeEngine = RoomEngineMode.localLan;
      final success = await _mesh.joinParty(
        codeOrAddress: cleanCode,
        userId: uid,
        username: uname,
      );
      if (success) {
        _currentRoomId = cleanCode;
        _isConnected = true;
        _state = _mesh.state;
        syncedStreamOwnerId = _state?.hostId;
        notifyListeners();
        return true;
      }
      return false;
    } else {
      _activeEngine = RoomEngineMode.onlineCloud;
      final success = await _online.joinRoom(
        roomCode: cleanCode,
        userId: uid,
        username: uname,
      );
      if (success) {
        _currentRoomId = cleanCode;
        _isConnected = true;
        _state = _online.state;
        syncedStreamOwnerId = _state?.hostId;
        notifyListeners();
        return true;
      }
      return false;
    }
  }

  Future<void> connect({
    required String roomId,
    required String userId,
    required String username,
  }) async {
    await joinParty(roomId, userId: userId, username: username);
  }

  void renameUser(String newName) {
    final clean = newName.trim();
    if (clean.isEmpty) return;
    _username = clean;
    LocalStoreService().updateUsername(clean);
    final uid = currentUserId;

    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendRename(clean, userId: uid);
    } else {
      _mesh.sendRename(clean, userId: uid);
    }

    if (_state != null) {
      final updatedParts = _state!.participants.map((p) {
        if (p.id == uid) return p.copyWith(username: clean);
        return p;
      }).toList();
      _state = _state!.copyWith(participants: updatedParts);
      notifyListeners();
    }
  }

  void leaveParty() {
    disconnect();
  }

  bool sendPlay(double position) {
    final perms = effectivePlaybackPermissions(isPartySynced: true);
    if (!perms.canPlayPause) return false;
    final owner = syncedStreamOwnerId ?? _state?.hostId ?? '';
    if (_state != null && owner != _state!.hostId) {
      _sendCustom({
        'type': 'SIDE_PLAY',
        'stream_owner_id': owner,
        'position': position,
        'execute_at_ms': DateTime.now().millisecondsSinceEpoch + 120,
      });
      return true;
    }
    if (_state != null) {
      _state = _state!.copyWith(
        playbackPosition: position,
        isPlaying: true,
        lastUpdated: DateTime.now(),
      );
    }
    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendPlay(position);
    } else {
      _mesh.sendPlay(position);
    }
    return true;
  }

  bool sendPause(double position) {
    final perms = effectivePlaybackPermissions(isPartySynced: true);
    if (!perms.canPlayPause) return false;
    final owner = syncedStreamOwnerId ?? _state?.hostId ?? '';
    if (_state != null && owner != _state!.hostId) {
      _sendCustom({
        'type': 'SIDE_PAUSE',
        'stream_owner_id': owner,
        'position': position,
      });
      return true;
    }
    if (_state != null) {
      _state = _state!.copyWith(
        playbackPosition: position,
        isPlaying: false,
        lastUpdated: DateTime.now(),
      );
    }
    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendPause(position);
    } else {
      _mesh.sendPause(position);
    }
    return true;
  }

  bool sendSeek(double position) {
    final perms = effectivePlaybackPermissions(isPartySynced: true);
    if (!perms.canSeek) return false;
    final owner = syncedStreamOwnerId ?? _state?.hostId ?? '';
    if (_state != null && owner != _state!.hostId) {
      _sendCustom({
        'type': 'SIDE_SEEK',
        'stream_owner_id': owner,
        'position': position,
        'execute_at_ms': DateTime.now().millisecondsSinceEpoch + 120,
      });
      return true;
    }
    if (_state != null) {
      _state = _state!.copyWith(
        playbackPosition: position,
        lastUpdated: DateTime.now(),
      );
    }
    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendSeek(position);
    } else {
      _mesh.sendSeek(position);
    }
    return true;
  }

  bool sendPlaybackSpeed(double speed) {
    final perms = effectivePlaybackPermissions(isPartySynced: true);
    if (!perms.canSetSpeed) return false;
    final owner = syncedStreamOwnerId ?? _state?.hostId ?? '';
    if (_state != null && owner != _state!.hostId) {
      _sendCustom({
        'type': 'SIDE_SPEED',
        'stream_owner_id': owner,
        'speed': speed,
      });
      return true;
    }
    if (_state != null) {
      _syncEngineState(_state!.copyWith(playbackSpeed: speed));
    }
    _sendCustom({'type': 'SPEED_SYNC', 'speed': speed});
    return true;
  }

  bool sendChangeMedia(
    String mediaId,
    String title,
    String streamUrl,
    String episodeId, {
    Map<String, String>? headers,
    String? serverId,
    String? serverName,
    double? position,
    bool isSameSeriesEpisode = false,
    bool isSourceSwitchOnly = false,
  }) {
    final perms = effectivePlaybackPermissions(isPartySynced: true);
    if (isSourceSwitchOnly && !perms.canChangeSource) return false;
    if (isSameSeriesEpisode && !perms.canChangeEpisode) return false;
    if (!isSourceSwitchOnly && !isSameSeriesEpisode && !perms.canChangeMedia) {
      return false;
    }

    final sessionId = '${mediaId}_${DateTime.now().millisecondsSinceEpoch}';
    syncedStreamOwnerId = _state?.hostId ?? currentUserId;
    if (_state != null && !isSourceSwitchOnly) {
      _syncEngineState(
        _state!.copyWith(
          activeInviteSessionId: sessionId,
          inviteConfirmedIds: [currentUserId],
        ),
      );
      beginInitialReadyCheck(sessionId);
    }

    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendChangeMedia(
        mediaId,
        title,
        streamUrl,
        episodeId,
        headers: headers,
        serverId: serverId,
        serverName: serverName,
        position: position,
      );
    } else {
      _mesh.sendChangeMedia(
        mediaId,
        title,
        streamUrl,
        episodeId,
        headers: headers,
        serverId: serverId,
        serverName: serverName,
        position: position,
      );
    }
    return true;
  }

  void sendChat(
    String message, {
    String? replyToId,
    String? replyToUsername,
    String? replyToPreview,
    String? stickerId,
    bool isSpoiler = false,
  }) {
    if (stickerId != null && stickerId.isNotEmpty) {
      if (!canSendReaction) return;
    } else if (!canSendChat) {
      return;
    }
    if (message.trim().isEmpty && (stickerId == null || stickerId.isEmpty)) {
      return;
    }
    final uid = currentUserId;
    final uname = _username ?? LocalStoreService().username;
    final posSec = currentPlaybackSecondsProvider?.call();

    final sent = _activeEngine == RoomEngineMode.onlineCloud
        ? _online.sendChat(
            message,
            userId: uid,
            username: uname,
            replyToId: replyToId,
            replyToUsername: replyToUsername,
            replyToPreview: replyToPreview,
            stickerId: stickerId,
            isSpoiler: isSpoiler,
          )
        : _mesh.sendChat(
            message,
            userId: uid,
            username: uname,
            replyToId: replyToId,
            replyToUsername: replyToUsername,
            replyToPreview: replyToPreview,
            stickerId: stickerId,
            isSpoiler: isSpoiler,
          );

    // Enrich with sender video context if currently watching something
    if ((localActiveMediaId != null && localActiveMediaId!.isNotEmpty) &&
        _state != null) {
      final enriched = sent.copyWith(
        senderMediaId: localActiveMediaId,
        senderMediaTitle: localActiveMediaTitle,
        senderPositionSec: posSec,
        senderStreamOwnerId: syncedStreamOwnerId ?? uid,
      );
      final updated = _state!.recentChat
          .map((m) => m.id == sent.id ? enriched : m)
          .toList();
      _syncEngineState(_state!.copyWith(recentChat: updated));
      _sendCustom({'type': 'CHAT_CONTEXT', 'msg': enriched.toJson()});
    }

    if (_currentRoomId != null) {
      _draftByRoom.remove(_currentRoomId);
      _replyDraftByRoom.remove(_currentRoomId);
    }
    sendTyping(false);
    notifyListeners();
  }

  void sendReaction(String messageId, String emoji) {
    if (!canSendReaction) return;
    final uid = currentUserId;
    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendReaction(messageId, emoji, userId: uid);
    } else {
      _mesh.sendReaction(messageId, emoji, userId: uid);
    }
    final next = _activeEngine == RoomEngineMode.onlineCloud
        ? _online.state
        : _mesh.state;
    if (next != null) {
      _state = next;
      notifyListeners();
    }
  }

  void sendTyping(bool isTyping) {
    if (!isInParty || !canSendChat) return;
    final uid = currentUserId;
    final uname = _username ?? LocalStoreService().username;
    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendTyping(userId: uid, username: uname, isTyping: isTyping);
    } else {
      _mesh.sendTyping(userId: uid, username: uname, isTyping: isTyping);
    }
  }

  void updateMyActivityStatus(String status) {
    if (!isInParty) return;
    final uid = currentUserId;
    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendMemberStatus(userId: uid, status: status);
    } else {
      _mesh.sendMemberStatus(userId: uid, status: status);
    }
  }

  void transferHost(String targetUserId) {
    if (!isInParty || !isHost) return;
    final fromId = currentUserId;
    if (targetUserId.isEmpty || targetUserId == fromId) return;
    final toMatch = (_state?.participants ?? const [])
        .where((p) => p.id == targetUserId)
        .toList();
    final toName = toMatch.isNotEmpty ? toMatch.first.username : 'Member';

    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendTransferHost(fromId: fromId, toId: targetUserId);
    } else {
      _mesh.sendTransferHost(fromId: fromId, toId: targetUserId);
    }
    _appendLocalSystemMessage('Host transferred to $toName');
  }

  void requestSync() {}

  void disconnect() {
    for (final t in _typingExpiryTimers.values) {
      t.cancel();
    }
    _typingExpiryTimers.clear();
    _typingUsers.clear();
    _readyCheckGraceTimer?.cancel();
    _bufferWaitSafetyTimer?.cancel();
    _bufferingPeers.clear();
    _waitingOnInitialReadyCheck = false;
    _pausedForBufferWait = false;
    _unreadCount = 0;
    _firstUnreadMessageId = null;
    _latestPopupMessage = null;
    _isChatVisible = false;
    syncedStreamOwnerId = null;
    _online.disconnect();
    _mesh.disconnect();
    _isConnected = false;
    _state = null;
    _currentRoomId = null;
    notifyListeners();
  }

  @override
  void dispose() {
    disconnect();
    super.dispose();
  }
}
