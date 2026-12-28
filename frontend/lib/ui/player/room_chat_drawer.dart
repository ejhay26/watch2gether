import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../constants/theme.dart';
import '../../models/room_models.dart';
import '../../services/room_service.dart';

/// Built-in animated reaction/sticker catalog (zero external API keys; works online & LAN).
class PartyStickerDef {
  final String id;
  final String emoji;
  final String label;
  final Color tint;

  const PartyStickerDef({
    required this.id,
    required this.emoji,
    required this.label,
    required this.tint,
  });
}

const List<PartyStickerDef> kPartyStickers = [
  PartyStickerDef(
    id: 'popcorn',
    emoji: '🍿',
    label: 'Popcorn',
    tint: Color(0xFFF59E0B),
  ),
  PartyStickerDef(
    id: 'heart',
    emoji: '❤️',
    label: 'Love',
    tint: Color(0xFFE11D48),
  ),
  PartyStickerDef(
    id: 'laugh',
    emoji: '😂',
    label: 'LOL',
    tint: Color(0xFFFACC15),
  ),
  PartyStickerDef(
    id: 'mindblown',
    emoji: '🤯',
    label: 'Whoa',
    tint: Color(0xFFC21863),
  ),
  PartyStickerDef(
    id: 'fire',
    emoji: '🔥',
    label: 'Fire',
    tint: Color(0xFFF97316),
  ),
  PartyStickerDef(
    id: 'clap',
    emoji: '👏',
    label: 'Clap',
    tint: Color(0xFF10B981),
  ),
  PartyStickerDef(
    id: 'cry',
    emoji: '😭',
    label: 'Feels',
    tint: Color(0xFF38BDF8),
  ),
  PartyStickerDef(
    id: 'sleepy',
    emoji: '😴',
    label: 'Zzz',
    tint: Color(0xFF8A6A78),
  ),
];

const List<String> kQuickReactionEmojis = ['❤️', '😂', '😮', '👏', '🔥', '🍿'];

Color _avatarColorFor(String seed) {
  const colors = [
    Color(0xFF8B0844),
    Color(0xFFC21863),
    Color(0xFF6B214A),
    Color(0xFFA21CAF),
    Color(0xFFBE123C),
    Color(0xFF701A3C),
    Color(0xFF9D174D),
  ];
  return colors[seed.hashCode.abs() % colors.length];
}

String formatPlaybackTimestamp(double seconds) {
  final total = seconds.round().clamp(0, 864000);
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

double? parsePlaybackTimestamp(String token) {
  final parts = token.split(':').map(int.tryParse).toList();
  if (parts.any((p) => p == null)) return null;
  if (parts.length == 2) {
    return (parts[0]! * 60 + parts[1]!).toDouble();
  }
  if (parts.length == 3) {
    return (parts[0]! * 3600 + parts[1]! * 60 + parts[2]!).toDouble();
  }
  return null;
}

class RoomChatDrawer extends StatefulWidget {
  final RoomService roomService;
  final VoidCallback onClose;
  final VoidCallback? onOpenParty;
  final bool embeddedInSheet;
  final bool startOnParticipants;

  const RoomChatDrawer({
    super.key,
    required this.roomService,
    required this.onClose,
    this.onOpenParty,
    this.embeddedInSheet = false,
    this.startOnParticipants = false,
  });

  @override
  State<RoomChatDrawer> createState() => _RoomChatDrawerState();
}

class _RoomChatDrawerState extends State<RoomChatDrawer> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _unreadDividerKey = GlobalKey();
  final FocusNode _inputFocus = FocusNode();

  late bool _showParticipants;
  bool _showStickerPicker = false;
  bool _markNextAsSpoiler = false;
  Timer? _typingIdleTimer;
  bool _amCurrentlyTyping = false;
  final Set<String> _revealedSpoilers = {};

  @override
  void initState() {
    super.initState();
    _showParticipants = widget.startOnParticipants;
    // Restore persisted draft so closing/reopening chat never loses typed text.
    final savedDraft = widget.roomService.draftText;
    if (savedDraft.isNotEmpty) {
      _textController.text = savedDraft;
      _textController.selection = TextSelection.collapsed(
        offset: savedDraft.length,
      );
    }
    _textController.addListener(_onDraftChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.roomService.setChatVisible(true);
    });
  }

  @override
  void dispose() {
    widget.roomService.setDraft(_textController.text);
    _typingIdleTimer?.cancel();
    if (_amCurrentlyTyping) {
      _amCurrentlyTyping = false;
      widget.roomService.sendTyping(false);
    }
    widget.roomService.setChatVisible(false);
    _textController.removeListener(_onDraftChanged);
    _textController.dispose();
    _scrollController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _onDraftChanged() {
    final text = _textController.text;
    widget.roomService.setDraft(text);
    if (!widget.roomService.isInParty) return;

    if (text.trim().isNotEmpty) {
      if (!_amCurrentlyTyping) {
        _amCurrentlyTyping = true;
        widget.roomService.sendTyping(true);
      }
      _typingIdleTimer?.cancel();
      _typingIdleTimer = Timer(const Duration(milliseconds: 3500), () {
        if (_amCurrentlyTyping) {
          _amCurrentlyTyping = false;
          widget.roomService.sendTyping(false);
        }
      });
    } else if (_amCurrentlyTyping) {
      _typingIdleTimer?.cancel();
      _amCurrentlyTyping = false;
      widget.roomService.sendTyping(false);
    }
  }

  void _sendMessage() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    final reply = widget.roomService.replyDraft;
    widget.roomService.sendChat(
      text,
      replyToId: reply?.messageId,
      replyToUsername: reply?.username,
      replyToPreview: reply?.preview,
      isSpoiler: _markNextAsSpoiler,
    );
    _textController.clear();
    _typingIdleTimer?.cancel();
    _amCurrentlyTyping = false;
    setState(() {
      _markNextAsSpoiler = false;
      _showStickerPicker = false;
    });
    widget.roomService.markAllRead();
    _scrollToBottom();
  }

  void _sendSticker(PartyStickerDef sticker) {
    HapticFeedback.lightImpact();
    final reply = widget.roomService.replyDraft;
    widget.roomService.sendChat(
      sticker.emoji,
      stickerId: sticker.id,
      replyToId: reply?.messageId,
      replyToUsername: reply?.username,
      replyToPreview: reply?.preview,
    );
    setState(() => _showStickerPicker = false);
    widget.roomService.markAllRead();
    _scrollToBottom();
  }

  void _insertCurrentTimestamp() {
    final getSec = widget.roomService.currentPlaybackSecondsProvider;
    final sec = getSec != null
        ? getSec()
        : (widget.roomService.state?.currentPosition ?? 0.0);
    final stamp = formatPlaybackTimestamp(sec);
    final cur = _textController.text;
    final sep = cur.isEmpty || cur.endsWith(' ') ? '' : ' ';
    final next = '$cur$sep$stamp ';
    _textController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _inputFocus.requestFocus();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 240),
          curve: AppMotion.easeOut,
        );
      }
    });
  }

  void _jumpToFirstUnread() {
    final ctx = _unreadDividerKey.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 360),
        curve: AppMotion.easeOut,
        alignment: 0.45,
      );
    } else {
      _scrollToBottom();
    }
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) widget.roomService.markAllRead();
    });
  }

  void _copyRoomCode(String code) {
    Clipboard.setData(ClipboardData(text: code));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Room code $code copied'),
        duration: const Duration(seconds: 2),
        backgroundColor: AppColors.surfaceElevated,
      ),
    );
  }

  Future<void> _confirmTransferHost(Participant target) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.surfaceBorder),
        ),
        title: const Text(
          'Hand Over Host?',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
        content: Text(
          'Pass host sync controls to ${target.username}? You will stay in the party as a member.',
          style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Make Host'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      widget.roomService.transferHost(target.id);
    }
  }

  void _showReactionPicker(BuildContext anchorCtx, ChatMessage msg) {
    HapticFeedback.mediumImpact();
    final box = anchorCtx.findRenderObject() as RenderBox?;
    final origin = box != null
        ? box.localToGlobal(Offset(box.size.width / 2, 0))
        : const Offset(200, 300);

    showDialog<void>(
      context: context,
      barrierColor: Colors.black26,
      builder: (dialogCtx) {
        final mq = MediaQuery.of(dialogCtx).size;
        final left = (origin.dx - 132).clamp(12.0, mq.width - 276.0);
        final top = (origin.dy - 58).clamp(48.0, mq.height - 90.0);
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () => Navigator.of(dialogCtx).pop(),
                behavior: HitTestBehavior.opaque,
              ),
            ),
            Positioned(
              left: left,
              top: top,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.72, end: 1.0),
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutBack,
                builder: (context, scale, child) =>
                    Transform.scale(scale: scale, child: child),
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceElevated.withValues(alpha: 0.96),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: AppColors.accentBright.withValues(alpha: 0.4),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (int i = 0; i < kQuickReactionEmojis.length; i++)
                          _AnimatedPickerEmoji(
                            emoji: kQuickReactionEmojis[i],
                            delayMs: i * 28,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              widget.roomService.sendReaction(
                                msg.id,
                                kQuickReactionEmojis[i],
                              );
                              Navigator.of(dialogCtx).pop();
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final rs = widget.roomService;
    final state = rs.state;
    final chat = state?.recentChat ?? const [];
    final participants = state?.participants ?? const [];
    final roomCode = rs.currentRoomId ?? '';
    final mismatchPeers = rs.versionMismatchPeers;
    final typingNames = rs.typingUsernames;
    final replyDraft = rs.replyDraft;

    final content = SafeArea(
      left: false,
      right: !widget.embeddedInSheet,
      top: !widget.embeddedInSheet,
      bottom: !widget.embeddedInSheet,
      child: Column(
        children: [
          // Header
          if (!widget.embeddedInSheet)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: AppColors.surfaceBorder),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.chat_bubble_rounded,
                    color: AppColors.accentBright,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: rs.isInParty
                        ? InkWell(
                            onTap: () => _copyRoomCode(roomCode),
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 3,
                                horizontal: 4,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    roomCode,
                                    style: const TextStyle(
                                      color: AppColors.accentBright,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.9,
                                    ),
                                  ),
                                  const SizedBox(width: 5),
                                  const Icon(
                                    Icons.copy_rounded,
                                    size: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          )
                        : const Text(
                            'Party Chat',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                  if (rs.isInParty)
                    IconButton(
                      icon: Icon(
                        _showParticipants
                            ? Icons.chat_bubble_rounded
                            : Icons.people_alt_rounded,
                        color: _showParticipants
                            ? AppColors.accentBright
                            : AppColors.textSecondary,
                        size: 20,
                      ),
                      tooltip: _showParticipants ? 'Show Chat' : 'Members',
                      onPressed: () => setState(
                        () => _showParticipants = !_showParticipants,
                      ),
                    ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppColors.textSecondary,
                      size: 20,
                    ),
                    onPressed: widget.onClose,
                    tooltip: 'Close',
                  ),
                ],
              ),
            ),

          // Version mismatch banner
          if (rs.isInParty && mismatchPeers.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.28),
                border: const Border(
                  bottom: BorderSide(color: AppColors.surfaceBorder),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.ratingAmber,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      mismatchPeers.length == 1
                          ? '${mismatchPeers.first.username} is on ${mismatchPeers.first.appVersion ?? "an older version"}. Update both devices for full sync.'
                          : '${mismatchPeers.length} members are on a different app version.',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 11.5,
                        height: 1.25,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Smart Active Stream Context Strip (avoids repeating movie title on every bubble)
          if (rs.isInParty && !_showParticipants)
            _buildSmartStreamContextStrip(rs),

          // Main body
          Expanded(
            child: !rs.isInParty
                ? _buildNoPartyEmpty()
                : (_showParticipants
                      ? _buildParticipantsList(participants)
                      : Stack(
                          children: [
                            _buildChatList(chat),
                            if (rs.unreadCount > 0 &&
                                rs.firstUnreadMessageId != null)
                              Positioned(
                                top: 8,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: GestureDetector(
                                    onTap: _jumpToFirstUnread,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      decoration: BoxDecoration(
                                        color: AppColors.accent,
                                        borderRadius: BorderRadius.circular(18),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(
                                              alpha: 0.45,
                                            ),
                                            blurRadius: 10,
                                          ),
                                        ],
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.arrow_upward_rounded,
                                            color: Colors.white,
                                            size: 13,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            '${rs.unreadCount} new message${rs.unreadCount == 1 ? '' : 's'}',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        )),
          ),

          // Typing indicator strip
          if (rs.isInParty && !_showParticipants && typingNames.isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
              color: AppColors.surface,
              child: Row(
                children: [
                  const _AnimatedTypingDots(),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      typingNames.length == 1
                          ? '${typingNames.first} is typing...'
                          : '${typingNames.take(2).join(', ')} are typing...',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // Animated Sticker Picker Drawer
          if (rs.isInParty && !_showParticipants && _showStickerPicker)
            Container(
              height: 118,
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
              decoration: const BoxDecoration(
                color: AppColors.surfaceElevated,
                border: Border(top: BorderSide(color: AppColors.surfaceBorder)),
              ),
              child: GridView.builder(
                scrollDirection: Axis.horizontal,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 1,
                  mainAxisSpacing: 8,
                  childAspectRatio: 1.05,
                ),
                itemCount: kPartyStickers.length,
                itemBuilder: (context, idx) {
                  final st = kPartyStickers[idx];
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _sendSticker(st),
                    child: Container(
                      decoration: BoxDecoration(
                        color: st.tint.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: st.tint.withValues(alpha: 0.28),
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _AnimatedStickerEmoji(
                            stickerId: st.id,
                            emoji: st.emoji,
                            size: 32,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            st.label,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),

          // Reply preview bar
          if (rs.isInParty && !_showParticipants && replyDraft != null)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
              decoration: const BoxDecoration(
                color: AppColors.surfaceElevated,
                border: Border(top: BorderSide(color: AppColors.surfaceBorder)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 3,
                    height: 28,
                    decoration: BoxDecoration(
                      color: AppColors.accentBright,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Replying to ${replyDraft.username}',
                          style: const TextStyle(
                            color: AppColors.accentBright,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          replyDraft.preview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                    onPressed: () => rs.setReplyDraft(null),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),

          // Message Input Bar (respects atomic canChat / canReact permissions)
          if (rs.isInParty && !_showParticipants)
            Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
              decoration: const BoxDecoration(
                color: AppColors.background,
                border: Border(top: BorderSide(color: AppColors.surfaceBorder)),
              ),
              child: Row(
                children: [
                  if (rs.canSendReaction)
                    IconButton(
                      icon: Icon(
                        Icons.emoji_emotions_outlined,
                        size: 20,
                        color: _showStickerPicker
                            ? AppColors.accentBright
                            : AppColors.textSecondary,
                      ),
                      tooltip: 'Stickers',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(
                        () => _showStickerPicker = !_showStickerPicker,
                      ),
                    ),
                  if (rs.canSendChat)
                    IconButton(
                      icon: const Icon(
                        Icons.schedule_rounded,
                        size: 19,
                        color: AppColors.textSecondary,
                      ),
                      tooltip: 'Insert current timestamp',
                      visualDensity: VisualDensity.compact,
                      onPressed: _insertCurrentTimestamp,
                    ),
                  Expanded(
                    child: rs.canSendChat
                        ? TextField(
                            controller: _textController,
                            focusNode: _inputFocus,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13.5,
                            ),
                            textInputAction: TextInputAction.send,
                            decoration: InputDecoration(
                              hintText: _markNextAsSpoiler
                                  ? 'Spoiler message...'
                                  : 'Message party...',
                              hintStyle: TextStyle(
                                color: _markNextAsSpoiler
                                    ? AppColors.accentBright.withValues(
                                        alpha: 0.75,
                                      )
                                    : AppColors.textMuted,
                                fontSize: 12.5,
                              ),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _markNextAsSpoiler
                                      ? Icons.visibility_off_rounded
                                      : Icons.visibility_outlined,
                                  size: 16,
                                  color: _markNextAsSpoiler
                                      ? AppColors.accentBright
                                      : AppColors.textMuted,
                                ),
                                tooltip: 'Mark as spoiler',
                                onPressed: () => setState(
                                  () =>
                                      _markNextAsSpoiler = !_markNextAsSpoiler,
                                ),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              isDense: true,
                              filled: true,
                              fillColor: AppColors.surface,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: const BorderSide(
                                  color: AppColors.surfaceBorder,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: BorderSide(
                                  color: _markNextAsSpoiler
                                      ? AppColors.accentBright
                                      : AppColors.surfaceBorder,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: const BorderSide(
                                  color: AppColors.accentBright,
                                ),
                              ),
                            ),
                            onSubmitted: (_) => _sendMessage(),
                          )
                        : Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.surface,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: AppColors.surfaceBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.lock_outline_rounded,
                                  size: 14,
                                  color: AppColors.textMuted,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    rs.canSendReaction
                                        ? 'Chat muted by Host (stickers active)'
                                        : 'Chat & reactions muted by Host',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                  if (rs.canSendChat) ...[
                    const SizedBox(width: 6),
                    Material(
                      color: AppColors.accent,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _sendMessage,
                        child: const Padding(
                          padding: EdgeInsets.all(9),
                          child: Icon(
                            Icons.send_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );

    if (widget.embeddedInSheet) return content;

    return GestureDetector(
      onTap: () {},
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        color: AppColors.surface,
        child: content,
      ),
    );
  }

  Widget _buildNoPartyEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.2),
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppColors.accentBright.withValues(alpha: 0.35),
                ),
              ),
              child: const Icon(
                Icons.chat_bubble_outline_rounded,
                color: AppColors.accentBright,
                size: 26,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'No chat here yet',
              style: TextStyle(
                color: Colors.white,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Create or join a Watch Party to chat, react, and stay synced together.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            if (widget.onOpenParty != null) ...[
              const SizedBox(height: 16),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                ),
                icon: const Icon(Icons.group_add_rounded, size: 18),
                label: const Text('Start or Join Party'),
                onPressed: widget.onOpenParty,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSmartStreamContextStrip(RoomService rs) {
    final streams = rs.activeRoomStreams;
    if (streams.isEmpty) return const SizedBox.shrink();
    final myMediaId = rs.localActiveMediaId ?? '';

    if (streams.length == 1 &&
        myMediaId.isNotEmpty &&
        streams.first.stream.mediaId == myMediaId) {
      final s = streams.first;
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.surfaceElevated.withValues(alpha: 0.72),
          border: const Border(
            bottom: BorderSide(color: AppColors.surfaceBorder),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                color: Colors.greenAccent,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Synced together • ${s.stream.title} (${s.watchers.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated.withValues(alpha: 0.72),
        border: const Border(
          bottom: BorderSide(color: AppColors.surfaceBorder),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final entry in streams)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap:
                      entry.stream.isJoinable &&
                          entry.stream.mediaId != myMediaId
                      ? () => rs.requestJoinMemberStream(entry.stream)
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: entry.stream.mediaId == myMediaId
                          ? AppColors.accent.withValues(alpha: 0.4)
                          : Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: entry.stream.mediaId == myMediaId
                            ? AppColors.accentBright
                            : AppColors.surfaceBorder,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          entry.stream.mediaId == myMediaId
                              ? Icons.check_circle_rounded
                              : Icons.play_circle_fill_rounded,
                          size: 13,
                          color: AppColors.accentBright,
                        ),
                        const SizedBox(width: 5),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 145),
                          child: Text(
                            '${entry.stream.title} (${entry.watchers.length})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (entry.stream.isJoinable &&
                            entry.stream.mediaId != myMediaId) ...[
                          const SizedBox(width: 5),
                          const Text(
                            'Join',
                            style: TextStyle(
                              color: AppColors.accentBright,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _openMemberPermissionsSheet(Participant target) {
    final rs = widget.roomService;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final hasOverride =
                rs.state?.memberOverrides.containsKey(target.id) ?? false;
            final perms = rs.permissionsFor(target.id);

            void updatePerm(MemberPermissions next) {
              rs.setMemberPermissionOverride(target.id, next);
              setModalState(() {});
            }

            Widget toggleTile({
              required IconData icon,
              required String title,
              required String subtitle,
              required bool value,
              required ValueChanged<bool> onChanged,
            }) {
              return SwitchListTile.adaptive(
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                secondary: Icon(icon, color: AppColors.accentBright, size: 19),
                title: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  subtitle,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                  ),
                ),
                value: value,
                activeTrackColor: AppColors.accentBright,
                onChanged: onChanged,
              );
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: _avatarColorFor(target.id),
                            child: Text(
                              target.username.isNotEmpty
                                  ? target.username[0].toUpperCase()
                                  : '?',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${target.username} • Permissions',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  hasOverride
                                      ? 'Custom override (${perms.shortSummary})'
                                      : 'Using room default (${perms.shortSummary})',
                                  style: const TextStyle(
                                    color: AppColors.accentBright,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (hasOverride)
                            TextButton(
                              onPressed: () {
                                rs.setMemberPermissionOverride(target.id, null);
                                setModalState(() {});
                              },
                              child: const Text(
                                'Reset',
                                style: TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const Divider(color: AppColors.surfaceBorder, height: 18),
                      toggleTile(
                        icon: Icons.play_arrow_rounded,
                        title: 'Play & Pause',
                        subtitle: 'Pause or resume synced room video',
                        value: perms.canPlayPause,
                        onChanged: (v) =>
                            updatePerm(perms.copyWith(canPlayPause: v)),
                      ),
                      toggleTile(
                        icon: Icons.fast_forward_rounded,
                        title: 'Seek & Skip Intro',
                        subtitle: 'Scrub timeline, ±10s, skip chapters',
                        value: perms.canSeek,
                        onChanged: (v) =>
                            updatePerm(perms.copyWith(canSeek: v)),
                      ),
                      toggleTile(
                        icon: Icons.dns_rounded,
                        title: 'Switch Party Server',
                        subtitle:
                            'Change source for everyone (local fallback stays free)',
                        value: perms.canChangeSource,
                        onChanged: (v) =>
                            updatePerm(perms.copyWith(canChangeSource: v)),
                      ),
                      toggleTile(
                        icon: Icons.skip_next_rounded,
                        title: 'Switch Episode',
                        subtitle: 'Change episodes within the current series',
                        value: perms.canChangeEpisode,
                        onChanged: (v) =>
                            updatePerm(perms.copyWith(canChangeEpisode: v)),
                      ),
                      toggleTile(
                        icon: Icons.movie_creation_outlined,
                        title: 'Pick New Movie / Show',
                        subtitle: 'Broadcast a new title to the party',
                        value: perms.canChangeMedia,
                        onChanged: (v) =>
                            updatePerm(perms.copyWith(canChangeMedia: v)),
                      ),
                      toggleTile(
                        icon: Icons.speed_rounded,
                        title: 'Sync Playback Speed',
                        subtitle: 'Change shared 1.0x / 1.25x / 1.5x speed',
                        value: perms.canSetSpeed,
                        onChanged: (v) =>
                            updatePerm(perms.copyWith(canSetSpeed: v)),
                      ),
                      toggleTile(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: 'Send Chat Messages',
                        subtitle: 'Type messages, replies, and spoilers',
                        value: perms.canChat,
                        onChanged: (v) =>
                            updatePerm(perms.copyWith(canChat: v)),
                      ),
                      toggleTile(
                        icon: Icons.emoji_emotions_outlined,
                        title: 'Stickers & Emoji Reactions',
                        subtitle: 'Silent animated reactions & stickers',
                        value: perms.canReact,
                        onChanged: (v) =>
                            updatePerm(perms.copyWith(canReact: v)),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.accentBright,
                                side: const BorderSide(
                                  color: AppColors.surfaceBorder,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(
                                Icons.workspace_premium_rounded,
                                size: 17,
                              ),
                              label: const Text('Make Host'),
                              onPressed: () {
                                Navigator.of(sheetCtx).pop();
                                _confirmTransferHost(target);
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.redAccent,
                                side: const BorderSide(color: Colors.redAccent),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              icon: const Icon(
                                Icons.person_remove_rounded,
                                size: 17,
                              ),
                              label: const Text('Remove'),
                              onPressed: () {
                                Navigator.of(sheetCtx).pop();
                                rs.kickMember(target.id);
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildParticipantsList(List<Participant> participants) {
    final rs = widget.roomService;
    final myId = rs.currentUserId;
    final iAmHost = rs.isHost;
    final curDefault =
        rs.state?.defaultPermissions ?? MemberPermissions.coWatch;
    final playingMyOwnSideVideo =
        !iAmHost &&
        rs.localActiveMediaId != null &&
        rs.localActiveMediaId!.isNotEmpty &&
        rs.localActiveMediaId != (rs.state?.mediaId ?? '');

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (iAmHost) ...[
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.surfaceBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Default Member Permissions',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final preset in [
                      (label: 'Co-Watch', perms: MemberPermissions.coWatch),
                      (
                        label: 'Play/Pause Only',
                        perms: MemberPermissions.playPauseOnly,
                      ),
                      (
                        label: 'Cinema (View Only)',
                        perms: MemberPermissions.cinemaHostOnly,
                      ),
                      (
                        label: 'Open Control',
                        perms: MemberPermissions.openControl,
                      ),
                    ])
                      GestureDetector(
                        onTap: () => rs.setRoomDefaultPermissions(
                          preset.perms,
                          presetLabel: preset.label,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: curDefault.shortSummary == preset.label
                                ? AppColors.accent
                                : Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: curDefault.shortSummary == preset.label
                                  ? AppColors.accentBright
                                  : AppColors.surfaceBorder,
                            ),
                          ),
                          child: Text(
                            preset.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.surfaceBorder),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.sync_rounded,
                  color: AppColors.accentBright,
                  size: 18,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Buffer-wait sync',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        'Hold & auto-resume if a member buffers',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                ),
                Switch.adaptive(
                  value: rs.bufferWaitEnabled,
                  activeTrackColor: AppColors.accentBright,
                  onChanged: rs.setBufferWaitEnabled,
                ),
              ],
            ),
          ),
        ],
        if (playingMyOwnSideVideo)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.surfaceBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'My Video Watch-Along Access',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final mode in SideStreamControlMode.values)
                      GestureDetector(
                        onTap: () => rs.setMySideStreamMode(mode),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: rs.mySideStreamControlMode == mode
                                ? AppColors.accent
                                : Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: rs.mySideStreamControlMode == mode
                                  ? AppColors.accentBright
                                  : AppColors.surfaceBorder,
                            ),
                          ),
                          child: Text(
                            mode.label,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        for (final p in participants)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceElevated.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.surfaceBorder),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: _avatarColorFor(p.id),
                    child: Text(
                      p.username.isNotEmpty ? p.username[0].toUpperCase() : '?',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                p.id == myId
                                    ? '${p.username} (You)'
                                    : p.username,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppColors.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (p.appVersion != null &&
                                p.appVersion!.isNotEmpty &&
                                p.appVersion != kAppSyncVersion)
                              Padding(
                                padding: const EdgeInsets.only(left: 5),
                                child: Text(
                                  'v${p.appVersion}',
                                  style: const TextStyle(
                                    color: AppColors.ratingAmber,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        Text(
                          (p.activityStatus != null &&
                                  p.activityStatus!.isNotEmpty)
                              ? p.activityStatus!
                              : (p.isHost
                                    ? 'Room Host'
                                    : rs.permissionsFor(p.id).shortSummary),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (p.id != myId &&
                      p.activeStream != null &&
                      p.activeStream!.isJoinable &&
                      p.activeStream!.mediaId != (rs.localActiveMediaId ?? ''))
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onPressed: () =>
                            rs.requestJoinMemberStream(p.activeStream!),
                        child: const Text(
                          'Join',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  if (p.isHost)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.accent.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.accentBright.withValues(alpha: 0.5),
                        ),
                      ),
                      child: const Text(
                        'HOST',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    )
                  else if (iAmHost)
                    IconButton(
                      icon: const Icon(
                        Icons.tune_rounded,
                        color: AppColors.accentBright,
                        size: 18,
                      ),
                      tooltip: 'Member Permissions',
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints(
                        minWidth: 30,
                        minHeight: 30,
                      ),
                      onPressed: () => _openMemberPermissionsSheet(p),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildChatList(List<ChatMessage> chat) {
    if (chat.isEmpty) {
      return const Center(
        child: Text(
          'No messages yet.\nSay hello to the room!',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
      );
    }

    final firstUnreadId = widget.roomService.firstUnreadMessageId;
    final myId = widget.roomService.currentUserId;

    // Reverse list so newest messages anchor at the bottom and flow upward!
    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      itemCount: chat.length,
      itemBuilder: (context, revIdx) {
        final idx = chat.length - 1 - revIdx;
        final msg = chat[idx];
        final prevMsg = idx > 0 ? chat[idx - 1] : null;
        final showHeader =
            msg.isSystem ||
            prevMsg == null ||
            prevMsg.isSystem ||
            prevMsg.userId != msg.userId ||
            msg.timestamp.difference(prevMsg.timestamp).inMinutes >= 3;
        final showUnreadDivider =
            firstUnreadId != null && msg.id == firstUnreadId;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showUnreadDivider)
              Padding(
                key: _unreadDividerKey,
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    const Expanded(
                      child: Divider(
                        color: AppColors.accentBright,
                        thickness: 1,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        'New Message(s)',
                        style: const TextStyle(
                          color: AppColors.accentBright,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const Expanded(
                      child: Divider(
                        color: AppColors.accentBright,
                        thickness: 1,
                      ),
                    ),
                  ],
                ),
              ),
            if (msg.isSystem)
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    msg.message,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              )
            else
              _SwipeToReplyBubble(
                onReply: () {
                  HapticFeedback.selectionClick();
                  widget.roomService.setReplyDraft(
                    RoomReplyDraft(
                      messageId: msg.id,
                      username: msg.username,
                      preview: msg.stickerId != null
                          ? 'Sticker ${msg.message}'
                          : (msg.isSpoiler ? 'Spoiler message' : msg.message),
                    ),
                  );
                  _inputFocus.requestFocus();
                },
                child: Builder(
                  builder: (bubbleCtx) => GestureDetector(
                    onLongPress: () => _showReactionPicker(bubbleCtx, msg),
                    child: TweenAnimationBuilder<double>(
                      key: ValueKey('anim_${msg.id}'),
                      tween: Tween(begin: 0.0, end: 1.0),
                      duration: const Duration(milliseconds: 220),
                      curve: AppMotion.easeOut,
                      builder: (context, t, child) => Opacity(
                        opacity: t,
                        child: Transform.translate(
                          offset: Offset(0, (1.0 - t) * 10.0),
                          child: child,
                        ),
                      ),
                      child: _buildMessageRow(
                        msg,
                        isMine: msg.userId == myId,
                        showHeader: showHeader,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildMessageRow(
    ChatMessage msg, {
    required bool isMine,
    required bool showHeader,
  }) {
    final spoilerHidden = msg.isSpoiler && !_revealedSpoilers.contains(msg.id);
    final sticker = msg.stickerId != null
        ? kPartyStickers.where((s) => s.id == msg.stickerId).firstOrNull
        : null;

    return Padding(
      padding: EdgeInsets.only(top: showHeader ? 10 : 3, bottom: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: isMine
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          if (!isMine) ...[
            if (showHeader)
              CircleAvatar(
                radius: 13,
                backgroundColor: _avatarColorFor(msg.userId),
                child: Text(
                  msg.username.isNotEmpty ? msg.username[0].toUpperCase() : '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              )
            else
              const SizedBox(width: 26),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Column(
              crossAxisAlignment: isMine
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              children: [
                if (showHeader)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Wrap(
                      spacing: 5,
                      runSpacing: 3,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isMine ? 'You' : msg.username,
                          style: const TextStyle(
                            color: AppColors.accentBright,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          msg.formattedLocalTime,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 9.5,
                          ),
                        ),
                        _buildMessageVideoContextBadge(msg, isMine: isMine),
                      ],
                    ),
                  ),
                if (msg.replyToPreview != null &&
                    msg.replyToPreview!.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(bottom: 3),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(8),
                      border: const Border(
                        left: BorderSide(
                          color: AppColors.accentBright,
                          width: 2,
                        ),
                      ),
                    ),
                    child: Text(
                      '${msg.replyToUsername ?? 'Reply'}: ${msg.replyToPreview}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 10.5,
                      ),
                    ),
                  ),
                if (sticker != null)
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: sticker.tint.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: sticker.tint.withValues(alpha: 0.28),
                      ),
                    ),
                    child: _AnimatedStickerEmoji(
                      stickerId: sticker.id,
                      emoji: sticker.emoji,
                      size: 46,
                    ),
                  )
                else
                  GestureDetector(
                    onTap: spoilerHidden
                        ? () => setState(() => _revealedSpoilers.add(msg.id))
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 7.5,
                      ),
                      decoration: BoxDecoration(
                        color: isMine
                            ? AppColors.accent.withValues(alpha: 0.72)
                            : AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isMine
                              ? AppColors.accentBright.withValues(alpha: 0.35)
                              : AppColors.surfaceBorder,
                        ),
                      ),
                      child: spoilerHidden
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  ImageFiltered(
                                    imageFilter: ui.ImageFilter.blur(
                                      sigmaX: 6,
                                      sigmaY: 6,
                                    ),
                                    child: Text(
                                      msg.message,
                                      style: const TextStyle(
                                        color: AppColors.textPrimary,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  const Text(
                                    'Spoiler • Tap',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : _buildRichTimestampText(msg.message),
                    ),
                  ),
                if (msg.reactions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      alignment: isMine
                          ? WrapAlignment.end
                          : WrapAlignment.start,
                      children: msg.reactions.entries.map((entry) {
                        final reactedByMe = entry.value.contains(
                          widget.roomService.currentUserId,
                        );
                        return TweenAnimationBuilder<double>(
                          key: ValueKey(
                            'react_${msg.id}_${entry.key}_${entry.value.length}',
                          ),
                          tween: Tween(begin: 0.65, end: 1.0),
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOutBack,
                          builder: (context, s, child) =>
                              Transform.scale(scale: s, child: child),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              widget.roomService.sendReaction(
                                msg.id,
                                entry.key,
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: reactedByMe
                                    ? AppColors.accent.withValues(alpha: 0.5)
                                    : AppColors.surfaceElevated,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: reactedByMe
                                      ? AppColors.accentBright
                                      : AppColors.surfaceBorder,
                                ),
                              ),
                              child: Text(
                                '${entry.key} ${entry.value.length}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMessageVideoContextBadge(
    ChatMessage msg, {
    required bool isMine,
  }) {
    final senderMediaId = msg.senderMediaId ?? '';
    final senderTitle = (msg.senderMediaTitle ?? '').trim();
    if (senderMediaId.isEmpty || senderTitle.isEmpty) {
      return const SizedBox.shrink();
    }
    final rs = widget.roomService;
    final myMediaId = rs.localActiveMediaId ?? '';
    final myPos = rs.currentPlaybackSecondsProvider?.call();

    // Same video as viewer: hide title clutter; only show subtle timestamp if > 15s apart (unsynced/solo)!
    if (myMediaId.isNotEmpty && myMediaId == senderMediaId) {
      if (!isMine &&
          msg.senderPositionSec != null &&
          myPos != null &&
          (msg.senderPositionSec! - myPos).abs() > 15.0) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.07),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            'at ${formatPlaybackTimestamp(msg.senderPositionSec!)}',
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    }

    // Different video than viewer (or viewer is browsing): show compact tappable [▶ Title] chip!
    final matchingStream = rs.activeRoomStreams
        .where((s) => s.stream.mediaId == senderMediaId)
        .map((s) => s.stream)
        .firstOrNull;

    return GestureDetector(
      onTap: (matchingStream != null && matchingStream.isJoinable)
          ? () => rs.requestJoinMemberStream(matchingStream)
          : null,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 140),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
        decoration: BoxDecoration(
          color: AppColors.accent.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: AppColors.accentBright.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.play_arrow_rounded,
              size: 11,
              color: AppColors.accentBright,
            ),
            const SizedBox(width: 2),
            Flexible(
              child: Text(
                senderTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRichTimestampText(String text) {
    final regex = RegExp(r'\b(?:\d{1,2}:)?\d{1,2}:\d{2}\b');
    final matches = regex.allMatches(text).toList();
    if (matches.isEmpty) {
      return Text(
        text,
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 13,
          height: 1.32,
        ),
      );
    }

    final spans = <InlineSpan>[];
    int cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      final token = m.group(0)!;
      final sec = parsePlaybackTimestamp(token);
      if (sec != null) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                widget.roomService.requestJumpToTimestamp(sec);
              },
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.accentBright.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  token,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [ui.FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
        );
      } else {
        spans.add(TextSpan(text: token));
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }
    return Text.rich(
      TextSpan(
        style: const TextStyle(
          color: AppColors.textPrimary,
          fontSize: 13,
          height: 1.32,
        ),
        children: spans,
      ),
    );
  }
}

class _SwipeToReplyBubble extends StatefulWidget {
  final Widget child;
  final VoidCallback onReply;

  const _SwipeToReplyBubble({required this.child, required this.onReply});

  @override
  State<_SwipeToReplyBubble> createState() => _SwipeToReplyBubbleState();
}

class _SwipeToReplyBubbleState extends State<_SwipeToReplyBubble> {
  double _dragDx = 0.0;
  bool _triggered = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragUpdate: (d) {
        if (d.delta.dx > 0 || _dragDx > 0) {
          setState(() {
            _dragDx = (_dragDx + d.delta.dx).clamp(0.0, 62.0);
            if (_dragDx >= 46.0 && !_triggered) {
              _triggered = true;
              HapticFeedback.lightImpact();
            }
          });
        }
      },
      onHorizontalDragEnd: (_) {
        if (_triggered) widget.onReply();
        setState(() {
          _dragDx = 0.0;
          _triggered = false;
        });
      },
      onHorizontalDragCancel: () => setState(() {
        _dragDx = 0.0;
        _triggered = false;
      }),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dragDx > 6)
            Opacity(
              opacity: (_dragDx / 46.0).clamp(0.0, 1.0),
              child: const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(
                  Icons.reply_rounded,
                  color: AppColors.accentBright,
                  size: 18,
                ),
              ),
            ),
          AnimatedContainer(
            duration: _dragDx == 0
                ? const Duration(milliseconds: 220)
                : Duration.zero,
            curve: Curves.easeOutBack,
            transform: Matrix4.translationValues(_dragDx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _AnimatedTypingDots extends StatefulWidget {
  const _AnimatedTypingDots();

  @override
  State<_AnimatedTypingDots> createState() => _AnimatedTypingDotsState();
}

class _AnimatedTypingDotsState extends State<_AnimatedTypingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final phase = (_ctrl.value + i * 0.22) % 1.0;
            final lift = math.sin(phase * math.pi * 2) * 2.5;
            return Transform.translate(
              offset: Offset(0, -lift.clamp(0.0, 2.5)),
              child: Container(
                width: 5,
                height: 5,
                margin: const EdgeInsets.only(right: 3),
                decoration: BoxDecoration(
                  color: AppColors.accentBright.withValues(
                    alpha: 0.45 + 0.55 * (lift / 2.5).clamp(0.0, 1.0),
                  ),
                  shape: BoxShape.circle,
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

class _AnimatedPickerEmoji extends StatefulWidget {
  final String emoji;
  final int delayMs;
  final VoidCallback onTap;

  const _AnimatedPickerEmoji({
    required this.emoji,
    required this.delayMs,
    required this.onTap,
  });

  @override
  State<_AnimatedPickerEmoji> createState() => _AnimatedPickerEmojiState();
}

class _AnimatedPickerEmojiState extends State<_AnimatedPickerEmoji> {
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _shown ? 1.0 : 0.2,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutBack,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Text(widget.emoji, style: const TextStyle(fontSize: 22)),
        ),
      ),
    );
  }
}

class _AnimatedStickerEmoji extends StatefulWidget {
  final String stickerId;
  final String emoji;
  final double size;

  const _AnimatedStickerEmoji({
    required this.stickerId,
    required this.emoji,
    required this.size,
  });

  @override
  State<_AnimatedStickerEmoji> createState() => _AnimatedStickerEmojiState();
}

class _AnimatedStickerEmojiState extends State<_AnimatedStickerEmoji>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final v = Curves.easeInOut.transform(_ctrl.value);
        switch (widget.stickerId) {
          case 'heart':
            final s = 0.92 + 0.16 * v;
            return Transform.scale(scale: s, child: child);
          case 'laugh':
          case 'mindblown':
            final angle = (v - 0.5) * 0.22;
            return Transform.rotate(angle: angle, child: child);
          case 'fire':
          case 'clap':
            final dy = -4.0 * v;
            return Transform.translate(offset: Offset(0, dy), child: child);
          default:
            final s = 0.95 + 0.10 * v;
            return Transform.scale(scale: s, child: child);
        }
      },
      child: Text(widget.emoji, style: TextStyle(fontSize: widget.size)),
    );
  }
}
