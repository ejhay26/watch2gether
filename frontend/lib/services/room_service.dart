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

  // Draft, unread bookmark, popup, and typing state (persists even when chat closes!)
  final Map<String, String> _draftByRoom = {};
  final Map<String, RoomReplyDraft?> _replyDraftByRoom = {};
  final Map<String, String> _typingUsers = {};
  final Map<String, Timer> _typingExpiryTimers = {};
  bool _isChatVisible = false;
  int _unreadCount = 0;
  String? _firstUnreadMessageId;
  ChatMessage? _latestPopupMessage;
  bool _bufferWaitEnabled = false;
  DateTime? _lastJoinNoticeAt;
  String? _lastJoinNoticePeerId;

  // Playback sync event callbacks consumed by PlayerScreen
  ValueChanged<RoomStateData>? onRoomStateReceived;
  Function(double position, int executeAtMs)? onPlayReceived;
  Function(double position)? onPauseReceived;
  Function(double position, int executeAtMs)? onSeekReceived;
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
  })?
  onPartyPlayPrompt;
  ValueChanged<double>? onJumpToTimestampRequested;
  double Function()? currentPlaybackSecondsProvider;
  String? localActiveMediaId;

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
  bool get bufferWaitEnabled => _bufferWaitEnabled;
  List<String> get typingUsernames => List.unmodifiable(_typingUsers.values);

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
      // Keep firstUnreadMessageId visible until the user taps it or sends/scrolls past.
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

  void setBufferWaitEnabled(bool enabled) {
    _bufferWaitEnabled = enabled;
    if (_state != null) {
      _state = _state!.copyWith(bufferWaitEnabled: enabled);
    }
    notifyListeners();
  }

  void requestJumpToTimestamp(double seconds) {
    onJumpToTimestampRequested?.call(seconds);
  }

  RoomService() {
    _initEngineHooks();
  }

  void _recordIncomingChat(ChatMessage chatMsg) {
    if (_state == null) return;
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

  void _initEngineHooks() {
    void bindEngine(RoomEngineMode mode, dynamic engine) {
      engine.onRoomStateChanged = (RoomStateData roomState) {
        if (_activeEngine != mode) return;
        _state = roomState;
        _currentRoomId = roomState.roomId;
        _isConnected = true;
        notifyListeners();
        onRoomStateReceived?.call(roomState);
      };

      engine.onPlayReceived = (double position, int executeAtMs) {
        if (_activeEngine != mode) return;
        if (_state != null) {
          _state = _state!.copyWith(
            playbackPosition: position,
            isPlaying: true,
            lastUpdated: DateTime.now(),
          );
          notifyListeners();
        }
        onPlayReceived?.call(position, executeAtMs);
      };

      engine.onPauseReceived = (double position) {
        if (_activeEngine != mode) return;
        if (_state != null) {
          _state = _state!.copyWith(
            playbackPosition: position,
            isPlaying: false,
            lastUpdated: DateTime.now(),
          );
          notifyListeners();
        }
        onPauseReceived?.call(position);
      };

      engine.onSeekReceived = (double position, int executeAtMs) {
        if (_activeEngine != mode) return;
        if (_state != null) {
          _state = _state!.copyWith(
            playbackPosition: position,
            lastUpdated: DateTime.now(),
          );
          notifyListeners();
        }
        onSeekReceived?.call(position, executeAtMs);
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
              );
              notifyListeners();
            }
            onMediaChangedReceived?.call(
              mediaId,
              title,
              streamUrl,
              serverId: serverId,
              serverName: serverName,
              position: position,
              episodeId: episodeId,
            );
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

  void sendPlay(double position) {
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
  }

  void sendPause(double position) {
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
  }

  void sendSeek(double position) {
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
  }

  void sendChangeMedia(
    String mediaId,
    String title,
    String streamUrl,
    String episodeId, {
    Map<String, String>? headers,
    String? serverId,
    String? serverName,
    double? position,
  }) {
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
  }

  void sendChat(
    String message, {
    String? replyToId,
    String? replyToUsername,
    String? replyToPreview,
    String? stickerId,
    bool isSpoiler = false,
  }) {
    if (message.trim().isEmpty && (stickerId == null || stickerId.isEmpty)) {
      return;
    }
    final uid = currentUserId;
    final uname = _username ?? LocalStoreService().username;

    if (_activeEngine == RoomEngineMode.onlineCloud) {
      _online.sendChat(
        message,
        userId: uid,
        username: uname,
        replyToId: replyToId,
        replyToUsername: replyToUsername,
        replyToPreview: replyToPreview,
        stickerId: stickerId,
        isSpoiler: isSpoiler,
      );
    } else {
      _mesh.sendChat(
        message,
        userId: uid,
        username: uname,
        replyToId: replyToId,
        replyToUsername: replyToUsername,
        replyToPreview: replyToPreview,
        stickerId: stickerId,
        isSpoiler: isSpoiler,
      );
    }

    if (_currentRoomId != null) {
      _draftByRoom.remove(_currentRoomId);
      _replyDraftByRoom.remove(_currentRoomId);
    }
    sendTyping(false);
    notifyListeners();
  }

  void sendReaction(String messageId, String emoji) {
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
    if (!isInParty) return;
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
    _unreadCount = 0;
    _firstUnreadMessageId = null;
    _latestPopupMessage = null;
    _isChatVisible = false;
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
