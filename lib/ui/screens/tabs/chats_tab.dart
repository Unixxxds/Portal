import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import '../../../models/chat.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/chat_provider.dart';
import '../../../services/api_service.dart';
import '../../../services/story_cache_service.dart';
import '../../../core/user_activity_helper.dart';
import '../../theme.dart';
import '../../widgets/avatar_widget.dart';
import '../../widgets/badges.dart';
import '../../widgets/global_voice_top_banner.dart';
import '../../widgets/swipeable_chat_tile.dart';
import '../../widgets/telegram_chat_route.dart';
import '../../widgets/telegram_typing_indicator.dart';
import '../archived_chats_screen.dart';
import '../chat_screen.dart';
import '../chat_search_screen.dart';
import '../create_channel_screen.dart';
import '../create_group_screen.dart';
import '../story_composer_screen.dart';
import '../story_viewer_screen.dart';
import '../../widgets/group_join_dialog.dart';

class ChatsTab extends StatefulWidget {
  final VoidCallback onOpenProfile;

  const ChatsTab({super.key, required this.onOpenProfile});

  @override
  State<ChatsTab> createState() => _ChatsTabState();
}

class _ChatsTabState extends State<ChatsTab> with TickerProviderStateMixin {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  String _searchQuery = '';
  Timer? _debounceTimer;
  bool _isSearching = false;
  final List<Map<String, dynamic>> _remoteResults = [];

  int? _openSwipeChatId;
  bool _archivePulse = false;

  // Floating Undo Toast state (1:1 with HTML prototype)
  late final AnimationController _toastAnimController;
  late final AnimationController _toastProgressController;
  Timer? _toastTimer;
  String _toastText = '';
  IconData _toastIcon = Icons.archive_rounded;
  Color _toastIconColor = Colors.white;
  VoidCallback? _toastUndoCallback;

  late final AnimationController _shimmerController;
  late final Animation<double> _shimmerAnimation;

  // 1:1 Telegram Stories Spring Physics State
  static const double _headerH = 52.0;
  static const double _trayH = 98.0;
  static const double _avatarFull = 64.0;
  static const double _avatarCollapsed = 27.0;
  static const double _collapsedScale = _avatarCollapsed / _avatarFull;
  static const double _headerGap = 7.0;
  static const double _expandedStoryY = _headerH + 40.0;
  static const double _expandedHalfSpread = 49.0;
  static const double _openThreshold = 62.0;
  static const double _closeThreshold = 42.0;

  double _storyP = 0.0;
  double _storyV = 0.0;
  double _peekPull = 0.0;
  double _peekTarget = 0.0;
  double _peekVel = 0.0;
  double _overscroll = 0.0;
  double _overscrollTarget = 0.0;
  double _overscrollVel = 0.0;
  double _pullAccum = 0.0;
  double _pushAccum = 0.0;
  bool _isDraggingStories = false;
  Ticker? _storyTicker;
  Duration _lastStoryTick = Duration.zero;
  final ValueNotifier<int> _storyTickNotifier = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _shimmerAnimation = Tween<double>(begin: 0.25, end: 0.85).animate(
      CurvedAnimation(parent: _shimmerController, curve: Curves.easeInOut),
    );
    _storyTicker = createTicker(_onStoryTick);
    _toastAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _toastProgressController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4500),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadMyStories());
  }

  double _rubberBand(double dist, double dim, [double coeff = 0.55]) {
    if (dist <= 0) return 0.0;
    return (1.0 - 1.0 / ((dist * coeff) / dim + 1.0)) * dim;
  }

  void _ensureStoryTicker() {
    if (_storyTicker != null && !_storyTicker!.isActive) {
      _lastStoryTick = Duration.zero;
      _storyTicker!.start();
    }
  }

  void _setStoriesExpanded(bool next, {double initialVel = 0.0}) {
    if (_isStoriesExpanded != next) {
      _isStoriesExpanded = next;
    }
    if (initialVel != 0.0) {
      _storyV = initialVel;
    }
    if (next) {
      _peekTarget = 0.0;
    } else {
      _overscrollTarget = 0.0;
    }
    _ensureStoryTicker();
  }

  void _toggleStoriesExpanded() {
    HapticFeedback.selectionClick();
    _setStoriesExpanded(!_isStoriesExpanded);
  }

  void _onStoryTick(Duration elapsed) {
    final dtRaw = _lastStoryTick == Duration.zero
        ? 0.016
        : (elapsed - _lastStoryTick).inMicroseconds / 1e6;
    _lastStoryTick = elapsed;
    final dt = dtRaw.clamp(0.001, 0.032);
    const substeps = 4;
    final subDt = dt / substeps;

    final targetP = _isStoriesExpanded ? 1.0 : 0.0;
    const openStiff = 310.0, openDamp = 23.5;
    const closeStiff = 400.0, closeDamp = 30.0;

    for (int i = 0; i < substeps; i++) {
      final k = _isStoriesExpanded ? openStiff : closeStiff;
      final c = _isStoriesExpanded ? openDamp : closeDamp;
      final fP = -k * (_storyP - targetP) - c * _storyV;
      _storyV += fP * subDt;
      _storyP += _storyV * subDt;

      final peekK = _isDraggingStories ? 700.0 : 420.0;
      final peekC = _isDraggingStories ? 46.0 : 32.0;
      final fPeek = -peekK * (_peekPull - _peekTarget) - peekC * _peekVel;
      _peekVel += fPeek * subDt;
      _peekPull += _peekVel * subDt;

      final overK = _isDraggingStories ? 650.0 : 380.0;
      final overC = _isDraggingStories ? 45.0 : 30.0;
      final fOver = -overK * (_overscroll - _overscrollTarget) - overC * _overscrollVel;
      _overscrollVel += fOver * subDt;
      _overscroll += _overscrollVel * subDt;
    }

    final settledP = !_isDraggingStories &&
        (_storyP - targetP).abs() < 0.0005 &&
        _storyV.abs() < 0.001;
    final settledPeek = !_isDraggingStories &&
        _peekPull.abs() < 0.05 &&
        _peekVel.abs() < 0.05;
    final settledOver = !_isDraggingStories &&
        _overscroll.abs() < 0.05 &&
        _overscrollVel.abs() < 0.05;

    if (settledP) {
      _storyP = targetP;
      _storyV = 0.0;
    }
    if (settledPeek) {
      _peekPull = 0.0;
      _peekVel = 0.0;
    }
    if (settledOver) {
      _overscroll = 0.0;
      _overscrollVel = 0.0;
    }

    _storyTickNotifier.value++;

    if (settledP && settledPeek && settledOver && !_isDraggingStories) {
      _storyTicker?.stop();
    }
  }

  List<Map<String, dynamic>> _myStories = [];
  bool _isStoriesExpanded = false;

  Future<void> _loadMyStories() async {
    final uid = context.read<AuthProvider>().currentUser?.id ?? 0;
    if (uid <= 0) return;
    final list = await StoryCacheService.instance.ensureLoaded(uid, force: true);
    if (!mounted) return;
    setState(() => _myStories = list);
  }

  Future<void> _openMyStories() async {
    if (_myStories.isEmpty) {
      await _handleStoryTap(context);
      return;
    }
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    HapticFeedback.lightImpact();
    await Navigator.of(context, rootNavigator: true).push(
      TelegramStoryRoute(
        builder: (_) => StoryViewerScreen(
          stories: _myStories,
          userName: user.displayName,
          userAvatar: user.avatar,
          verification: user.effectiveVerification,
        ),
      ),
    );
    if (mounted) _loadMyStories();
  }

  final GlobalKey _storyBtnKey = GlobalKey();
  OverlayEntry? _premiumTipEntry;

  @override
  void dispose() {
    _toastTimer?.cancel();
    _toastAnimController.dispose();
    _toastProgressController.dispose();
    _storyTicker?.dispose();
    _storyTickNotifier.dispose();
    _premiumTipEntry?.remove();
    _premiumTipEntry = null;
    _shimmerController.dispose();
    _debounceTimer?.cancel();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  Future<void> _handleSelectSearchResult(
    BuildContext context,
    Map<String, dynamic> item,
    ChatProvider chatProvider,
    int currentUserId,
  ) async {
    final isChannel = item['is_channel'] == 1 ||
        item['is_channel'] == true ||
        item['type'] == 'channel' ||
        (item['title'] != null &&
            (item['title'].toString().toLowerCase().contains('канал')));

    if (isChannel) {
      final chatId = item['chat_id'] is int
          ? item['chat_id'] as int
          : (item['id'] is int ? item['id'] as int : int.tryParse(item['id']?.toString() ?? '') ?? 0);
      final title = (item['title'] ?? item['name'] ?? item['first_name'] ?? 'Канал').toString();
      final avatar = (item['avatar'] ?? item['avatar_url'] ?? '').toString();
      final username = item['username']?.toString();
      final subCount = item['subscribers_count'] is int
          ? item['subscribers_count'] as int
          : int.tryParse(item['subscribers_count']?.toString() ?? '') ?? 0;
      final isSubscribed = item['is_subscribed'] == 1 || item['is_subscribed'] == true;

      Chat? existingChat;
      for (final c in chatProvider.chats) {
        if (c.isChannel && c.id == chatId) {
          existingChat = c;
          break;
        }
        if (c.isChannel && username != null && c.username != null && c.username!.toLowerCase() == username.toLowerCase()) {
          existingChat = c;
          break;
        }
      }

      Chat channelChat;
      if (existingChat != null) {
        channelChat = existingChat.copyWith(
          title: (title.isNotEmpty && title != 'Канал') ? title : existingChat.title,
          avatar: avatar.isNotEmpty ? avatar : existingChat.avatar,
          username: (username != null && username.isNotEmpty) ? username : existingChat.username,
          isChannel: true,
          subscribersCount: subCount > 0 ? subCount : existingChat.subscribersCount,
          isSubscribed: isSubscribed || existingChat.isSubscribed,
        );
      } else {
        channelChat = Chat(
          id: chatId,
          title: title,
          type: 'channel',
          avatar: avatar,
          isChannel: true,
          username: username,
          subscribersCount: subCount,
          isSubscribed: isSubscribed,
        );
      }

      await chatProvider.addOrUpdateChat(channelChat);
      if (context.mounted) {
        Navigator.push(
          context,
          TelegramChatRoute(builder: (context) => ChatScreen(chat: channelChat)),
        );
      }
      return;
    }

    final isGroup = item['is_group'] == 1 ||
        item['is_group'] == true ||
        item['type'] == 'group';

    if (isGroup) {
      final chatId = item['chat_id'] is int
          ? item['chat_id'] as int
          : (item['id'] is int ? item['id'] as int : int.tryParse(item['id']?.toString() ?? '') ?? 0);
      final title = (item['title'] ?? item['name'] ?? item['first_name'] ?? 'Группа').toString();
      final avatar = (item['avatar'] ?? item['avatar_url'] ?? '').toString();
      final username = item['username']?.toString();
      final inviteCode = item['invite_code']?.toString() ?? username ?? '';
      final membersCount = item['members_count'] is int
          ? item['members_count'] as int
          : (int.tryParse(item['members_count']?.toString() ?? '') ?? 1);
      final isSubscribed = item['is_subscribed'] == 1 || item['is_subscribed'] == true;

      Chat? existingChat = chatProvider.chats.where((c) => c.isGroup && c.id == chatId).firstOrNull;

      if (isSubscribed || existingChat != null) {
        existingChat ??= Chat(
          id: chatId,
          title: title,
          type: 'group',
          avatar: avatar,
          username: username,
          inviteCode: inviteCode,
          membersCount: membersCount,
          subscribersCount: membersCount,
          isGroupChat: true,
          isSubscribed: true,
        );
        await chatProvider.addOrUpdateChat(existingChat);
        if (context.mounted) {
          Navigator.push(
            context,
            TelegramChatRoute(builder: (context) => ChatScreen(chat: existingChat!)),
          );
        }
      } else {
        GroupJoinDialog.show(
          context,
          groupData: item,
          inviteCode: inviteCode,
        );
      }
      return;
    }

    // Личный аккаунт (пользователь)
    final targetUserId = item['id'] is int
        ? item['id'] as int
        : int.tryParse(item['id']?.toString() ?? '') ?? 0;
    final username = item['username']?.toString();
    final fName = item['first_name']?.toString() ?? '';
    final lName = item['last_name']?.toString() ?? '';
    final fullName = '$fName $lName'.trim();
    final displayName = fullName.isNotEmpty ? fullName : (username != null && username.isNotEmpty ? username : 'Пользователь');
    final avatar = (item['avatar'] ?? '').toString();
    final isOnline = item['is_online'] == 1 || item['is_online'] == true;
    final lastSeen = item['last_seen']?.toString();

    // 0. Защита от дубликата самого себя: клик на самого себя открывает «Избранное»
    if (currentUserId > 0 && targetUserId == currentUserId) {
      Chat? savedChat = chatProvider.chats.where((c) => c.isSaved).firstOrNull;
      savedChat ??= Chat(
        id: currentUserId,
        title: 'Избранное',
        type: 'saved',
        avatar: '',
        participantId: currentUserId,
      );
      if (context.mounted) {
        context.read<ChatProvider>().preloadChat(
          savedChat.id,
          participantId: savedChat.participantId,
        );
        Navigator.push(
          context,
          TelegramChatRoute(builder: (context) => ChatScreen(chat: savedChat!)),
        );
      }
      return;
    }

    final isBot = item['is_bot'] == 1 ||
        item['is_bot'] == true ||
        item['type'] == 'bot' ||
        (username?.toLowerCase() == 'botfather');

    // 1. Ищем существующий диалог
    Chat? existing;
    for (final c in chatProvider.chats) {
      if (c.isChannel) continue;
      if (c.participantId == targetUserId) {
        existing = c;
        break;
      }
      if (username != null && username.isNotEmpty && c.username != null && c.username!.toLowerCase() == username.toLowerCase()) {
        existing = c;
        break;
      }
    }

    if (existing != null) {
      if (isBot && !existing.isBot) {
        existing = existing.copyWith(
          isBot: true,
          description: item['description']?.toString(),
        );
      }
      if (context.mounted) {
        context.read<ChatProvider>().preloadChat(
          existing.id,
          participantId: existing.isChannel ? null : existing.participantId,
          isChannel: existing.isChannel,
        );
        Navigator.push(
          context,
          TelegramChatRoute(builder: (context) => ChatScreen(chat: existing!)),
        );
      }
      return;
    }

    // 2. Создаем или получаем прямой диалог через API
    try {
      final res = await ApiService.instance.createDirectChat(targetUserId);
      Chat directChat;
      if (res['chat'] is Map<String, dynamic>) {
        directChat = Chat.fromJson(res['chat'] as Map<String, dynamic>);
        if (isBot && !directChat.isBot) {
          directChat = directChat.copyWith(
            isBot: true,
            description: item['description']?.toString(),
          );
        }
      } else {
        final newId = res['chatId'] is int
            ? res['chatId'] as int
            : int.tryParse(res['chatId']?.toString() ?? '') ?? targetUserId;
        directChat = Chat(
          id: newId,
          title: displayName,
          type: isBot ? 'bot' : 'direct',
          avatar: avatar,
          participantId: targetUserId,
          username: username,
          isBot: isBot,
          description: item['description']?.toString(),
          isOnline: !isBot && isOnline,
          lastSeen: lastSeen,
        );
      }
      await chatProvider.addOrUpdateChat(directChat);
      if (context.mounted) {
        context.read<ChatProvider>().preloadChat(
          directChat.id,
          participantId: directChat.participantId,
        );
        Navigator.push(
          context,
          TelegramChatRoute(builder: (context) => ChatScreen(chat: directChat)),
        );
      }
    } catch (_) {
      // Fallback: локальный чат
      final directChat = Chat(
        id: targetUserId,
        title: displayName,
        type: isBot ? 'bot' : 'direct',
        avatar: avatar,
        participantId: targetUserId,
        username: username,
        isBot: isBot,
        description: item['description']?.toString(),
        isOnline: !isBot && isOnline,
        lastSeen: lastSeen,
      );
      await chatProvider.addOrUpdateChat(directChat);
      if (context.mounted) {
        context.read<ChatProvider>().preloadChat(
          directChat.id,
          participantId: directChat.participantId,
        );
        Navigator.push(
          context,
          TelegramChatRoute(builder: (context) => ChatScreen(chat: directChat)),
        );
      }
    }
  }

  Widget _buildSearchResultTile(
    BuildContext context,
    Map<String, dynamic> item,
    ChatProvider chatProvider,
    int currentUserId,
  ) {
    final isChannel = item['is_channel'] == 1 ||
        item['is_channel'] == true ||
        item['type'] == 'channel';
    final isGroup = item['is_group'] == 1 ||
        item['is_group'] == true ||
        item['type'] == 'group';
    final rawVerif = item['verification']?.toString() ??
        item['channel_verification']?.toString() ??
        item['sender_verification']?.toString();
    final uname = (item['username']?.toString() ?? '').toLowerCase();
    final fName = item['first_name']?.toString() ?? '';
    final lName = item['last_name']?.toString() ?? '';
    final rawName = '$fName $lName'.trim();
    final displayName = (isChannel || isGroup)
        ? (item['title'] ?? item['name'] ?? item['first_name'] ?? (isGroup ? 'Группа' : 'Канал')).toString()
        : (rawName.isNotEmpty ? rawName : (item['username']?.toString() ?? 'Пользователь'));

    final verification = (rawVerif != null && rawVerif.isNotEmpty && rawVerif != 'none')
        ? rawVerif
        : (uname == 'revs' ? 'dev' :
           ((uname == 'portal' || (isChannel && displayName.toLowerCase().contains('portal'))) ? 'verified' :
            (uname == 'botfather' ? 'verified' : null)));

    final isVerified = !isGroup && VerificationBadge.isVerified(verification);
    final isBot = item['is_bot'] == 1 ||
        item['is_bot'] == true ||
        item['type'] == 'bot' ||
        uname == 'botfather';
    final isPremium = !isGroup && !isBot && (item['is_premium'] == true ||
        item['is_premium'] == 1 ||
        item['isPremium'] == true);

    final username = item['username']?.toString() ?? '';
    final avatar = (item['avatar'] ?? '').toString();
    final isOnline = item['is_online'] == 1 || item['is_online'] == true;
    final subCount = item['subscribers_count'] is int
        ? item['subscribers_count'] as int
        : int.tryParse(item['subscribers_count']?.toString() ?? '') ?? 0;

    // Secondary usernames if present
    List<String> secUsernames = [];
    if (item['secondary_usernames'] is List) {
      secUsernames = (item['secondary_usernames'] as List)
          .map((e) => e.toString().trim().replaceFirst(RegExp(r'^@+'), ''))
          .where((e) => e.isNotEmpty)
          .toList();
    }

    return InkWell(
      onTap: () => _handleSelectSearchResult(context, item, chatProvider, currentUserId),
      splashColor: const Color(0x1AFFFFFF),
      highlightColor: const Color(0x0FFFFFFF),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            // Circular Avatar (Left)
            AvatarWidget(
              avatarUrl: avatar,
              title: displayName,
              size: 48,
              isOnline: !isChannel && !isGroup && !isBot && isOnline,
              isChannel: isChannel,
              isGroup: isGroup,
              isBot: isBot,
              userId: (!isChannel && !isGroup && !isBot)
                  ? (item['id'] is int
                      ? item['id'] as int
                      : int.tryParse(item['id']?.toString() ?? ''))
                  : null,
              verification: verification ?? 'none',
            ),
            const SizedBox(width: 14),

            // User / Channel / Group details (Right)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      // Megaphone icon for channels
                      if (isChannel) ...[
                        const Icon(
                          Icons.campaign_outlined,
                          color: Color(0xFF9CA3AF),
                          size: 16,
                        ),
                        const SizedBox(width: 4),
                      ],
                      // Group icon for groups
                      if (isGroup) ...[
                        const Icon(
                          Icons.group_rounded,
                          color: Color(0xFF9CA3AF),
                          size: 16,
                        ),
                        const SizedBox(width: 5),
                      ],

                      // For users: verification badge (dev or user) is to the LEFT of the nickname
                      if (!isChannel && !isGroup && isVerified) ...[
                        VerificationBadge(verification: verification, size: 18.5),
                        const SizedBox(width: 5),
                      ],

                      // Name / Title
                      Flexible(
                        child: Text(
                          displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: Colors.white,
                          ),
                        ),
                      ),

                      // For channels: verification badge is to the RIGHT of the title
                      if (isChannel && isVerified) ...[
                        const SizedBox(width: 5),
                        VerificationBadge(verification: verification, size: 18.5),
                      ],

                      // For users: premium star is to the RIGHT of the nickname
                      if (!isChannel && !isGroup && isPremium) ...[
                        const SizedBox(width: 5),
                        const PremiumBadge(size: 18.5),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),

                  // @username subtitle
                  Row(
                    children: [
                      if (username.isNotEmpty)
                        Text(
                          username.startsWith('@') ? username : '@$username',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF3B98FF),
                          ),
                        ),
                      if (isGroup) ...[
                        const SizedBox(width: 6),
                        Text(
                          '• ${UserActivityHelper.formatMembers(item['members_count'] is int ? item['members_count'] as int : (int.tryParse(item['members_count']?.toString() ?? '') ?? 1))}',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 12.5,
                            color: Color(0xFF929292),
                          ),
                        ),
                      ] else if (isBot) ...[
                        const SizedBox(width: 6),
                        const Text(
                          '• бот',
                          style: TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 12.5,
                            color: Color(0xFF929292),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ] else if (!isChannel && currentUserId > 0 && item['id'] == currentUserId) ...[
                        const SizedBox(width: 6),
                        const Text(
                          '• это вы (Избранное)',
                          style: TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 12.5,
                            color: Color(0xFF34C759),
                          ),
                        ),
                      ] else if (isChannel && subCount > 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          '• ${UserActivityHelper.formatSubscribers(subCount)}',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 12.5,
                            color: Color(0xFF929292),
                          ),
                        ),
                      ] else if (!isChannel && isOnline) ...[
                        const SizedBox(width: 6),
                        const Text(
                          '• в сети',
                          style: TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 12.5,
                            color: AppTheme.statusOnline,
                          ),
                        ),
                      ],
                    ],
                  ),

                  // Additional secondary usernames line
                  if (secUsernames.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'а также @${secUsernames.join(', @')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 12,
                        color: Color(0xFF929292),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _formatMessageTime(String? dateStr) {
    if (dateStr == null || dateStr.trim().isEmpty) return '';
    try {
      DateTime dt;
      final trimmed = dateStr.trim();
      if (RegExp(r'^\d+$').hasMatch(trimmed)) {
        final val = int.parse(trimmed);
        if (val > 1000000000000) {
          dt = DateTime.fromMillisecondsSinceEpoch(val).toLocal();
        } else {
          dt = DateTime.fromMillisecondsSinceEpoch(val * 1000).toLocal();
        }
      } else {
        dt = DateTime.parse(trimmed).toLocal();
      }

      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final msgDay = DateTime(dt.year, dt.month, dt.day);
      final diffDays = today.difference(msgDay).inDays;

      if (diffDays == 0) {
        // Сегодня: "14:03"
        final h = dt.hour.toString().padLeft(2, '0');
        final m = dt.minute.toString().padLeft(2, '0');
        return '$h:$m';
      } else if (diffDays == 1) {
        // Вчера
        return 'Вчера';
      } else if (diffDays > 1 && diffDays < 7) {
        // На этой неделе: "Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"
        const days = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
        return days[dt.weekday - 1];
      } else if (now.year == dt.year) {
        // В этом году: "5 ноя", "29 окт"
        const months = [
          'янв', 'фев', 'мар', 'апр', 'май', 'июн',
          'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'
        ];
        return '${dt.day} ${months[dt.month - 1]}';
      } else {
        // Прошлые годы: "05.11.25"
        final d = dt.day.toString().padLeft(2, '0');
        final mo = dt.month.toString().padLeft(2, '0');
        final y = (dt.year % 100).toString().padLeft(2, '0');
        return '$d.$mo.$y';
      }
    } catch (_) {
      // Если передана готовая короткая строка типа "14:03"
      if (dateStr.length <= 5 && dateStr.contains(':')) {
        return dateStr.trim();
      }
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final chatProvider = context.watch<ChatProvider>();
    final user = auth.currentUser;

    final archivedChats = chatProvider.archivedChats;
    final filteredChats = chatProvider.unarchivedChats.where((c) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase().replaceFirst(RegExp(r'^@+'), '');
      return c.title.toLowerCase().contains(q) ||
          c.lastMessageText.toLowerCase().contains(q) ||
          c.displayLastMessage.toLowerCase().contains(q) ||
          (c.username != null && c.username!.toLowerCase().contains(q));
    }).toList();
    final showArchiveRow = _searchQuery.isEmpty && archivedChats.isNotEmpty;

    final bool hasPeerStory = chatProvider.chats.any(
      (c) => c.participantId != null && StoryCacheService.instance.hasStories(c.participantId!),
    );
    final Chat? firstPeerStoryChat = hasPeerStory
        ? chatProvider.chats.firstWhere(
            (c) => c.participantId != null && StoryCacheService.instance.hasStories(c.participantId!),
          )
        : null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final appW = constraints.maxWidth > 0
                ? constraints.maxWidth
                : MediaQuery.of(context).size.width;
            final centerX = appW / 2;
            const titleW = 44.0;
            const collapsedTitleShift = (_avatarCollapsed + _headerGap) / 2;
            final peerOriginX = centerX -
                (titleW / 2) -
                _headerGap -
                (_avatarCollapsed / 2) +
                collapsedTitleShift;
            const peerOriginY = _headerH / 2;

            return Stack(
              children: [
                // =============================================================
                // 1. CONTENT SHEET (Search + Voice Bar + Chats List)
                // =============================================================
                Positioned(
                  top: _headerH,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: ValueListenableBuilder<int>(
                    valueListenable: _storyTickNotifier,
                    builder: (context, _, sheetChild) {
                      final pClamped = _storyP.clamp(0.0, 1.0);
                      final sheetY = _storyP * _trayH +
                          _peekPull * 0.72 * (1.0 - pClamped) +
                          _overscroll;
                      return Transform.translate(
                        offset: Offset(0, sheetY),
                        child: sheetChild,
                      );
                    },
                    child: Column(
                      children: [
                        // SEARCH BAR
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                          child: GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              _searchFocusNode.unfocus();
                              FocusManager.instance.primaryFocus?.unfocus();
                              Navigator.of(context, rootNavigator: true).push(
                                PageRouteBuilder(
                                  pageBuilder: (context, animation, secondaryAnimation) => const ChatSearchScreen(),
                                  transitionsBuilder: (context, animation, secondaryAnimation, child) {
                                    final curved = CurvedAnimation(
                                      parent: animation,
                                      curve: Curves.easeOutCubic,
                                    );
                                    return FadeTransition(
                                      opacity: curved,
                                      child: child,
                                    );
                                  },
                                  transitionDuration: const Duration(milliseconds: 220),
                                  reverseTransitionDuration: const Duration(milliseconds: 180),
                                ),
                              ).then((_) {
                                FocusManager.instance.primaryFocus?.unfocus();
                                SystemChannels.textInput.invokeMethod('TextInput.hide');
                              });
                            },
                            child: Container(
                              height: 38,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1C1C1E),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: const Row(
                                children: [
                                  Icon(
                                    Icons.search_rounded,
                                    color: Color(0xFF8E8E93),
                                    size: 19,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    'Поиск',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontText,
                                      color: Color(0xFF8E8E93),
                                      fontSize: 15,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),

                        // Voice Player Bar below search bar
                        const Padding(
                          padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
                          child: GlobalVoiceTopBanner(),
                        ),

                        // CHATS LIST OR SEARCH RESULTS
                        Expanded(
                          child: _searchQuery.isNotEmpty
                              ? (_isSearching && _remoteResults.isEmpty && filteredChats.isEmpty
                                  ? const Center(
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.5,
                                        color: AppTheme.accentBlue,
                                      ),
                                    )
                                  : (_remoteResults.isEmpty && filteredChats.isEmpty && !_isSearching)
                                      ? Center(
                                          child: Text(
                                            'Ничего не найдено по запросу «$_searchQuery»',
                                            style: const TextStyle(
                                              fontFamily: AppTheme.fontText,
                                              color: AppTheme.textSecondary,
                                              fontSize: 14,
                                            ),
                                          ),
                                        )
                                      : ListView(
                                          padding: const EdgeInsets.only(bottom: 95, top: 4),
                                          children: [
                                            if (_isSearching)
                                              const Padding(
                                                padding: EdgeInsets.symmetric(vertical: 4),
                                                child: LinearProgressIndicator(
                                                  backgroundColor: Colors.transparent,
                                                  color: AppTheme.accentBlue,
                                                  minHeight: 2,
                                                ),
                                              ),
                                            if (_remoteResults.isNotEmpty) ...[
                                              const Padding(
                                                padding: EdgeInsets.fromLTRB(16, 10, 16, 6),
                                                child: Text(
                                                  'ГЛОБАЛЬНЫЙ ПОИСК',
                                                  style: TextStyle(
                                                    fontFamily: AppTheme.fontDisplay,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                    color: Color(0xFF6B7280),
                                                    letterSpacing: 0.5,
                                                  ),
                                                ),
                                              ),
                                              ..._remoteResults.map((item) => _buildSearchResultTile(
                                                    context,
                                                    item,
                                                    chatProvider,
                                                    user?.id ?? 0,
                                                  )),
                                              const SizedBox(height: 12),
                                            ],
                                            if (filteredChats.isNotEmpty) ...[
                                              if (_remoteResults.isNotEmpty)
                                                const Padding(
                                                  padding: EdgeInsets.fromLTRB(16, 8, 16, 6),
                                                  child: Text(
                                                    'ЧАТЫ',
                                                    style: TextStyle(
                                                      fontFamily: AppTheme.fontDisplay,
                                                      fontSize: 12,
                                                      fontWeight: FontWeight.w700,
                                                      color: Color(0xFF6B7280),
                                                      letterSpacing: 0.5,
                                                    ),
                                                  ),
                                                ),
                                              ...filteredChats.map((chat) => _buildChatItem(context, chat)),
                                            ],
                                          ],
                                        ))
                              : NotificationListener<ScrollNotification>(
                                  onNotification: (notification) {
                                    if (notification is ScrollStartNotification) {
                                      _isDraggingStories = true;
                                      _pullAccum = 0.0;
                                      _pushAccum = 0.0;
                                    } else if (notification is OverscrollNotification) {
                                      if (notification.overscroll < 0) {
                                        _pullAccum += -notification.overscroll;
                                        if (!_isStoriesExpanded) {
                                          _peekTarget = _rubberBand(_pullAccum, 125, 0.72);
                                          _ensureStoryTicker();
                                          if (_pullAccum >= _openThreshold) {
                                            _pullAccum = 0.0;
                                            _setStoriesExpanded(true, initialVel: 1.8);
                                          }
                                        } else {
                                          _overscrollTarget = _rubberBand(_pullAccum, 90, 0.55);
                                          _ensureStoryTicker();
                                        }
                                      }
                                    } else if (notification is ScrollUpdateNotification) {
                                      final dy = notification.scrollDelta ?? 0.0;
                                      final isUserDrag = notification.dragDetails != null;
                                      if (!_isStoriesExpanded && notification.metrics.pixels < 0) {
                                        _pullAccum = -notification.metrics.pixels;
                                        _peekTarget = _rubberBand(_pullAccum, 125, 0.72);
                                        _ensureStoryTicker();
                                        if (_pullAccum >= _openThreshold) {
                                          _pullAccum = 0.0;
                                          _pushAccum = 0.0;
                                          _setStoriesExpanded(true, initialVel: 1.8);
                                        }
                                      } else if (_isStoriesExpanded &&
                                          isUserDrag &&
                                          notification.metrics.pixels < 0) {
                                        _overscrollTarget = _rubberBand(
                                          -notification.metrics.pixels,
                                          90,
                                          0.55,
                                        );
                                        _ensureStoryTicker();
                                      } else if (_isStoriesExpanded &&
                                          isUserDrag &&
                                          dy > 0 &&
                                          notification.metrics.pixels >= 0) {
                                        _pushAccum += dy;
                                        if (_pushAccum >= _closeThreshold ||
                                            notification.metrics.pixels > 18) {
                                          _pushAccum = 0.0;
                                          _setStoriesExpanded(false, initialVel: -3.5);
                                        }
                                      }
                                    } else if (notification is ScrollEndNotification) {
                                      _isDraggingStories = false;
                                      _peekTarget = 0.0;
                                      _overscrollTarget = 0.0;
                                      _pullAccum = 0.0;
                                      _pushAccum = 0.0;
                                      _ensureStoryTicker();
                                    }
                                    return false;
                                  },
                                  child: (chatProvider.isLoading || (chatProvider.chats.isEmpty && chatProvider.isSyncing))
                                      ? _buildChatsSkeleton()
                                      : ((filteredChats.isEmpty && !showArchiveRow)
                                          ? const Center(
                                              child: Text(
                                                'Нет активных чатов',
                                                style: TextStyle(
                                                  fontFamily: AppTheme.fontText,
                                                  color: AppTheme.textSecondary,
                                                  fontSize: 14,
                                                ),
                                              ),
                                            )
                                          : ListView.builder(
                                              physics: const BouncingScrollPhysics(
                                                parent: AlwaysScrollableScrollPhysics(),
                                              ),
                                              padding: const EdgeInsets.only(bottom: 105, top: 2),
                                              itemCount: filteredChats.length + (showArchiveRow ? 1 : 0),
                                              itemBuilder: (context, index) {
                                                if (showArchiveRow && index == 0) {
                                                  return _buildArchiveFolderItem(context, archivedChats);
                                                }
                                                final chatIndex = showArchiveRow ? index - 1 : index;
                                                final chat = filteredChats[chatIndex];
                                                return _buildChatItem(context, chat);
                                              },
                                            )),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),

                // =============================================================
                // 2. HEADER ("Чаты" + Right Action Buttons)
                // =============================================================
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: _headerH,
                  child: Container(
                    color: Colors.black.withOpacity(0.92),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        GestureDetector(
                          onTap: _toggleStoriesExpanded,
                          behavior: HitTestBehavior.opaque,
                          child: SizedBox(
                            height: _headerH,
                            width: 150,
                            child: Center(
                              child: ValueListenableBuilder<int>(
                                valueListenable: _storyTickNotifier,
                                builder: (context, _, titleChild) {
                                  final pClamped = _storyP.clamp(0.0, 1.0);
                                  final titleEase = 1.0 - math.pow(1.0 - pClamped, 3).toDouble();
                                  final titleX = collapsedTitleShift + (0.0 - collapsedTitleShift) * titleEase;
                                  return Transform.translate(
                                    offset: Offset(titleX, 0),
                                    child: titleChild,
                                  );
                                },
                                child: const Text(
                                  'Чаты',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildStoryButton(context),
                              const SizedBox(width: 8),
                              _buildCreateMenuButton(context),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // =============================================================
                // 3. FLOATING MORPHING STORIES LAYER
                // =============================================================
                if (user != null)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: _headerH + _trayH + 40,
                    child: ValueListenableBuilder<int>(
                      valueListenable: _storyTickNotifier,
                      builder: (context, _, __) {
                        final p = _storyP;
                        final pClamped = p.clamp(0.0, 1.0);
                        final peekFrac = (_peekPull / 56.0).clamp(0.0, 1.0);
                        final peekY = _peekPull * 0.24 * (1.0 - pClamped);
                        final peekScaleBoost = peekFrac * 0.095 * (1.0 - pClamped);

                        final xProg = p;
                        final yProg = p >= 0
                            ? math.pow(pClamped, 0.86).toDouble() + (p - pClamped)
                            : p;

                        final labelAlpha = ((pClamped - 0.24) / 0.56).clamp(0.0, 1.0);
                        final labelScale = 0.82 + (1.0 - 0.82) * labelAlpha;
                        final badgeScale = ((pClamped - 0.22) / 0.55).clamp(0.0, 1.0);

                        if (firstPeerStoryChat != null) {
                          final peerTargetX = centerX + _expandedHalfSpread;
                          final peerTargetY = _expandedStoryY + _overscroll * 0.45;
                          final peerX = peerOriginX + (peerTargetX - peerOriginX) * xProg;
                          final peerY = (peerOriginY + peekY) +
                              (peerTargetY - (peerOriginY + peekY)) * yProg;
                          final peerScale = (_collapsedScale + peekScaleBoost) +
                              (1.0 - (_collapsedScale + peekScaleBoost)) * p;

                          final myOriginX = peerOriginX - 5.0;
                          const myOriginY = peerOriginY + 5.0;
                          final myTargetX = centerX - _expandedHalfSpread;
                          final myTargetY = _expandedStoryY + _overscroll * 0.45;
                          final myX = myOriginX + (myTargetX - myOriginX) * xProg;
                          final myY = myOriginY + (myTargetY - myOriginY) * yProg;
                          final myScale = 0.36 + (1.0 - 0.36) * p;
                          final myAlpha = ((pClamped - 0.07) / 0.45).clamp(0.0, 1.0);

                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                left: myX - 36,
                                top: myY - 32,
                                child: IgnorePointer(
                                  ignoring: myAlpha <= 0.5,
                                  child: Opacity(
                                    opacity: myAlpha,
                                    child: Transform.scale(
                                      scale: myScale,
                                      alignment: Alignment.center,
                                      child: _buildMorphMyStoryNode(
                                        user: user,
                                        labelAlpha: labelAlpha,
                                        labelScale: labelScale,
                                        badgeScale: badgeScale,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: peerX - 36,
                                top: peerY - 32,
                                child: Transform.scale(
                                  scale: peerScale,
                                  alignment: Alignment.center,
                                  child: GestureDetector(
                                    onTap: () {
                                      if (!_isStoriesExpanded) {
                                        _toggleStoriesExpanded();
                                      } else {
                                        final pid = firstPeerStoryChat.participantId;
                                        if (pid != null) {
                                          final list = StoryCacheService.instance.storiesFor(pid);
                                          if (list.isNotEmpty) {
                                            Navigator.of(context, rootNavigator: true).push(
                                              TelegramStoryRoute(
                                                builder: (_) => StoryViewerScreen(
                                                  stories: list,
                                                  userName: firstPeerStoryChat.title,
                                                  userAvatar: firstPeerStoryChat.avatar,
                                                  verification: firstPeerStoryChat.effectiveVerification,
                                                ),
                                              ),
                                            );
                                          }
                                        }
                                      }
                                    },
                                    child: _buildMorphPeerStoryNode(
                                      title: firstPeerStoryChat.title,
                                      avatar: firstPeerStoryChat.avatar,
                                      labelAlpha: labelAlpha,
                                      labelScale: labelScale,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        }

                        final myTargetX = centerX;
                        final myTargetY = _expandedStoryY + _overscroll * 0.45;
                        final myX = peerOriginX + (myTargetX - peerOriginX) * xProg;
                        final myY = (peerOriginY + peekY) +
                            (myTargetY - (peerOriginY + peekY)) * yProg;
                        final myScale = (_collapsedScale + peekScaleBoost) +
                            (1.0 - (_collapsedScale + peekScaleBoost)) * p;

                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned(
                              left: myX - 36,
                              top: myY - 32,
                              child: Transform.scale(
                                scale: myScale,
                                alignment: Alignment.center,
                                child: _buildMorphMyStoryNode(
                                  user: user,
                                  labelAlpha: labelAlpha,
                                  labelScale: labelScale,
                                  badgeScale: badgeScale,
                                  onTapOverride: _isStoriesExpanded
                                      ? _openMyStories
                                      : _toggleStoriesExpanded,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),

                // =============================================================
                // 4. BOTTOM FLOATING UNDO TOAST
                // =============================================================
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 100,
                  child: AnimatedBuilder(
                    animation: _toastAnimController,
                    builder: (context, child) {
                      if (_toastAnimController.isDismissed) {
                        return const SizedBox.shrink();
                      }
                      final t = Curves.easeOutCubic.transform(_toastAnimController.value);
                      final dy = (1.0 - t) * 26.0;
                      final scale = 0.95 + 0.05 * t;
                      return IgnorePointer(
                        ignoring: _toastAnimController.value < 0.2,
                        child: Opacity(
                          opacity: t,
                          child: Transform.translate(
                            offset: Offset(0, dy),
                            child: Transform.scale(
                              scale: scale,
                              child: child,
                            ),
                          ),
                        ),
                      );
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 52),
                          decoration: BoxDecoration(
                            color: const Color(0xD91C1C1E),
                            borderRadius: BorderRadius.circular(22),
                            border: Border.all(
                              color: Colors.white.withOpacity(0.10),
                              width: 1.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.35),
                                blurRadius: 24,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Stack(
                            children: [
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 28,
                                      height: 28,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF2C2C2E),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        _toastIcon,
                                        color: _toastIconColor,
                                        size: 16,
                                      ),
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Text(
                                        _toastText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: AppTheme.fontText,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w500,
                                          color: Colors.white,
                                          letterSpacing: -0.15,
                                        ),
                                      ),
                                    ),
                                    if (_toastUndoCallback != null)
                                      GestureDetector(
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          final fn = _toastUndoCallback;
                                          _hideActionToast();
                                          fn?.call();
                                        },
                                        behavior: HitTestBehavior.opaque,
                                        child: const Padding(
                                          padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                          child: Text(
                                            'Отмена',
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontText,
                                              color: Color(0xFF0A84FF),
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Positioned(
                                left: 20,
                                right: 20,
                                bottom: 0,
                                height: 2,
                                child: AnimatedBuilder(
                                  animation: _toastProgressController,
                                  builder: (context, _) {
                                    return Align(
                                      alignment: Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        widthFactor: (1.0 - _toastProgressController.value).clamp(0.0, 1.0),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0A84FF).withOpacity(0.55),
                                            borderRadius: BorderRadius.circular(2),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildMorphMyStoryNode({
    required dynamic user,
    required double labelAlpha,
    required double labelScale,
    required double badgeScale,
    VoidCallback? onTapOverride,
  }) {
    final hasStories = _myStories.isNotEmpty;
    return GestureDetector(
      onTap: onTapOverride ?? _openMyStories,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: 72,
        height: 64,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 64,
              height: 64,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    padding: hasStories
                        ? const EdgeInsets.all(2.5)
                        : const EdgeInsets.all(1.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: hasStories
                          ? const LinearGradient(
                              begin: Alignment.bottomLeft,
                              end: Alignment.topRight,
                              colors: [
                                Color(0xFF2BD868),
                                Color(0xFF19C3B8),
                                Color(0xFF169EF5),
                              ],
                            )
                          : null,
                      border: hasStories
                          ? null
                          : Border.all(
                              color: const Color(0x40FFFFFF),
                              width: 1.2,
                            ),
                    ),
                    child: Container(
                      padding: hasStories
                          ? const EdgeInsets.all(2.0)
                          : EdgeInsets.zero,
                      decoration: hasStories
                          ? const BoxDecoration(
                              color: Colors.black,
                              shape: BoxShape.circle,
                            )
                          : null,
                      child: AvatarWidget(
                        avatarUrl: user.avatar,
                        title: user.displayName,
                        size: 56,
                      ),
                    ),
                  ),
                  if (!hasStories)
                    Positioned(
                      right: 2,
                      bottom: 2,
                      child: Opacity(
                        opacity: badgeScale,
                        child: Transform.scale(
                          scale: badgeScale,
                          child: Container(
                            width: 21,
                            height: 21,
                            decoration: BoxDecoration(
                              color: const Color(0xFF007AFF),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.black,
                                width: 2.2,
                              ),
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.add_rounded,
                                size: 13,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Positioned(
              top: 69,
              left: 0,
              right: 0,
              child: Opacity(
                opacity: labelAlpha,
                child: Transform.scale(
                  scale: labelScale,
                  alignment: Alignment.topCenter,
                  child: const Text(
                    'Моя история',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMorphPeerStoryNode({
    required String title,
    required String avatar,
    required double labelAlpha,
    required double labelScale,
  }) {
    return SizedBox(
      width: 72,
      height: 64,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          SizedBox(
            width: 64,
            height: 64,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.bottomLeft,
                      end: Alignment.topRight,
                      colors: [
                        Color(0xFF2BD868),
                        Color(0xFF19C3B8),
                        Color(0xFF169EF5),
                      ],
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.all(2.0),
                    decoration: const BoxDecoration(
                      color: Colors.black,
                      shape: BoxShape.circle,
                    ),
                    child: AvatarWidget(
                      avatarUrl: avatar,
                      title: title,
                      size: 56,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 69,
            left: 0,
            right: 0,
            child: Opacity(
              opacity: labelAlpha,
              child: Transform.scale(
                scale: labelScale,
                alignment: Alignment.topCenter,
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: Colors.white70,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChatsSkeleton() {
    return AnimatedBuilder(
      animation: _shimmerAnimation,
      builder: (context, child) {
        final shimmerColor = Colors.white.withOpacity(_shimmerAnimation.value * 0.12);
        final baseShimmer = Colors.white.withOpacity(_shimmerAnimation.value * 0.08);

        return ListView.builder(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 95, top: 2),
          itemCount: 8,
          itemBuilder: (context, index) {
            final titleWidths = [140.0, 110.0, 160.0, 130.0, 175.0, 120.0, 150.0, 135.0];
            final previewWidths = [210.0, 170.0, 240.0, 185.0, 220.0, 160.0, 230.0, 190.0];
            final tw = titleWidths[index % titleWidths.length];
            final pw = previewWidths[index % previewWidths.length];

            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  // Circular Avatar Skeleton
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: shimmerColor,
                    ),
                  ),
                  const SizedBox(width: 14),

                  // Texts Skeleton
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Title row
                        Row(
                          children: [
                            Container(
                              width: tw,
                              height: 14,
                              decoration: BoxDecoration(
                                color: shimmerColor,
                                borderRadius: BorderRadius.circular(7),
                              ),
                            ),
                            const Spacer(),
                            Container(
                              width: 36,
                              height: 11,
                              decoration: BoxDecoration(
                                color: baseShimmer,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // Subtitle / last message preview
                        Container(
                          width: pw,
                          height: 12,
                          decoration: BoxDecoration(
                            color: baseShimmer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showActionToast({
    required String text,
    required IconData icon,
    Color iconColor = Colors.white,
    VoidCallback? onUndo,
  }) {
    _toastTimer?.cancel();
    setState(() {
      _toastText = text;
      _toastIcon = icon;
      _toastIconColor = iconColor;
      _toastUndoCallback = onUndo;
    });
    _toastAnimController.forward(from: 0.0);
    _toastProgressController.forward(from: 0.0);
    _toastTimer = Timer(const Duration(milliseconds: 4500), _hideActionToast);
  }

  void _hideActionToast() {
    _toastTimer?.cancel();
    _toastProgressController.stop();
    _toastAnimController.reverse();
    if (mounted) {
      setState(() => _toastUndoCallback = null);
    }
  }

  Widget _buildArchiveFolderItem(BuildContext context, List<Chat> archivedChats) {
    final preview = archivedChats.map((c) => c.title).join(', ');
    return Container(
      color: Colors.black,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: () {
              if (_openSwipeChatId != null) {
                setState(() => _openSwipeChatId = null);
                return;
              }
              _searchFocusNode.unfocus();
              FocusManager.instance.primaryFocus?.unfocus();
              Navigator.push(
                context,
                TelegramChatRoute(
                  builder: (_) => const ArchivedChatsScreen(),
                ),
              );
            },
            splashColor: const Color(0x0FFFFFFF),
            highlightColor: const Color(0x08FFFFFF),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  AnimatedScale(
                    duration: const Duration(milliseconds: 320),
                    curve: const Cubic(0.22, 1.4, 0.36, 1.0),
                    scale: _archivePulse ? 1.14 : 1.0,
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.archive_rounded,
                          color: Colors.black,
                          size: 24,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Архив чатов',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 16,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                preview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontText,
                                  color: Color(0xFF8E8E93),
                                  fontSize: 14,
                                  height: 1.25,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF3A3A3C),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${archivedChats.length}',
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontText,
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(
            height: 0.8,
            margin: const EdgeInsets.only(left: 78),
            color: const Color(0x1AFFFFFF),
          ),
        ],
      ),
    );
  }

  Widget _buildChatItem(BuildContext context, Chat chat) {
    final isSaved = chat.isSaved;
    final isChannel = chat.isChannel;
    final isGroup = chat.isGroup;
    final isBot = chat.isBot;
    final isVerified = !isGroup && chat.isVerified;
    final isPremium = !isGroup && !isBot && chat.isPremium;
    final isPinned = chat.isPinned;
    final chatProvider = context.watch<ChatProvider>();
    final isMuted = chatProvider.isChatMuted(chat.id);
    final isTyping = chatProvider.isUserTyping(chat.id);
    final isOnline = !isGroup && !isChannel && !isBot && (chatProvider.isUserOnline(chat.participantId ?? chat.id) || chat.isOnline);
    String timeStr = _formatMessageTime(chat.lastMessageTime);
    if (timeStr.isEmpty && chat.lastMessageDate.isNotEmpty) {
      timeStr = _formatMessageTime(chat.lastMessageDate);
    }
    if (timeStr.isEmpty && chat.lastSeen != null && chat.lastSeen!.isNotEmpty) {
      timeStr = _formatMessageTime(chat.lastSeen);
    }

    // Pure black background for all chats (matching user preference)
    const tileBg = Colors.black;

    return SwipeableChatTile(
      key: ValueKey('swipe_chat_${chat.id}'),
      chatId: chat.id,
      isOpen: _openSwipeChatId == chat.id,
      isMuted: isMuted,
      isArchived: false,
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
        _searchFocusNode.unfocus();
        FocusManager.instance.primaryFocus?.unfocus();
        context.read<ChatProvider>().preloadChat(
          chat.id,
          participantId: (chat.isChannel || chat.isGroup) ? null : chat.participantId,
          isChannel: chat.isChannel,
        );
        Navigator.push(
          context,
          TelegramChatRoute(
            builder: (context) => ChatScreen(chat: chat),
          ),
        ).then((_) {
          _searchFocusNode.unfocus();
          FocusManager.instance.primaryFocus?.unfocus();
          SystemChannels.textInput.invokeMethod('TextInput.hide');
        });
      },
      onLongPress: () => _showChatContextMenu(context, chat),
      onToggleMute: () {
        final nextMuted = !isMuted;
        chatProvider.setChatMuted(chat.id, nextMuted);
        _showActionToast(
          text: nextMuted ? 'Уведомления выключены.' : 'Уведомления включены.',
          icon: nextMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
          iconColor: const Color(0xFFFF9500),
        );
      },
      onArchive: () {
        chatProvider.setChatArchived(chat.id, true);
        setState(() => _archivePulse = true);
        Future.delayed(const Duration(milliseconds: 320), () {
          if (mounted) setState(() => _archivePulse = false);
        });
        _showActionToast(
          text: 'Чат перенесён в архив.',
          icon: Icons.archive_rounded,
          onUndo: () {
            chatProvider.setChatArchived(chat.id, false);
          },
        );
      },
      onDelete: chat.isPortalService
          ? null
          : () {
              chatProvider.deleteChat(chat.id);
              _showActionToast(
                text: 'Чат «${chat.title}» удалён.',
                icon: Icons.delete_rounded,
                iconColor: const Color(0xFFFF3B30),
              );
            },
      child: Container(
        color: tileBg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Circular Avatar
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

                  // Middle info: Title + Last message preview
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            // Megaphone icon for channels
                            if (isChannel && !isSaved) ...[
                              const Icon(
                                Icons.campaign_outlined,
                                color: Color(0xFF8E8E93),
                                size: 16,
                              ),
                              const SizedBox(width: 4),
                            ],

                            // For users: verification badge (dev or user) is to the LEFT of nickname
                            if (!isChannel && !isGroup && isVerified) ...[
                              VerificationBadge(verification: chat.effectiveVerification, size: 18.5),
                              const SizedBox(width: 5),
                            ],

                            // Title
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

                            // For channels: verification badge is to the RIGHT of title
                            if (isChannel && isVerified) ...[
                              const SizedBox(width: 5),
                              VerificationBadge(verification: chat.effectiveVerification, size: 18.5),
                            ],

                            // For users: premium star is to the RIGHT of nickname
                            if (!isChannel && !isGroup && isPremium) ...[
                              const SizedBox(width: 5),
                              const PremiumBadge(size: 18.5),
                            ],

                            // Muted icon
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

                        // Last Message preview or typing status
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

                  // Right side: Time strictly at top-right corner, Pin or Unread counter at bottom-right
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Time in the top-right corner
                      if (timeStr.isNotEmpty)
                        Text(
                          timeStr,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontText,
                            color: Color(0xFF8E8E93),
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      const SizedBox(height: 6),

                      // Pin icon or Unread counter or chevron
                      if (isPinned)
                        Transform.rotate(
                          angle: 0.785,
                          child: const Icon(
                            Icons.push_pin_rounded,
                            color: Color(0xFF8E8E93),
                            size: 16,
                          ),
                        )
                      else if (chat.unreadCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: isMuted ? const Color(0xFF3A3A3C) : const Color(0xFF2A85FF),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            chat.unreadCount > 99 ? '99+' : '${chat.unreadCount}',
                            style: const TextStyle(
                              fontFamily: AppTheme.fontText,
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      else if (isChannel || isSaved)
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF4B4B4B),
                          size: 20,
                        )
                      else
                        const SizedBox(height: 16),
                    ],
                  ),
                ],
              ),
            ),
            // Separator line matching Telegram
            Container(
              height: 0.8,
              margin: const EdgeInsets.only(left: 78),
              color: const Color(0x1AFFFFFF),
            ),
          ],
        ),
      ),
    );
  }

  void _showPremiumStoryTip() {
    _premiumTipEntry?.remove();
    _premiumTipEntry = null;

    final box = _storyBtnKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay = Overlay.of(context);
    if (box == null) return;

    final pos = box.localToGlobal(Offset.zero);
    final entry = OverlayEntry(
      builder: (ctx) => Positioned(
        top: pos.dy + box.size.height + 8,
        right: 16,
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xF01C1C22),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x28FFFFFF), width: 1.0),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.45),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.star_rounded, color: Color(0xFF0A84FF), size: 17),
                SizedBox(width: 6),
                Text(
                  'Выкладывать истории можно только с Portal Premium',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    fontFamily: AppTheme.fontText,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    _premiumTipEntry = entry;
    overlay.insert(entry);
    Future.delayed(const Duration(milliseconds: 2400), () {
      if (_premiumTipEntry == entry) {
        entry.remove();
        _premiumTipEntry = null;
      }
    });
  }

  Future<void> _handleStoryTap(BuildContext context) async {
    HapticFeedback.lightImpact();
    final isPremium = context.read<AuthProvider>().currentUser?.isPremium ?? false;
    if (!isPremium) {
      _showPremiumStoryTip();
      return;
    }

    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
      );
      if (picked == null || !mounted) return;
      final published = await Navigator.of(context, rootNavigator: true).push<bool>(
        MaterialPageRoute(
          builder: (_) => StoryComposerScreen(imageFile: File(picked.path)),
        ),
      );
      if (published == true && mounted) {
        _loadMyStories();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('История опубликована'),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось выбрать фото: $e')),
      );
    }
  }

  Widget _buildStoryButton(BuildContext context) {
    return GestureDetector(
      key: _storyBtnKey,
      onTap: () => _handleStoryTap(context),
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: const Color(0xFF2C2C2E),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0x1FFFFFFF), width: 1.0),
        ),
        child: Center(
          child: Image.asset(
            'lib/assets/history.png',
            width: 18,
            height: 18,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const Icon(
              Icons.history_toggle_off_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCreateMenuButton(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        cardColor: const Color(0xFF1C1C1E),
        popupMenuTheme: PopupMenuThemeData(
          color: const Color(0xFF1C1C1E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0x1AFFFFFF), width: 1.0),
          ),
          elevation: 8,
        ),
      ),
      child: PopupMenuButton<String>(
        offset: const Offset(0, 38),
        tooltip: 'Создать',
        onSelected: (value) {
          if (value == 'group') {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CreateGroupScreen()),
            );
          } else if (value == 'channel') {
            _handleCreateChannel(context);
          }
        },
        child: Container(
          width: 32,
          height: 32,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Color(0x33000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: const Center(
            child: Icon(
              Icons.add_rounded,
              color: Colors.black,
              size: 20,
            ),
          ),
        ),
        itemBuilder: (ctx) => const [
          PopupMenuItem<String>(
            value: 'group',
            height: 44,
            child: Row(
              children: [
                Icon(Icons.group_rounded, color: Colors.white, size: 20),
                SizedBox(width: 12),
                Text(
                  'Создать группу',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontFamily: AppTheme.fontText,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuDivider(height: 1),
          PopupMenuItem<String>(
            value: 'channel',
            height: 44,
            child: Row(
              children: [
                Icon(Icons.campaign_rounded, color: Colors.white, size: 20),
                SizedBox(width: 12),
                Text(
                  'Создать канал',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontFamily: AppTheme.fontText,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _handleCreateChannel(BuildContext context) {
    final auth = context.read<AuthProvider>();
    final chatProvider = context.read<ChatProvider>();
    final user = auth.currentUser;
    final isPremium = user?.isPremium == true;
    final maxChannels = isPremium ? 8 : 3;
    final currentUserId = user?.id;

    final ownedCount = chatProvider.chats
        .where((c) => c.isChannel && c.ownerId == currentUserId)
        .length;

    if (ownedCount >= maxChannels) {
      _showChannelLimitDialog(
        context,
        isPremium: isPremium,
        ownedCount: ownedCount,
        maxChannels: maxChannels,
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => CreateChannelScreen(
          ownedCount: ownedCount,
          maxChannels: maxChannels,
        ),
      ),
    );
  }

  void _showChannelLimitDialog(
    BuildContext context, {
    required bool isPremium,
    required int ownedCount,
    required int maxChannels,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF191919),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0x1AFFFFFF), width: 1.0),
        ),
        icon: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: isPremium ? const Color(0x263B98FF) : const Color(0x26F59E0B),
            shape: BoxShape.circle,
          ),
          child: Icon(
            isPremium ? Icons.campaign_rounded : Icons.star_rounded,
            color: isPremium ? const Color(0xFF3B98FF) : const Color(0xFFF59E0B),
            size: 32,
          ),
        ),
        title: const Text(
          'Лимит каналов',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 19,
          ),
        ),
        content: Text(
          isPremium
              ? 'Вы создали $ownedCount из $maxChannels каналов. Это максимальный лимит для подписки Premium.'
              : 'Вы создали $ownedCount из $maxChannels каналов.\n\nБез подписки Premium доступно создание до 3 каналов. С подпиской Premium вы сможете создать до 8 каналов.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontFamily: AppTheme.fontText,
            color: Color(0xFF929292),
            fontSize: 14,
            height: 1.4,
          ),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: isPremium ? const Color(0xFF262933) : const Color(0xFF3B98FF),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            child: Text(
              isPremium ? 'Понятно' : 'Хорошо',
              style: const TextStyle(
                fontFamily: AppTheme.fontText,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showChatContextMenu(BuildContext context, Chat chat) {
    final chatProvider = context.read<ChatProvider>();
    final authProvider = context.read<AuthProvider>();
    final isPremium = authProvider.currentUser?.isPremium == true;
    final isPinned = chat.isPinned;

    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withOpacity(0.65),
      builder: (dialogContext) {
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 250,
              decoration: BoxDecoration(
                color: const Color(0xFF191919),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0x1AFFFFFF), width: 1.0),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.6),
                    blurRadius: 30,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 1. Закрепить / Открепить
                  _buildContextMenuItem(
                    icon: isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                    title: isPinned ? 'Открепить' : 'Закрепить',
                    onTap: () async {
                      Navigator.pop(dialogContext);
                      final success = await chatProvider.togglePinChat(chat.id, isPremium);
                      if (!success && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              isPremium
                                  ? 'Можно закрепить не более 10 чатов'
                                  : 'Бесплатно можно закрепить до 3 чатов. С Portal Premium — до 10 чатов',
                              style: const TextStyle(
                                fontFamily: AppTheme.fontText,
                                color: Colors.white,
                              ),
                            ),
                            behavior: SnackBarBehavior.floating,
                            backgroundColor: const Color(0xFF191919),
                            duration: const Duration(seconds: 3),
                          ),
                        );
                      }
                    },
                  ),

                  if (!chat.isPortalService) ...[
                    // Divider
                    Container(
                      height: 1,
                      color: const Color(0x14FFFFFF),
                      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    ),

                    // 2. Удалить
                    _buildContextMenuItem(
                      icon: Icons.delete_outline_rounded,
                      title: 'Удалить',
                      isDestructive: true,
                      onTap: () {
                        Navigator.pop(dialogContext);
                        _showDeleteConfirmationDialog(context, chat);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showDeleteConfirmationDialog(BuildContext context, Chat chat) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withOpacity(0.65),
      builder: (dialogContext) {
        return Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 290,
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
              decoration: BoxDecoration(
                color: const Color(0xFF191919),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0x1AFFFFFF), width: 1.0),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.6),
                    blurRadius: 30,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Удалить чат?',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Чат с «${chat.title}» будет удален для всех участников без возможности восстановления.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 13.5,
                      color: Color(0xFF929292),
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: TextButton(
                          onPressed: () => Navigator.pop(dialogContext),
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Отмена',
                            style: TextStyle(
                              fontFamily: AppTheme.fontText,
                              color: Colors.white,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: () {
                            Navigator.pop(dialogContext);
                            context.read<ChatProvider>().deleteChat(chat.id);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Чат удален'),
                                behavior: SnackBarBehavior.floating,
                                duration: Duration(milliseconds: 1400),
                              ),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFFF453A),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Удалить',
                            style: TextStyle(
                              fontFamily: AppTheme.fontText,
                              color: Colors.white,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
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
  }

  Widget _buildContextMenuItem({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
    bool isDestructive = false,
  }) {
    final color = isDestructive ? const Color(0xFFFF453A) : Colors.white;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 14),
            Text(
              title,
              style: TextStyle(
                fontFamily: AppTheme.fontText,
                color: color,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
