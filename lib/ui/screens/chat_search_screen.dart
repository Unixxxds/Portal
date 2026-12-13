import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../models/chat.dart';
import '../../providers/auth_provider.dart';
import '../../providers/chat_provider.dart';
import '../../services/api_service.dart';
import '../../core/user_activity_helper.dart';
import '../theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/badges.dart';
import '../widgets/group_join_dialog.dart';
import '../widgets/telegram_chat_route.dart';
import 'chat_screen.dart';

class ChatSearchScreen extends StatefulWidget {
  const ChatSearchScreen({super.key});

  @override
  State<ChatSearchScreen> createState() => _ChatSearchScreenState();
}

class _ChatSearchScreenState extends State<ChatSearchScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  String _searchQuery = '';
  Timer? _debounceTimer;
  bool _isSearching = false;
  List<Map<String, dynamic>> _remoteResults = [];
  List<Map<String, dynamic>> _recentSearches = [];

  @override
  void initState() {
    super.initState();
    _loadRecentSearches();
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchFocusNode.unfocus();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  String _recentKey(int userId) => 'portal_recent_searches_v1_$userId';

  Future<void> _loadRecentSearches() async {
    try {
      final userId = context.read<AuthProvider>().currentUser?.id ?? 0;
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_recentKey(userId));
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List && mounted) {
          setState(() {
            _recentSearches = decoded
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .where((e) => e['is_saved'] != 1 && e['is_saved'] != true && e['type'] != 'saved')
                .toList();
          });
        }
      }
    } catch (_) {}
  }

  String _itemUniqueKey(Map<String, dynamic> item) {
    final isChan = item['is_channel'] == 1 || item['is_channel'] == true || item['type'] == 'channel';
    final isGrp = item['is_group'] == 1 || item['is_group'] == true || item['type'] == 'group';
    final kind = isChan ? 'ch' : (isGrp ? 'gr' : 'u');
    final id = item['chat_id'] ?? item['id'] ?? item['username'] ?? '';
    return '${kind}_$id';
  }

  Future<void> _saveRecentSearch(Map<String, dynamic> item) async {
    try {
      final userId = context.read<AuthProvider>().currentUser?.id ?? 0;
      final key = _itemUniqueKey(item);
      final updated = <Map<String, dynamic>>[
        Map<String, dynamic>.from(item),
        ..._recentSearches.where((e) => _itemUniqueKey(e) != key),
      ];
      if (updated.length > 15) {
        updated.removeRange(15, updated.length);
      }
      if (mounted) {
        setState(() {
          _recentSearches = updated;
        });
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_recentKey(userId), jsonEncode(updated));
    } catch (_) {}
  }

  Future<void> _saveChatToRecent(Chat chat) async {
    final item = <String, dynamic>{
      'id': chat.isChannel || chat.isGroup || chat.isSaved ? chat.id : (chat.participantId ?? chat.id),
      'chat_id': chat.id,
      'title': chat.title,
      'first_name': chat.title,
      'last_name': '',
      'username': chat.username ?? '',
      'avatar': chat.avatar,
      'type': chat.type,
      'is_channel': chat.isChannel ? 1 : 0,
      'is_group': chat.isGroup ? 1 : 0,
      'is_bot': chat.isBot ? 1 : 0,
      'is_saved': chat.isSaved ? 1 : 0,
      'verification': chat.verification ?? 'none',
      'is_premium': chat.isPremium ? 1 : 0,
      'subscribers_count': chat.subscribersCount,
      'members_count': chat.membersCount,
      'is_subscribed': chat.isSubscribed ? 1 : 0,
      'invite_code': chat.inviteCode ?? '',
      'description': chat.description ?? '',
    };
    await _saveRecentSearch(item);
  }

  Future<void> _clearRecentSearches() async {
    HapticFeedback.lightImpact();
    try {
      final userId = context.read<AuthProvider>().currentUser?.id ?? 0;
      if (mounted) {
        setState(() {
          _recentSearches = [];
        });
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_recentKey(userId));
    } catch (_) {}
  }

  void _onSearchChanged(String val) {
    final query = val.trim();
    setState(() {
      _searchQuery = query;
    });

    _debounceTimer?.cancel();

    if (query.isEmpty) {
      setState(() {
        _isSearching = false;
        _remoteResults = [];
      });
      return;
    }

    setState(() {
      _isSearching = true;
    });

    _debounceTimer = Timer(const Duration(milliseconds: 280), () async {
      try {
        final results = await ApiService.instance.searchUsers(query);
        if (mounted && _searchQuery == query) {
          setState(() {
            _remoteResults = results;
            _isSearching = false;
          });
        }
      } catch (_) {
        if (mounted && _searchQuery == query) {
          setState(() {
            _isSearching = false;
          });
        }
      }
    });
  }

  void _closeSearch() {
    _searchFocusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
    SystemChannels.textInput.invokeMethod('TextInput.hide');
    Navigator.pop(context);
  }

  Future<void> _openLocalChat(Chat chat) async {
    _searchFocusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
    await _saveChatToRecent(chat);
    if (!mounted) return;
    context.read<ChatProvider>().preloadChat(
      chat.id,
      participantId: (chat.isChannel || chat.isGroup) ? null : chat.participantId,
      isChannel: chat.isChannel,
    );
    await Navigator.push(
      context,
      TelegramChatRoute(builder: (context) => ChatScreen(chat: chat)),
    );
    if (mounted) {
      _searchFocusNode.unfocus();
      FocusManager.instance.primaryFocus?.unfocus();
      SystemChannels.textInput.invokeMethod('TextInput.hide');
    }
  }

  Future<void> _handleSelectSearchResult(
    Map<String, dynamic> item,
    ChatProvider chatProvider,
    int currentUserId,
  ) async {
    _searchFocusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
    await _saveRecentSearch(item);
    if (!mounted) return;

    final isSavedItem = item['is_saved'] == 1 || item['is_saved'] == true || item['type'] == 'saved';
    if (isSavedItem) {
      Chat? savedChat = chatProvider.chats.where((c) => c.isSaved).firstOrNull;
      savedChat ??= Chat(
        id: item['chat_id'] is int ? item['chat_id'] as int : currentUserId,
        title: 'Избранное',
        type: 'saved',
        avatar: '',
        participantId: currentUserId,
      );
      context.read<ChatProvider>().preloadChat(
        savedChat.id,
        participantId: savedChat.participantId,
      );
      await Navigator.push(
        context,
        TelegramChatRoute(builder: (context) => ChatScreen(chat: savedChat!)),
      );
      return;
    }

    final isChannel = item['is_channel'] == 1 ||
        item['is_channel'] == true ||
        item['type'] == 'channel';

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

      final Chat channelChat = existingChat != null
          ? existingChat.copyWith(
              title: (title.isNotEmpty && title != 'Канал') ? title : existingChat.title,
              avatar: avatar.isNotEmpty ? avatar : existingChat.avatar,
              username: (username != null && username.isNotEmpty) ? username : existingChat.username,
              isChannel: true,
              subscribersCount: subCount > 0 ? subCount : existingChat.subscribersCount,
              isSubscribed: isSubscribed || existingChat.isSubscribed,
            )
          : Chat(
              id: chatId,
              title: title,
              type: 'channel',
              avatar: avatar,
              isChannel: true,
              username: username,
              subscribersCount: subCount,
              isSubscribed: isSubscribed,
            );

      await chatProvider.addOrUpdateChat(channelChat);
      if (mounted) {
        await Navigator.push(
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
        if (mounted) {
          await Navigator.push(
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

    // Личный аккаунт или бот
    final targetUserId = item['id'] is int
        ? item['id'] as int
        : int.tryParse(item['id']?.toString() ?? '') ?? 0;
    final username = item['username']?.toString();
    final fName = item['first_name']?.toString() ?? '';
    final lName = item['last_name']?.toString() ?? '';
    final fullName = '$fName $lName'.trim();
    final displayName = fullName.isNotEmpty
        ? fullName
        : (item['title']?.toString().isNotEmpty == true
            ? item['title'].toString()
            : (username != null && username.isNotEmpty ? username : 'Пользователь'));
    final avatar = (item['avatar'] ?? '').toString();
    final isOnline = item['is_online'] == 1 || item['is_online'] == true;
    final lastSeen = item['last_seen']?.toString();

    if (currentUserId > 0 && targetUserId == currentUserId) {
      Chat? savedChat = chatProvider.chats.where((c) => c.isSaved).firstOrNull;
      savedChat ??= Chat(
        id: currentUserId,
        title: 'Избранное',
        type: 'saved',
        avatar: '',
        participantId: currentUserId,
      );
      if (mounted) {
        context.read<ChatProvider>().preloadChat(
          savedChat.id,
          participantId: savedChat.participantId,
        );
        await Navigator.push(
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

    Chat? existing;
    for (final c in chatProvider.chats) {
      if (c.isChannel || c.isGroup) continue;
      if (c.participantId == targetUserId) {
        existing = c;
        break;
      }
      if (username != null &&
          username.isNotEmpty &&
          c.username != null &&
          c.username!.toLowerCase() == username.toLowerCase()) {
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
      if (mounted) {
        context.read<ChatProvider>().preloadChat(
          existing.id,
          participantId: existing.participantId,
          isChannel: existing.isChannel,
        );
        await Navigator.push(
          context,
          TelegramChatRoute(builder: (context) => ChatScreen(chat: existing!)),
        );
      }
      return;
    }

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
      if (mounted) {
        context.read<ChatProvider>().preloadChat(
          directChat.id,
          participantId: directChat.participantId,
        );
        await Navigator.push(
          context,
          TelegramChatRoute(builder: (context) => ChatScreen(chat: directChat)),
        );
      }
    } catch (_) {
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
      if (mounted) {
        context.read<ChatProvider>().preloadChat(
          directChat.id,
          participantId: directChat.participantId,
        );
        await Navigator.push(
          context,
          TelegramChatRoute(builder: (context) => ChatScreen(chat: directChat)),
        );
      }
    }
  }

  String _formatMessageTime(String rawTime) {
    if (rawTime.isEmpty) return '';
    try {
      final dt = DateTime.parse(rawTime).toLocal();
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final msgDay = DateTime(dt.year, dt.month, dt.day);
      final diffDays = today.difference(msgDay).inDays;

      if (diffDays == 0) {
        return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      } else if (diffDays == 1) {
        return 'Вчера';
      } else {
        const months = ['янв', 'фев', 'мар', 'апр', 'мая', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'];
        return '${dt.day} ${months[dt.month - 1]}';
      }
    } catch (_) {
      return '';
    }
  }

  Widget _buildHighlightedTitle(String title, String query, TextStyle baseStyle) {
    if (query.isEmpty) {
      return Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }
    final lowerTitle = title.toLowerCase();
    final lowerQuery = query.toLowerCase();
    final idx = lowerTitle.indexOf(lowerQuery);
    if (idx == -1) {
      return Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: baseStyle,
      );
    }

    final before = title.substring(0, idx);
    final match = title.substring(idx, idx + query.length);
    final after = title.substring(idx + query.length);

    return Text.rich(
      TextSpan(
        children: [
          if (before.isNotEmpty) TextSpan(text: before, style: baseStyle),
          TextSpan(
            text: match,
            style: baseStyle.copyWith(
              backgroundColor: const Color(0x38FFFFFF),
            ),
          ),
          if (after.isNotEmpty) TextSpan(text: after, style: baseStyle),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatProvider = context.watch<ChatProvider>();
    final auth = context.watch<AuthProvider>();
    final currentUserId = auth.currentUser?.id ?? 0;

    final filteredChats = _searchQuery.isEmpty
        ? chatProvider.chats
        : chatProvider.chats.where((c) {
            final q = _searchQuery.toLowerCase();
            return c.title.toLowerCase().contains(q) ||
                (c.username?.toLowerCase().contains(q) ?? false) ||
                c.lastMessageText.toLowerCase().contains(q);
          }).toList();

    // Exclude remote items already shown in local chats
    final localKeys = <String>{};
    for (final c in filteredChats) {
      if (c.isChannel) {
        localKeys.add('ch_${c.id}');
      } else if (c.isGroup) {
        localKeys.add('gr_${c.id}');
      } else if (c.participantId != null) {
        localKeys.add('u_${c.participantId}');
      }
    }
    final dedupedRemote = _remoteResults.where((item) => !localKeys.contains(_itemUniqueKey(item))).toList();

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _searchFocusNode.unfocus();
          FocusManager.instance.primaryFocus?.unfocus();
          SystemChannels.textInput.invokeMethod('TextInput.hide');
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Gradient Search Header Card (as in reference)
            Container(
              width: double.infinity,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF132231),
                    Color(0xFF0E1822),
                    Color(0xFF1A2530),
                  ],
                ),
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(40),
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 34),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Search input row (no "Сбросить" and no right icon)
                      Row(
                        children: [
                          GestureDetector(
                            onTap: _closeSearch,
                            behavior: HitTestBehavior.opaque,
                            child: const Padding(
                              padding: EdgeInsets.only(right: 10, top: 6, bottom: 6),
                              child: Icon(
                                Icons.arrow_back_ios_new_rounded,
                                color: Colors.white,
                                size: 20,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              height: 40,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              decoration: BoxDecoration(
                                color: const Color(0x1EFFFFFF),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.search_rounded,
                                    color: Color(0xFF9BA7B4),
                                    size: 19,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _searchController,
                                      focusNode: _searchFocusNode,
                                      autofocus: true,
                                      onChanged: _onSearchChanged,
                                      style: const TextStyle(
                                        fontFamily: AppTheme.fontText,
                                        color: Colors.white,
                                        fontSize: 15.5,
                                      ),
                                      cursorColor: Colors.white,
                                      decoration: const InputDecoration(
                                        hintText: 'Поиск...',
                                        hintStyle: TextStyle(
                                          fontFamily: AppTheme.fontText,
                                          color: Color(0xFF8E9AA6),
                                          fontSize: 15.5,
                                        ),
                                        border: InputBorder.none,
                                        isDense: true,
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                    ),
                                  ),
                                  if (_searchQuery.isNotEmpty)
                                    GestureDetector(
                                      onTap: () {
                                        _searchController.clear();
                                        _onSearchChanged('');
                                      },
                                      child: const Icon(
                                        Icons.close_rounded,
                                        color: Color(0xFF9BA7B4),
                                        size: 18,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 28),

                      // Headline "Что вы ищете?"
                      const Text(
                        'Что вы ищете?',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: -0.6,
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Recent searches header
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Недавний поиск',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                          if (_recentSearches.isNotEmpty)
                            GestureDetector(
                              onTap: _clearRecentSearches,
                              child: const Text(
                                'Очистить всё',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontText,
                                  fontSize: 13.5,
                                  color: Color(0xFF9BA7B4),
                                ),
                              ),
                            ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      // Horizontal recent avatars list
                      if (_recentSearches.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 18),
                          child: Text(
                            'Здесь появятся пользователи и каналы, которые вы искали',
                            style: TextStyle(
                              fontFamily: AppTheme.fontText,
                              fontSize: 13,
                              color: Color(0xFF8E9AA6),
                            ),
                          ),
                        )
                      else
                        SizedBox(
                          height: 88,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _recentSearches.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 18),
                            itemBuilder: (context, index) {
                              final item = _recentSearches[index];
                              final isChannel = item['is_channel'] == 1 ||
                                  item['is_channel'] == true ||
                                  item['type'] == 'channel';
                              final isGroup = item['is_group'] == 1 ||
                                  item['is_group'] == true ||
                                  item['type'] == 'group';
                              final isBot = item['is_bot'] == 1 ||
                                  item['is_bot'] == true ||
                                  item['type'] == 'bot';
                              final isSaved = item['is_saved'] == 1 ||
                                  item['is_saved'] == true ||
                                  item['type'] == 'saved';
                              final fName = item['first_name']?.toString() ?? '';
                              final lName = item['last_name']?.toString() ?? '';
                              final rawName = '$fName $lName'.trim();
                              final name = (isChannel || isGroup || isSaved)
                                  ? (item['title'] ?? item['name'] ?? fName).toString()
                                  : (rawName.isNotEmpty
                                      ? rawName
                                      : (item['title']?.toString() ?? item['username']?.toString() ?? 'Чат'));
                              final rawId = item['id'];
                              final itemId = rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
                              Chat? liveChat;
                              if (!isChannel && !isGroup && !isSaved && itemId != null) {
                                for (final c in chatProvider.chats) {
                                  if (!c.isChannel && !c.isGroup && !c.isSaved && (c.participantId ?? c.id) == itemId) {
                                    liveChat = c;
                                    break;
                                  }
                                }
                              }
                              final avatar = liveChat != null
                                  ? liveChat.avatar
                                  : (item['privacy_avatar'] == 'nobody' ? '' : (item['avatar'] ?? '').toString());

                              return GestureDetector(
                                onTap: () => _handleSelectSearchResult(item, chatProvider, currentUserId),
                                child: SizedBox(
                                  width: 64,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AvatarWidget(
                                        avatarUrl: avatar,
                                        title: name,
                                        size: 60,
                                        isChannel: isChannel,
                                        isGroup: isGroup,
                                        isBot: isBot,
                                        isSaved: isSaved,
                                        userId: (!isChannel && !isGroup && !isBot && !isSaved)
                                            ? itemId
                                            : null,
                                        verification: liveChat?.effectiveVerification ??
                                            (item['verification']?.toString() ?? 'none'),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontFamily: AppTheme.fontText,
                                          fontSize: 12.5,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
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

            // "Результаты поиска" Section Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
              child: Row(
                children: [
                  const Text(
                    'Результаты поиска',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  if (_isSearching) ...[
                    const SizedBox(width: 10),
                    const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.8,
                        color: Color(0xFF3B98FF),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // Search Results List
            Expanded(
              child: (filteredChats.isEmpty && dedupedRemote.isEmpty && !_isSearching)
                  ? Center(
                      child: Text(
                        _searchQuery.isEmpty ? 'Нет недавних чатов' : 'Ничего не найдено',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 14,
                          color: Color(0xFF8E8E93),
                        ),
                      ),
                    )
                  : ListView(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        ...filteredChats.map((chat) => _buildLocalChatResultTile(chat, chatProvider)),
                        ...dedupedRemote.map((item) => _buildRemoteResultTile(item, chatProvider, currentUserId)),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocalChatResultTile(Chat chat, ChatProvider chatProvider) {
    final isOnline = !chat.isGroup &&
        !chat.isChannel &&
        !chat.isBot &&
        !chat.isSaved &&
        !chat.isActivityHidden &&
        (chatProvider.isUserOnline(chat.participantId ?? chat.id) || chat.isOnline);
    final timeStr = _formatMessageTime(chat.lastMessageTime);
    final preview = chat.displayLastMessage.isNotEmpty
        ? chat.displayLastMessage.replaceAll('\n', ' ')
        : (chat.username != null && chat.username!.isNotEmpty ? '@${chat.username}' : '');

    return InkWell(
      onTap: () => _openLocalChat(chat),
      splashColor: const Color(0x0FFFFFFF),
      highlightColor: const Color(0x08FFFFFF),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            AvatarWidget(
              avatarUrl: chat.avatar,
              title: chat.title,
              size: 50,
              isOnline: isOnline,
              isSaved: chat.isSaved,
              isChannel: chat.isChannel,
              isGroup: chat.isGroup,
              isBot: chat.isBot,
              userId: (!chat.isChannel && !chat.isGroup && !chat.isBot && !chat.isSaved)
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
                      Expanded(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (!chat.isChannel && !chat.isGroup && chat.isVerified) ...[
                              VerificationBadge(verification: chat.effectiveVerification, size: 17),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: _buildHighlightedTitle(
                                chat.title,
                                _searchQuery,
                                const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                            if (chat.isChannel && chat.isVerified) ...[
                              const SizedBox(width: 4),
                              VerificationBadge(verification: chat.effectiveVerification, size: 17),
                            ],
                            if (!chat.isChannel && !chat.isGroup && !chat.isBot && chat.isPremium) ...[
                              const SizedBox(width: 4),
                              const PremiumBadge(size: 17),
                            ],
                          ],
                        ),
                      ),
                      if (timeStr.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          timeStr,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 12.5,
                            color: Color(0xFF8E8E93),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (preview.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 14,
                        color: Color(0xFF8E8E93),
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

  Widget _buildRemoteResultTile(
    Map<String, dynamic> item,
    ChatProvider chatProvider,
    int currentUserId,
  ) {
    final isChannel = item['is_channel'] == 1 || item['is_channel'] == true || item['type'] == 'channel';
    final isGroup = item['is_group'] == 1 || item['is_group'] == true || item['type'] == 'group';
    final uname = (item['username']?.toString() ?? '').toLowerCase();
    final isBot = item['is_bot'] == 1 || item['is_bot'] == true || item['type'] == 'bot' || uname == 'botfather';
    final fName = item['first_name']?.toString() ?? '';
    final lName = item['last_name']?.toString() ?? '';
    final rawName = '$fName $lName'.trim();
    final displayName = (isChannel || isGroup)
        ? (item['title'] ?? item['name'] ?? item['first_name'] ?? (isGroup ? 'Группа' : 'Канал')).toString()
        : (rawName.isNotEmpty ? rawName : (item['username']?.toString() ?? 'Пользователь'));
    final username = item['username']?.toString() ?? '';
    final isAvatarHidden = !isChannel && !isGroup && !isBot && item['privacy_avatar'] == 'nobody';
    final avatar = isAvatarHidden ? '' : (item['avatar'] ?? '').toString();
    final isActivityHidden = item['is_activity_hidden'] == true ||
        item['is_activity_hidden'] == 1 ||
        item['isActivityHidden'] == true ||
        item['privacy_last_seen'] == 'nobody';
    final isOnline = !isChannel &&
        !isGroup &&
        !isBot &&
        !isActivityHidden &&
        (item['is_online'] == 1 || item['is_online'] == true);
    final rawVerif = item['verification']?.toString() ?? item['channel_verification']?.toString();
    final verification = (rawVerif != null && rawVerif.isNotEmpty && rawVerif != 'none')
        ? rawVerif
        : (uname == 'revs' ? 'dev' : ((uname == 'portal' || uname == 'botfather') ? 'verified' : null));
    final isVerified = !isGroup && VerificationBadge.isVerified(verification);
    final isPremium = !isGroup && !isBot && (item['is_premium'] == true || item['is_premium'] == 1);
    final subCount = item['subscribers_count'] is int
        ? item['subscribers_count'] as int
        : int.tryParse(item['subscribers_count']?.toString() ?? '') ?? 0;

    String subtitle = username.isNotEmpty ? (username.startsWith('@') ? username : '@$username') : '';
    if (isGroup) {
      final mCount = item['members_count'] is int
          ? item['members_count'] as int
          : (int.tryParse(item['members_count']?.toString() ?? '') ?? 1);
      subtitle = '$subtitle • ${UserActivityHelper.formatMembers(mCount)}'.trim();
    } else if (isBot) {
      subtitle = '$subtitle • бот'.trim();
    } else if (isChannel && subCount > 0) {
      subtitle = '$subtitle • ${UserActivityHelper.formatSubscribers(subCount)}'.trim();
    }

    return InkWell(
      onTap: () => _handleSelectSearchResult(item, chatProvider, currentUserId),
      splashColor: const Color(0x0FFFFFFF),
      highlightColor: const Color(0x08FFFFFF),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            AvatarWidget(
              avatarUrl: avatar,
              title: displayName,
              size: 50,
              isOnline: isOnline,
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
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (!isChannel && !isGroup && isVerified) ...[
                        VerificationBadge(verification: verification, size: 17),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: _buildHighlightedTitle(
                          displayName,
                          _searchQuery,
                          const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (isChannel && isVerified) ...[
                        const SizedBox(width: 4),
                        VerificationBadge(verification: verification, size: 17),
                      ],
                      if (!isChannel && !isGroup && !isBot && isPremium) ...[
                        const SizedBox(width: 4),
                        const PremiumBadge(size: 17),
                      ],
                    ],
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 13.5,
                        color: Color(0xFF3B98FF),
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
}

