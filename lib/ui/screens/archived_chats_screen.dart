import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/chat.dart';
import '../../providers/chat_provider.dart';
import '../theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/badges.dart';
import '../widgets/swipeable_chat_tile.dart';
import '../widgets/telegram_chat_route.dart';
import '../widgets/telegram_typing_indicator.dart';
import 'chat_screen.dart';

class ArchivedChatsScreen extends StatefulWidget {
  const ArchivedChatsScreen({super.key});

  @override
  State<ArchivedChatsScreen> createState() => _ArchivedChatsScreenState();
}

class _ArchivedChatsScreenState extends State<ArchivedChatsScreen> {
  int? _openSwipeChatId;

  String _formatTime(String raw) {
    if (raw.isEmpty) return '';
    try {
      final dt = DateTime.parse(raw).toLocal();
      final now = DateTime.now();
      if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
        return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      }
      return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}';
    } catch (_) {
      return raw.length <= 5 ? raw : '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final chatProvider = context.watch<ChatProvider>();
    final archived = chatProvider.archivedChats;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Архив чатов',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
      ),
      body: archived.isEmpty
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.archive_outlined, color: Color(0xFF48484A), size: 54),
                  SizedBox(height: 12),
                  Text(
                    'Архив пуст',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      color: Color(0xFF8E8E93),
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            )
          : ListView.builder(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              padding: const EdgeInsets.only(bottom: 32, top: 4),
              itemCount: archived.length,
              itemBuilder: (context, index) {
                final chat = archived[index];
                return _buildArchivedItem(context, chat, chatProvider);
              },
            ),
    );
  }

  Widget _buildArchivedItem(
    BuildContext context,
    Chat chat,
    ChatProvider chatProvider,
  ) {
    final isSaved = chat.isSaved;
    final isChannel = chat.isChannel;
    final isGroup = chat.isGroup;
    final isBot = chat.isBot;
    final isVerified = !isGroup && chat.isVerified;
    final isPremium = !isGroup && !isBot && chat.isPremium;
    final isTyping = chatProvider.isUserTyping(chat.id);
    final isOnline = !isGroup &&
        !isChannel &&
        !isBot &&
        (chatProvider.isUserOnline(chat.participantId ?? chat.id) || chat.isOnline);
    final isMuted = chatProvider.isChatMuted(chat.id);

    String timeStr = _formatTime(chat.lastMessageTime);
    if (timeStr.isEmpty && chat.lastMessageDate.isNotEmpty) {
      timeStr = _formatTime(chat.lastMessageDate);
    }

    return SwipeableChatTile(
      key: ValueKey('archived_chat_${chat.id}'),
      chatId: chat.id,
      isOpen: _openSwipeChatId == chat.id,
      isMuted: isMuted,
      isArchived: true,
      canDelete: !chat.isPortalService,
      onOpenChanged: (open) {
        setState(() {
          if (open) {
            _openSwipeChatId = chat.id;
          } else if (_openSwipeChatId == chat.id) {
            _openSwipeChatId = null;
          }
        });
      },
      onTap: () {
        chatProvider.preloadChat(
          chat.id,
          participantId: (chat.isChannel || chat.isGroup) ? null : chat.participantId,
          isChannel: chat.isChannel,
        );
        Navigator.push(
          context,
          TelegramChatRoute(builder: (_) => ChatScreen(chat: chat)),
        );
      },
      onLongPress: () {},
      onToggleMute: () {
        chatProvider.setChatMuted(chat.id, !isMuted);
      },
      onArchive: () {
        chatProvider.setChatArchived(chat.id, false);
        HapticFeedback.selectionClick();
      },
      onDelete: chat.isPortalService
          ? null
          : () {
              chatProvider.deleteChat(chat.id);
            },
      child: Container(
        color: Colors.black,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AvatarWidget(
                    avatarUrl: chat.avatar,
                    title: chat.title,
                    size: 52,
                    isOnline: isOnline,
                    isSaved: isSaved,
                    isChannel: isChannel,
                    isGroup: isGroup,
                    isBot: isBot,
                    userId: (!isChannel && !isGroup && !isBot && !isSaved)
                        ? (chat.participantId ?? chat.id)
                        : null,
                    verification: chat.effectiveVerification,
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (!isChannel && !isGroup && isVerified) ...[
                              VerificationBadge(verification: chat.effectiveVerification, size: 18.5),
                              const SizedBox(width: 5),
                            ],
                            Flexible(
                              child: Text(
                                chat.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 16,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                            if (isChannel && isVerified) ...[
                              const SizedBox(width: 5),
                              VerificationBadge(verification: chat.effectiveVerification, size: 18.5),
                            ],
                            if (!isChannel && !isGroup && isPremium) ...[
                              const SizedBox(width: 5),
                              const PremiumBadge(size: 18.5),
                            ],
                            if (isMuted) ...[
                              const SizedBox(width: 5),
                              const Icon(
                                Icons.volume_off_rounded,
                                color: Color(0xFF8E8E93),
                                size: 14,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                        isTyping
                            ? const TelegramTypingIndicator(
                                fontSize: 13.5,
                                dotSize: 4.5,
                                color: Color(0xFF2A85FF),
                              )
                            : Text(
                                chat.lastMessageText.isNotEmpty
                                    ? chat.displayLastMessage
                                    : (isSaved ? '😜' : 'Нет сообщений'),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontText,
                                  color: Color(0xFF8E8E93),
                                  fontSize: 14,
                                  height: 1.25,
                                ),
                              ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (timeStr.isNotEmpty)
                        Text(
                          timeStr,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontText,
                            color: Color(0xFF8E8E93),
                            fontSize: 13,
                          ),
                        ),
                      const SizedBox(height: 6),
                      if (chat.unreadCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: isMuted ? const Color(0xFF3A3A3C) : const Color(0xFF2A85FF),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${chat.unreadCount}',
                            style: const TextStyle(
                              fontFamily: AppTheme.fontText,
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(left: 81, right: 16),
              child: Divider(color: Color(0x18FFFFFF), height: 0.5, thickness: 0.5),
            ),
          ],
        ),
      ),
    );
  }
}

