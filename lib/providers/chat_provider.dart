import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/constants.dart';
import '../models/chat.dart';
import '../models/message.dart';
import '../models/message_reaction.dart';
import '../models/user.dart';
import '../models/user_gift.dart';
import '../data/database_helper.dart';
import '../data/secure_storage_service.dart';
import '../services/api_service.dart';
import '../services/media_cache_service.dart';
import '../services/photo_upload_tracker.dart';
import '../services/websocket_service.dart';

class ChatProvider with ChangeNotifier {
  List<Chat> _chats = [];
  final Map<int, List<Message>> _messagesByChat = {};
  int? _activeChatId;
  int? _activeChatParticipantId;
  bool _isLoading = false;
  bool _isSyncing = false;
  String? _syncError;

  // Realtime typing status: {chatId: Set of userIds}
  final Map<int, Set<int>> _typingUsers = {};
  // Realtime presence: {userId: bool}
  final Map<int, bool> _userPresence = {};
  // Realtime pinned message per chat: {chatId: Message?}
  final Map<int, Message?> _pinnedMessages = {};
  // Realtime message reactions: {messageId: List<MessageReaction>}
  final Map<int, List<MessageReaction>> _reactionsByMessage = {};
  final Set<int> _pendingReactionToggles = {};
  final Set<int> _archivedChatIds = {};
  final Set<int> _mutedChatIds = {};
  bool _chatFlagsLoaded = false;

  StreamSubscription? _wsSubscription;
  Future<void>? _ongoingSync;
  Timer? _backgroundSyncTimer;
  Function(User)? _onUserLoadedCallback;

  List<Chat> get chats => _chats;
  List<Chat> get archivedChats =>
      _chats.where((c) => _archivedChatIds.contains(c.id)).toList();
  List<Chat> get unarchivedChats =>
      _chats.where((c) => !_archivedChatIds.contains(c.id)).toList();
  bool isChatArchived(int chatId) => _archivedChatIds.contains(chatId);
  bool isChatMuted(int chatId) => _mutedChatIds.contains(chatId);
  int? get activeChatId => _activeChatId;
  int? get activeChatParticipantId => _activeChatParticipantId;
  bool get isLoading => _isLoading;
  bool get isSyncing => _isSyncing;
  String? get syncError => _syncError;

  Message? getPinnedMessage(int chatId) => _pinnedMessages[chatId];
  List<MessageReaction> getMessageReactions(int messageId) => _reactionsByMessage[messageId] ?? [];

  List<Message> getMessagesForChat(int chatId, {int? participantId}) {
    return _messagesByChat[chatId] ?? [];
  }

  List<Message> get activeMessages {
    if (_activeChatId == null) return [];
    return getMessagesForChat(_activeChatId!, participantId: _activeChatParticipantId);
  }

  bool isUserTyping(int chatId) {
    return (_typingUsers[chatId]?.isNotEmpty) ?? false;
  }

  bool isUserOnline(int userId) {
    for (final c in _chats) {
      if (!c.isChannel && !c.isGroup && (c.participantId == userId || c.id == userId)) {
        if (c.isBlockedBy || c.isLongTimeAgo || c.isActivityHidden) {
          return false;
        }
        break;
      }
    }
    return _userPresence[userId] ?? false;
  }

  void setUserBlocked(int userId, bool isBlocked) {
    bool changed = false;
    for (int i = 0; i < _chats.length; i++) {
      if (!_chats[i].isChannel && !_chats[i].isGroup && (_chats[i].participantId == userId || _chats[i].id == userId)) {
        final updated = _chats[i].copyWith(isBlocked: isBlocked);
        _chats[i] = updated;
        DatabaseHelper.instance.insertChat(updated);
        changed = true;
      }
    }
    if (changed) notifyListeners();
  }

  void init({Function(User)? onUserLoaded}) {
    _onUserLoadedCallback = onUserLoaded;
    _loadChatFlags();
    _listenToWebSocket();
    WebSocketService.instance.ensureConnected();
    _startBackgroundSyncTimer();
    loadLocalData(onUserLoaded: onUserLoaded);
  }

  void _startBackgroundSyncTimer() {
    _backgroundSyncTimer?.cancel();
    _backgroundSyncTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      WebSocketService.instance.ensureConnected();
      if (!_isSyncing) {
        syncBootstrap(silent: true, onUserLoaded: _onUserLoadedCallback);
      }
    });
  }

  void _listenToWebSocket() {
    _wsSubscription?.cancel();
    _wsSubscription = WebSocketService.instance.events.listen((event) {
      _handleWebSocketEvent(event);
    });
  }

  Future<void> loadLocalData({Function(User)? onUserLoaded}) async {
    _isLoading = true;
    notifyListeners();

    try {
      _chats = await DatabaseHelper.instance.getChats();
    } catch (e) {
      debugPrint('Error loading local chats: $e');
    }

    // If local chats are empty (e.g. freshly logged in account), keep _isLoading = true
    // until syncBootstrap completes so "Нет активных чатов" is not prematurely displayed!
    if (_chats.isNotEmpty) {
      _isLoading = false;
      notifyListeners();
    }

    // Запускаем фоновый Fast Sync Bootstrap
    await syncBootstrap(onUserLoaded: onUserLoaded);

    _isLoading = false;
    notifyListeners();
  }

  Future<void> syncBootstrap({Function(User)? onUserLoaded, bool silent = false}) {
    if (_isSyncing && _ongoingSync != null) {
      return _ongoingSync!;
    }
    _ongoingSync = _executeSyncBootstrap(
      onUserLoaded: onUserLoaded ?? _onUserLoadedCallback,
      silent: silent,
    );
    return _ongoingSync!;
  }

  Future<void> _executeSyncBootstrap({Function(User)? onUserLoaded, bool silent = false}) async {
    _isSyncing = true;
    _syncError = null;
    if (!silent) {
      notifyListeners();
    }

    try {
      final data = await ApiService.instance.getBootstrap();
      if (data['success'] == true) {
        final userData = data['user'];
        final chatsData = data['chats'] as List? ?? [];
        final messagesData = data['recent_messages'] as Map<String, dynamic>? ?? {};

        if (userData != null && userData is Map<String, dynamic>) {
          final user = User.fromJson(userData);
          if (user.id > 0) {
            await DatabaseHelper.setActiveUserId(user.id);
          }
          if (onUserLoaded != null) {
            onUserLoaded(user);
          }
        }

        // 1. Immediately hydrate in-memory chats so UI updates instantly without waiting for SQLite
        if (chatsData.isNotEmpty) {
          final inMemoryChats = chatsData
              .whereType<Map<String, dynamic>>()
              .map((m) => Chat.fromJson(m))
              .where((c) => !c.isSaved)
              .toList();
          if (inMemoryChats.isNotEmpty) {
            _chats = inMemoryChats;
            _isLoading = false;
            notifyListeners();
          }
        }

        // 2. Сохраняем в SQLite в одной быстрой транзакции
        await DatabaseHelper.instance.saveBootstrap(
          user: userData is Map<String, dynamic> ? userData : {},
          chats: chatsData,
          recentMessages: messagesData,
          activeChatId: _activeChatId,
        );

        // 3. Перезагружаем список чатов из локальной БД
        final localRefreshed = await DatabaseHelper.instance.getChats();
        if (localRefreshed.isNotEmpty || _chats.isEmpty) {
          _chats = localRefreshed;
        }

        // Если активен какой-то чат, перезагружаем его сообщения
        if (_activeChatId != null) {
          final refreshed = await DatabaseHelper.instance.getMessages(
            _activeChatId!,
          );
          _messagesByChat[_activeChatId!] = refreshed;
        }
      }
    } catch (e) {
      debugPrint('Bootstrap sync error: $e');
      _syncError = e.toString();
    } finally {
      _isSyncing = false;
      _isLoading = false;
      _ongoingSync = null;
      notifyListeners();
    }
  }

  Future<void> switchAccountData({Function(User)? onUserLoaded}) async {
    _chats.clear();
    _messagesByChat.clear();
    _activeChatId = null;
    _activeChatParticipantId = null;
    _typingUsers.clear();
    _pinnedMessages.clear();
    _isLoading = true;
    notifyListeners();

    // 1. Синхронизируем бутстрап с сервера для целевого аккаунта.
    // Бутстрап очистит из локальной БД чужие чаты и сохранит актуальные закрепы
    try {
      await syncBootstrap(onUserLoaded: onUserLoaded);
    } catch (e) {
      debugPrint('Sync bootstrap error during account switch: $e');
    }

    // 2. Загружаем актуальные чаты из изолированной локальной БД аккаунта
    try {
      _chats = await DatabaseHelper.instance.getChats();
    } catch (e) {
      debugPrint('Error loading local chats: $e');
    }

    _isLoading = false;
    notifyListeners();
  }

  /// Preloads chat messages from SQLite into memory for instantaneous 0 ms opening
  Future<void> preloadChat(int chatId, {int? participantId, bool isChannel = false}) async {
    if (_messagesByChat.containsKey(chatId) && _messagesByChat[chatId]!.isNotEmpty) {
      return;
    }
    try {
      final localMsgs = await DatabaseHelper.instance.getMessages(
        chatId,
        isChannel: isChannel,
      );
      _messagesByChat[chatId] = localMsgs;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> openChat(int chatId, {int? participantId, bool isChannel = false}) async {
    final currentUserId = await SecureStorageService.instance.getCurrentUserId() ?? 0;
    _activeChatId = chatId;
    _activeChatParticipantId = isChannel ? null : participantId;

    // Сбросить непрочитанные локально в БД и в UI (только для входящих!)
    await DatabaseHelper.instance.resetUnread(chatId, currentUserId: currentUserId);
    final chatIdx = _chats.indexWhere(
      (c) => isChannel
          ? (c.isChannel && c.id == chatId)
          : (!c.isChannel && (c.id == chatId || (participantId != null && c.participantId == participantId))),
    );
    if (chatIdx != -1) {
      _chats[chatIdx] = _chats[chatIdx].copyWith(unreadCount: 0);
    }
    notifyListeners();

    // Оповещаем бэкенд и WebSocket о прочтении сообщений в чате
    ApiService.instance.markChatAsRead(chatId);
    WebSocketService.instance.markChatAsRead(chatId);
    if (!isChannel && participantId != null && participantId != chatId) {
      ApiService.instance.markChatAsRead(participantId);
      WebSocketService.instance.markChatAsRead(participantId);
    }

    if (chatIdx != -1) {
      // Актуализируем статус пользователя (онлайн/был недавно)
      final chat = _chats[chatIdx];
      final targetPId = isChannel ? null : (participantId ?? chat.participantId);
      if (!chat.isChannel && !chat.isSaved) {
        final targetId = targetPId ?? chat.id;
        ApiService.instance.getUserProfile(targetId).then((data) {
          if (data != null) {
            final isOnline = data['is_online'] == true || data['is_online'] == 1;
            final lastSeen = data['last_seen']?.toString();
            final pId = data['id'] is int ? data['id'] as int : targetId;
            final verif = data['verification']?.toString();
            final isPrem = data['is_premium'] == true || data['is_premium'] == 1;
            updatePresence(
              userId: pId,
              chatId: chatId,
              isOnline: isOnline,
              lastSeen: lastSeen,
              verification: verif,
              isPremium: isPrem,
            );
          }
        }).catchError((_) {});
      } else if (chat.isChannel) {
        ApiService.instance.getChannel(chatId).then((data) {
          if (data != null) {
            final verif = data['verification']?.toString();
            final title = data['title']?.toString();
            final avatar = (data['avatar_url'] ?? data['avatar'])?.toString();
            final username = data['username']?.toString();
            final subscribersCount = data['subscribers_count'] is int
                ? data['subscribers_count'] as int
                : int.tryParse(data['subscribers_count']?.toString() ?? '');

            final idx = _chats.indexWhere((c) => c.isChannel && c.id == chatId);
            if (idx != -1) {
              _chats[idx] = _chats[idx].copyWith(
                title: (title != null && title.isNotEmpty) ? title : _chats[idx].title,
                avatar: (avatar != null && avatar.isNotEmpty) ? avatar : _chats[idx].avatar,
                username: (username != null && username.isNotEmpty) ? username : _chats[idx].username,
                verification: (verif != null && verif.isNotEmpty && verif != 'none') ? verif : _chats[idx].verification,
                subscribersCount: subscribersCount ?? _chats[idx].subscribersCount,
              );
              notifyListeners();
            }
          }
        }).catchError((_) {});
      }
    }

    // Загружаем сообщения из SQLite (локальный кэш)
    final localMsgs = await DatabaseHelper.instance.getMessages(
      chatId,
      isChannel: isChannel,
    );
    _messagesByChat[chatId] = localMsgs;
    notifyListeners();

    // Загружаем закрепленное сообщение
    loadPinnedMessage(chatId);
    // Загружаем реакции к сообщениям
    loadReactionsForChat(
      chatId,
      messageIds: localMsgs.map((m) => m.id).toList(),
    );

    // Загружаем актуальную историю с сервера
    try {
      final remoteMsgs = await ApiService.instance.getChatHistory(chatId, isChannel: isChannel);
      if (remoteMsgs.isNotEmpty) {
        await DatabaseHelper.instance.clearChatMessages(chatId);
        final List<Message> msgObjects = [];
        for (final m in remoteMsgs) {
          final mId = m['id'] is int ? m['id'] as int : int.tryParse(m['id']?.toString() ?? '') ?? 0;
          if (mId > 0 && m['reactions'] is List) {
            final rList = (m['reactions'] as List)
                .map((r) => MessageReaction.fromMap(r as Map<String, dynamic>, fallbackChatId: chatId))
                .toList();
            _reactionsByMessage[mId] = rList;
            await DatabaseHelper.instance.replaceReactionsForMessage(mId, rList);
          }
          final msgObj = Message.fromJson(m, fallbackChatId: chatId);
          msgObjects.add(msgObj);
          final trimmedText = msgObj.text.trim();
          if (trimmedText.startsWith('[PORTAL_GIFT]:') ||
              (trimmedText.startsWith('{') && trimmedText.contains('"type":"gift_card"'))) {
            try {
              final jsonStr = trimmedText.startsWith('[PORTAL_GIFT]:')
                  ? trimmedText.substring('[PORTAL_GIFT]:'.length).trim()
                  : trimmedText;
              final map = jsonDecode(jsonStr) as Map<String, dynamic>;
              final rId = map['recipientId'] is int
                  ? map['recipientId'] as int
                  : (int.tryParse(map['recipientId']?.toString() ?? '') ?? chatId);
              final gift = UserGift.fromJson(map, fallbackUserId: rId);
              await DatabaseHelper.instance.insertUserGift(gift);
            } catch (_) {}
          }
        }
        await DatabaseHelper.instance.insertMessages(msgObjects);
        final refreshedMsgs = await DatabaseHelper.instance.getMessages(
          chatId,
          isChannel: isChannel,
        );
        _messagesByChat[chatId] = refreshedMsgs;
        loadReactionsForChat(
          chatId,
          messageIds: refreshedMsgs.map((m) => m.id).toList(),
        );
        for (final m in refreshedMsgs) {
          if (m.text.contains('[PORTAL_PHOTO]:')) {
            MediaCacheService.instance.precacheMessagePhotos(m.text);
          }
        }
        await DatabaseHelper.instance.resetUnread(chatId, currentUserId: currentUserId);
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> updatePresence({
    required int userId,
    int? chatId,
    required bool isOnline,
    String? lastSeen,
    String? verification,
    bool? isPremium,
  }) async {
    _userPresence[userId] = isOnline;
    if (chatId != null) {
      _userPresence[chatId] = isOnline;
    }

    // 1. Сохраняем в SQLite
    await DatabaseHelper.instance.updateUserPresence(
      userId: userId,
      isOnline: isOnline,
      lastSeen: lastSeen,
    );

    if (verification != null && verification.isNotEmpty && verification != 'none') {
      if (chatId != null) {
        await DatabaseHelper.instance.updateChatVerification(
          chatId: chatId,
          verification: verification,
          isPremium: isPremium,
        );
      }
    }

    // 2. Обновляем в локальном списке чатов (только для обычных чатов, не каналов!)
    bool changed = false;
    for (int i = 0; i < _chats.length; i++) {
      if (!_chats[i].isChannel && (_chats[i].participantId == userId || (chatId != null && _chats[i].id == chatId))) {
        final cleanVerif = (verification != null && verification.isNotEmpty && verification != 'none')
            ? verification
            : _chats[i].verification;
        _chats[i] = _chats[i].copyWith(
          isOnline: isOnline,
          lastSeen: lastSeen ?? _chats[i].lastSeen,
          participantId: userId,
          verification: cleanVerif,
          isPremium: isPremium ?? _chats[i].isPremium,
        );
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  Future<void> updateChatVerification({
    required int chatId,
    required String verification,
    bool? isPremium,
  }) async {
    await DatabaseHelper.instance.updateChatVerification(
      chatId: chatId,
      verification: verification,
      isPremium: isPremium,
    );

    bool changed = false;
    for (int i = 0; i < _chats.length; i++) {
      if (_chats[i].id == chatId) {
        _chats[i] = _chats[i].copyWith(
          verification: verification,
          isPremium: isPremium ?? _chats[i].isPremium,
        );
        changed = true;
      }
    }
    if (changed) {
      notifyListeners();
    }
  }

  void closeChat({int? chatId}) {
    if (chatId != null && _activeChatId != null && _activeChatId != chatId) {
      return;
    }
    _activeChatId = null;
    _activeChatParticipantId = null;
    notifyListeners();
  }

  Future<Map<String, dynamic>> giftArtifactToChannel(int chatId) async {
    final res = await ApiService.instance.giftArtifactToChannel(chatId);
    if (res['success'] == true) {
      final newArtifacts = res['channelArtifacts'] is int
          ? res['channelArtifacts'] as int
          : int.tryParse(res['channelArtifacts']?.toString() ?? '');
      if (newArtifacts != null) {
        final idx = _chats.indexWhere((c) => c.id == chatId);
        if (idx != -1) {
          _chats[idx] = _chats[idx].copyWith(artifacts: newArtifacts);
          notifyListeners();
        }
      }
    }
    return res;
  }

  Future<void> loadPinnedMessage(int chatId) async {
    try {
      final res = await ApiService.instance.getPinnedMessage(chatId);
      if (res != null && res['pinnedMessage'] != null) {
        _pinnedMessages[chatId] = Message.fromJson(res['pinnedMessage'] as Map<String, dynamic>);
      } else {
        _pinnedMessages.remove(chatId);
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> togglePinMessage(int chatId, int messageId) async {
    try {
      final res = await ApiService.instance.togglePinMessage(chatId, messageId);
      if (res != null && res['success'] == true) {
        if (res['isPinned'] == true && res['pinnedMessage'] != null) {
          _pinnedMessages[chatId] = Message.fromJson(res['pinnedMessage'] as Map<String, dynamic>);
        } else {
          _pinnedMessages.remove(chatId);
        }
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Failed to toggle pin message: $e');
    }
  }

  Future<void> unpinMessage(int chatId) async {
    try {
      await ApiService.instance.togglePinMessage(chatId, null);
      _pinnedMessages.remove(chatId);
      notifyListeners();
    } catch (_) {}
  }

  // ===========================================================================
  // MESSAGE REACTIONS
  // ===========================================================================

  Future<void> loadReactionsForChat(int chatId, {int? alternateChatId, List<int>? messageIds}) async {
    try {
      final list = await DatabaseHelper.instance.getReactionsForChat(
        chatId,
        alternateChatId: alternateChatId,
        messageIds: messageIds,
      );
      final grouped = <int, List<MessageReaction>>{};
      for (final r in list) {
        grouped.putIfAbsent(r.messageId, () => []).add(r);
      }
      for (final entry in grouped.entries) {
        _reactionsByMessage[entry.key] = entry.value;
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> toggleReaction(
    int chatId,
    int messageId,
    String emoji, {
    required int userId,
    required String userName,
    required String userAvatar,
  }) async {
    if (_pendingReactionToggles.contains(messageId)) return;
    _pendingReactionToggles.add(messageId);

    try {
      // 1. Оптимистичное обновление UI
      final existingList = List<MessageReaction>.from(_reactionsByMessage[messageId] ?? []);
      final existingIndex = existingList.indexWhere((r) => r.userId == userId);

      if (existingIndex != -1) {
        if (existingList[existingIndex].emoji == emoji) {
          // Та же реакция — снимаем её (toggle off)
          existingList.removeAt(existingIndex);
          await DatabaseHelper.instance.removeReaction(messageId, userId);
        } else {
          // Другая реакция — заменяем
          final updated = MessageReaction(
            id: existingList[existingIndex].id,
            messageId: messageId,
            chatId: chatId,
            userId: userId,
            emoji: emoji,
            userName: userName,
            userAvatar: userAvatar,
            createdAt: DateTime.now().toIso8601String(),
          );
          existingList[existingIndex] = updated;
          await DatabaseHelper.instance.saveReaction(updated);
        }
      } else {
        // Новая реакция — добавляем
        final created = MessageReaction(
          messageId: messageId,
          chatId: chatId,
          userId: userId,
          emoji: emoji,
          userName: userName,
          userAvatar: userAvatar,
          createdAt: DateTime.now().toIso8601String(),
        );
        existingList.add(created);
        await DatabaseHelper.instance.saveReaction(created);
      }

      _reactionsByMessage[messageId] = existingList;
      notifyListeners();

      // 2. Отправка строго один раз через REST API
      // Бэкенд в server.js выполняет toggleMessageReaction и сам рассылает
      // WebSocket-событие message_reaction_updated всем участникам чата!
      final serverReactions = await ApiService.instance.toggleReaction(messageId, emoji);
      if (serverReactions != null) {
        _reactionsByMessage[messageId] = serverReactions;
        await DatabaseHelper.instance.replaceReactionsForMessage(messageId, serverReactions);
        notifyListeners();
      }
    } catch (e) {
      debugPrint('toggleReaction error: $e');
    } finally {
      _pendingReactionToggles.remove(messageId);
    }
  }

  Future<void> editMessage(int chatId, int messageId, String newText) async {
    final trimmed = newText.trim();
    if (trimmed.isEmpty) return;

    // 1. Оптимистично обновляем в памяти
    if (_messagesByChat.containsKey(chatId)) {
      final list = _messagesByChat[chatId]!;
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx != -1) {
        list[idx] = list[idx].copyWith(text: trimmed, isEdited: true);
      }
    }
    if (_pinnedMessages[chatId]?.id == messageId) {
      _pinnedMessages[chatId] = _pinnedMessages[chatId]!.copyWith(text: trimmed, isEdited: true);
    }
    notifyListeners();

    // 2. Локальная база данных
    await DatabaseHelper.instance.editMessage(messageId, trimmed);

    // 3. Синхронизация через WebSocket и REST
    WebSocketService.instance.editMessage(messageId, trimmed);
    await ApiService.instance.editMessage(messageId, trimmed);
  }

  Future<void> deleteMessage(int chatId, int messageId) async {
    // 1. Оптимистично удаляем из памяти
    if (_messagesByChat.containsKey(chatId)) {
      _messagesByChat[chatId]?.removeWhere((m) => m.id == messageId);
    }
    if (_pinnedMessages[chatId]?.id == messageId) {
      _pinnedMessages.remove(chatId);
    }
    notifyListeners();

    // 2. Уведомляем по WS и REST
    WebSocketService.instance.deleteMessage(chatId, messageId);
    await ApiService.instance.deleteMessage(messageId);
    await DatabaseHelper.instance.deleteMessage(messageId);
  }

  final Map<int, int> _reconciledMsgIds = {};

  int resolveMessageId(int id) => _reconciledMsgIds[id] ?? id;

  Future<int?> sendMessage(int chatId, String text, {int? replyToMessageId, int? knownUserId}) async {
    if (text.trim().isEmpty) return null;

    final currentUserId = knownUserId ?? await SecureStorageService.instance.getCurrentUserId() ?? 0;
    final tempId = -DateTime.now().millisecondsSinceEpoch; // отрицательный ID для pending
    final nowIso = DateTime.now().toIso8601String();

    final optimisticMsg = Message(
      id: tempId,
      chatId: chatId,
      senderId: currentUserId,
      text: text.trim(),
      replyToMessageId: replyToMessageId,
      createdAt: nowIso,
      isRead: false,
      isPending: true,
    );

    // 1. Оптимистично добавляем в список сообщений
    if (!_messagesByChat.containsKey(chatId)) {
      _messagesByChat[chatId] = [];
    }
    _messagesByChat[chatId]!.add(optimisticMsg);

    // 2. Обновляем превью в списке чатов
    _updateChatPreview(chatId, text.trim(), nowIso);
    notifyListeners();

    // 3. Отправляем на бэкенд через REST
    try {
      final res = await ApiService.instance.sendMessage(chatId, text.trim(), replyToMessageId: replyToMessageId);
      if (res['success'] == true && res['message'] != null) {
        final serverMsg = Message.fromJson(res['message'] as Map<String, dynamic>, fallbackChatId: chatId);
        _reconciledMsgIds[tempId] = serverMsg.id;
        _reconcileServerMessage(chatId, tempId, serverMsg);
        await DatabaseHelper.instance.insertMessage(serverMsg);
      }
    } catch (e) {
      debugPrint('Failed to send message: $e');
      // Помечаем ошибку отправки если нужно
      final list = _messagesByChat[chatId];
      if (list != null) {
        final idx = list.indexWhere((m) => m.id == tempId);
        if (idx != -1) {
          list[idx] = list[idx].copyWith(isPending: false);
        }
      }
    }

    notifyListeners();
    return tempId;
  }

  void _deduplicateMessages(List<Message> list) {
    final seenIds = <int>{};
    final seenGiftDbIds = <dynamic>{};
    list.removeWhere((m) {
      if (m.id > 0) {
        if (seenIds.contains(m.id)) {
          return true;
        }
        seenIds.add(m.id);
      }
      final trimmed = m.text.trim();
      if (trimmed.startsWith('[PORTAL_GIFT]:')) {
        try {
          final jsonStr = trimmed.substring('[PORTAL_GIFT]:'.length).trim();
          final map = jsonDecode(jsonStr);
          if (map is Map && map['giftDbId'] != null) {
            final isTransfer = map['isTransfer'] == true;
            if (!isTransfer) {
              final gId = map['giftDbId'];
              if (seenGiftDbIds.contains(gId)) {
                return true;
              }
              seenGiftDbIds.add(gId);
            }
          }
        } catch (_) {}
      }
      return false;
    });
  }

  Future<void> handleIncomingGiftMessage(int chatId, Message msg) async {
    await DatabaseHelper.instance.insertMessage(msg);
    final activeKey = _activeChatId ?? chatId;
    final list = _messagesByChat[activeKey] ?? [];
    if (!list.any((m) => m.id == msg.id)) {
      list.add(msg);
      _deduplicateMessages(list);
      _messagesByChat[activeKey] = list;
      if (chatId != activeKey) {
        _messagesByChat[chatId] = list;
      }
      await DatabaseHelper.instance.updateChatLastMessage(
        msg.chatId,
        msg.text,
        msg.createdAt,
        unreadDelta: 0,
      );
      _chats = await DatabaseHelper.instance.getChats();
      notifyListeners();
    }
  }

  void _reconcileServerMessage(int chatId, int tempId, Message serverMsg) {
    final list = _messagesByChat[chatId];
    if (list != null) {
      final alreadyPresent = list.any((m) => m.id == serverMsg.id);
      if (alreadyPresent) {
        list.removeWhere((m) => m.id == tempId);
      } else {
        final idx = list.indexWhere((m) => m.id == tempId);
        if (idx != -1) {
          list[idx] = serverMsg;
        } else {
          list.add(serverMsg);
        }
      }
      _deduplicateMessages(list);
    }
  }

  void cancelPendingMessage(int chatId, int messageId) {
    final list = _messagesByChat[chatId];
    if (list != null) {
      list.removeWhere((m) => m.id == messageId);
      notifyListeners();
    }
  }

  Future<void> sendPhotoMessage(
    int chatId, {
    required List<File> files,
    required String caption,
    int? replyToMessageId,
  }) async {
    if (files.isEmpty) return;

    final currentUserId = await SecureStorageService.instance.getCurrentUserId() ?? 0;
    final tempId = -DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toIso8601String();

    final localPaths = files.map((f) => f.path).toList();
    for (final path in localPaths) {
      PhotoUploadTracker.instance.startUpload(path);
    }
    final optimisticPayload = '[PORTAL_PHOTO]:${jsonEncode({
      'url': localPaths.first,
      'urls': localPaths,
      'caption': caption,
    })}';

    final optimisticMsg = Message(
      id: tempId,
      chatId: chatId,
      senderId: currentUserId,
      text: optimisticPayload,
      replyToMessageId: replyToMessageId,
      createdAt: nowIso,
      isRead: false,
      isPending: true,
    );

    if (!_messagesByChat.containsKey(chatId)) {
      _messagesByChat[chatId] = [];
    }
    _messagesByChat[chatId]!.add(optimisticMsg);
    _updateChatPreview(chatId, '📷 Фотография', nowIso);
    notifyListeners();

    try {
      final List<String> uploadedUrls = [];
      for (final file in files) {
        final uploadedUrl = await ApiService.instance.uploadPhoto(
          file,
          onProgress: (p) => PhotoUploadTracker.instance.updateProgress(file.path, p),
        );
        if (uploadedUrl.isNotEmpty) {
          uploadedUrls.add(uploadedUrl);
          final fullRemoteUrl = AppConstants.formatMediaUrl(uploadedUrl);
          PhotoUploadTracker.instance.registerRemoteUrl(file.path, fullRemoteUrl);
          PhotoUploadTracker.instance.markDone(file.path);
          file.readAsBytes().then((bytes) {
            MediaCacheService.instance.cacheManager.putFile(fullRemoteUrl, bytes);
          }).catchError((_) {});
        }
      }

      if (uploadedUrls.isEmpty) throw Exception('Не удалось загрузить фотографии');

      final serverPayload = '[PORTAL_PHOTO]:${jsonEncode({
        'url': uploadedUrls.first,
        'urls': uploadedUrls,
        'caption': caption,
      })}';

      final res = await ApiService.instance.sendMessage(
        chatId,
        serverPayload,
        replyToMessageId: replyToMessageId,
      );

      if (res['success'] == true && res['message'] != null) {
        final serverMsg = Message.fromJson(res['message'] as Map<String, dynamic>, fallbackChatId: chatId);
        PhotoUploadTracker.instance.markServerIdReconciled(serverMsg.id);
        _reconcileServerMessage(chatId, tempId, serverMsg);
        await DatabaseHelper.instance.insertMessage(serverMsg);
      }
    } catch (e) {
      debugPrint('Failed to send photo message: $e');
      for (final path in localPaths) {
        PhotoUploadTracker.instance.cancel(path);
      }
      final list = _messagesByChat[chatId];
      if (list != null) {
        final idx = list.indexWhere((m) => m.id == tempId);
        if (idx != -1) {
          list[idx] = list[idx].copyWith(isPending: false);
        }
      }
    } finally {
      notifyListeners();
    }
  }

  Future<void> sendVoiceMessage(
    int chatId, {
    required File voiceFile,
    required int durationSec,
    List<int>? waveform,
    int? replyToMessageId,
  }) async {
    final currentUserId = await SecureStorageService.instance.getCurrentUserId() ?? 0;
    final tempId = -DateTime.now().millisecondsSinceEpoch;
    final nowIso = DateTime.now().toIso8601String();

    final optimisticPayload = '[PORTAL_VOICE]:${jsonEncode({
      'url': voiceFile.path,
      'localPath': voiceFile.path,
      'duration': durationSec,
      if (waveform != null && waveform.isNotEmpty) 'waveform': waveform,
    })}';

    final optimisticMsg = Message(
      id: tempId,
      chatId: chatId,
      senderId: currentUserId,
      text: optimisticPayload,
      replyToMessageId: replyToMessageId,
      createdAt: nowIso,
      isRead: false,
      isPending: true,
    );

    if (!_messagesByChat.containsKey(chatId)) {
      _messagesByChat[chatId] = [];
    }
    _messagesByChat[chatId]!.add(optimisticMsg);
    _updateChatPreview(chatId, '🎤 Голосовое сообщение', nowIso);
    notifyListeners();

    try {
      final uploadedUrl = await ApiService.instance.uploadVoice(voiceFile);
      final serverPayload = '[PORTAL_VOICE]:${jsonEncode({
        'url': uploadedUrl,
        'duration': durationSec,
        if (waveform != null && waveform.isNotEmpty) 'waveform': waveform,
      })}';

      final res = await ApiService.instance.sendMessage(
        chatId,
        serverPayload,
        replyToMessageId: replyToMessageId,
      );

      if (res['success'] == true && res['message'] != null) {
        final serverMsg = Message.fromJson(res['message'] as Map<String, dynamic>, fallbackChatId: chatId);
        _reconcileServerMessage(chatId, tempId, serverMsg);
        await DatabaseHelper.instance.insertMessage(serverMsg);
      }
    } catch (e) {
      debugPrint('Failed to send voice message: $e');
      final list = _messagesByChat[chatId];
      if (list != null) {
        final idx = list.indexWhere((m) => m.id == tempId);
        if (idx != -1) {
          list[idx] = list[idx].copyWith(isPending: false);
        }
      }
    } finally {
      notifyListeners();
    }
  }

  Future<void> addOrUpdateChat(Chat chat) async {
    final currentUserId = await SecureStorageService.instance.getCurrentUserId() ?? 0;
    Chat normalized = chat;

    final isSelfChat = !chat.isChannel && (
      chat.isSaved ||
      (currentUserId > 0 && chat.participantId != null && chat.participantId == currentUserId && chat.isSaved)
    );

    if (isSelfChat) {
      normalized = chat.copyWith(
        title: 'Избранное',
        type: 'saved',
        avatar: '',
      );
      // Если Избранное уже есть в списке, заменяем его
      final savedIdx = _chats.indexWhere((c) => c.isSaved);
      if (savedIdx != -1) {
        _chats[savedIdx] = normalized;
        _sortChats();
        await DatabaseHelper.instance.insertChat(normalized);
        notifyListeners();
        return;
      }
    }

    final idx = _chats.indexWhere((c) => c.isChannel == normalized.isChannel && c.id == normalized.id);
    if (idx != -1) {
      _chats[idx] = normalized;
    } else {
      _chats.insert(0, normalized);
    }
    _sortChats();
    await DatabaseHelper.instance.insertChat(normalized);
    notifyListeners();
  }

  Future<bool> togglePinChat(int chatId, bool isPremium) async {
    final idx = _chats.indexWhere((c) => c.id == chatId);
    if (idx == -1) return false;

    final chat = _chats[idx];
    final willPin = !chat.isPinned;

    if (willPin) {
      final currentPinnedCount = _chats.where((c) => c.isPinned).length;
      final maxPins = isPremium ? 10 : 3;
      if (currentPinnedCount >= maxPins) {
        return false;
      }
    }

    _chats[idx] = chat.copyWith(isPinned: willPin);
    _sortChats();
    await DatabaseHelper.instance.updateChatPinned(chatId, willPin);
    notifyListeners();

    try {
      await ApiService.instance.togglePinChat(chatId);
    } catch (_) {}

    return true;
  }

  Future<void> removeChatLocally(int chatId) async {
    _chats.removeWhere((c) => c.id == chatId);
    _messagesByChat.remove(chatId);
    _sortChats();
    notifyListeners();

    await DatabaseHelper.instance.deleteChat(chatId);
  }

  Future<void> _loadChatFlags() async {
    if (_chatFlagsLoaded) return;
    _chatFlagsLoaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final archived = prefs.getStringList('archived_chat_ids') ?? const [];
      final muted = prefs.getStringList('muted_chat_ids') ?? const [];
      _archivedChatIds
        ..clear()
        ..addAll(archived.map(int.tryParse).whereType<int>());
      _mutedChatIds
        ..clear()
        ..addAll(muted.map(int.tryParse).whereType<int>());
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setChatArchived(int chatId, bool archived) async {
    if (archived) {
      _archivedChatIds.add(chatId);
    } else {
      _archivedChatIds.remove(chatId);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'archived_chat_ids',
        _archivedChatIds.map((e) => e.toString()).toList(),
      );
    } catch (_) {}
  }

  Future<void> setChatMuted(int chatId, bool muted) async {
    if (muted) {
      _mutedChatIds.add(chatId);
    } else {
      _mutedChatIds.remove(chatId);
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        'muted_chat_ids',
        _mutedChatIds.map((e) => e.toString()).toList(),
      );
      await prefs.setBool('channel_muted_$chatId', muted);
    } catch (_) {}
  }

  Future<void> deleteChat(int chatId) async {
    _chats.removeWhere((c) => c.id == chatId);
    _messagesByChat.remove(chatId);
    _archivedChatIds.remove(chatId);
    _mutedChatIds.remove(chatId);
    _sortChats();
    notifyListeners();

    await DatabaseHelper.instance.deleteChat(chatId);

    try {
      await ApiService.instance.deleteChat(chatId);
    } catch (_) {}

    try {
      WebSocketService.instance.send({
        'type': 'delete_chat',
        'chat_id': chatId,
      });
    } catch (_) {}
  }

  void updateMessageViews(int messageId, int viewsCount) {
    bool updated = false;
    for (final entry in _messagesByChat.entries) {
      final list = entry.value;
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx != -1) {
        list[idx] = list[idx].copyWith(viewsCount: viewsCount, isViewed: true);
        updated = true;
      }
    }
    if (updated) {
      notifyListeners();
      DatabaseHelper.instance.updateMessageViews(messageId, viewsCount);
    }
  }

  void updateMessageCommentsCount(int messageId, int commentsCount) {
    bool updated = false;
    for (final entry in _messagesByChat.entries) {
      final list = entry.value;
      final idx = list.indexWhere((m) => m.id == messageId);
      if (idx != -1) {
        list[idx] = list[idx].copyWith(commentsCount: commentsCount);
        updated = true;
      }
    }
    if (updated) {
      notifyListeners();
      DatabaseHelper.instance.updateMessageCommentsCount(messageId, commentsCount);
    }
  }

  void _updateChatPreview(int chatId, String text, String time, {bool? isChannel}) {
    final idx = _chats.indexWhere((c) => (isChannel == null || c.isChannel == isChannel) && c.id == chatId);
    if (idx != -1) {
      final updated = _chats[idx].copyWith(
        lastMessageText: text,
        lastMessageTime: time,
      );
      _chats.removeAt(idx);
      // Переносим наверх списка (с учетом pinned)
      _chats.insert(0, updated);
      _sortChats();
    }
  }

  void _sortChats() {
    _chats.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      return b.lastMessageTime.compareTo(a.lastMessageTime);
    });
  }

  void _sortChatsInMemory() {
    _chats.sort((a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      final aDate = DateTime.tryParse(a.lastMessageTime);
      final bDate = DateTime.tryParse(b.lastMessageTime);
      if (aDate != null && bDate != null) {
        final cmp = bDate.compareTo(aDate);
        if (cmp != 0) return cmp;
      } else {
        final cmp = b.lastMessageTime.compareTo(a.lastMessageTime);
        if (cmp != 0) return cmp;
      }
      return b.id.compareTo(a.id);
    });
  }

  Future<void> _updateChatLastMessageRealtime(
    int chatId,
    String text,
    String createdAt, {
    int unreadDelta = 0,
    int? exactUnreadCount,
  }) async {
    final idx = _chats.indexWhere(
      (c) => c.id == chatId || (!c.isChannel && !c.isGroup && c.participantId == chatId),
    );

    if (idx != -1) {
      final old = _chats[idx];
      final nextUnread = exactUnreadCount ?? (old.unreadCount + unreadDelta);
      _chats[idx] = old.copyWith(
        lastMessageText: text,
        lastMessageTime: createdAt,
        unreadCount: nextUnread < 0 ? 0 : nextUnread,
      );
      _sortChatsInMemory();
      notifyListeners();

      await DatabaseHelper.instance.updateChatLastMessage(
        chatId,
        text,
        createdAt,
        unreadDelta: unreadDelta,
        exactUnreadCount: exactUnreadCount,
        force: true,
      );
    } else {
      // Новый чат, которого ещё нет в локальной базе — подтягиваем в фоне без pull-to-refresh
      await DatabaseHelper.instance.updateChatLastMessage(
        chatId,
        text,
        createdAt,
        unreadDelta: unreadDelta,
        exactUnreadCount: exactUnreadCount,
        force: true,
      );
      await syncBootstrap(silent: true, onUserLoaded: _onUserLoadedCallback);
    }
  }

  void _handleWebSocketEvent(Map<String, dynamic> event) async {
    final type = event['type']?.toString();

    switch (type) {
      case 'ws_connected':
        if (event['isReconnect'] == true && !_isSyncing) {
          syncBootstrap(silent: true, onUserLoaded: _onUserLoadedCallback);
        }
        break;

      case 'chat_updated':
        final rawChatId = event['chatId'] ?? event['chat_id'];
        final cId = rawChatId is int ? rawChatId : int.tryParse(rawChatId?.toString() ?? '') ?? 0;
        if (cId > 0) {
          final lastMsgMap = event['lastMessage'];
          String text = '';
          String createdAt = DateTime.now().toIso8601String();
          int senderId = 0;
          if (lastMsgMap is Map<String, dynamic>) {
            text = lastMsgMap['text']?.toString() ?? '';
            createdAt = lastMsgMap['created_at']?.toString() ??
                lastMsgMap['createdAt']?.toString() ??
                createdAt;
            senderId = lastMsgMap['sender_id'] is int
                ? lastMsgMap['sender_id'] as int
                : int.tryParse(lastMsgMap['sender_id']?.toString() ?? '') ?? 0;
          } else if (lastMsgMap is String) {
            text = lastMsgMap;
          }
          final rawUnread = event['unreadCount'] ?? event['unread_count'];
          final serverUnread = rawUnread is int ? rawUnread : int.tryParse(rawUnread?.toString() ?? '');
          final isChatActive = (_activeChatId != null && _activeChatId == cId);
          final currentUserId = await SecureStorageService.instance.getCurrentUserId() ?? 0;
          final isFromMe = senderId > 0 && currentUserId > 0 && senderId == currentUserId;

          if (text.isNotEmpty) {
            await _updateChatLastMessageRealtime(
              cId,
              text,
              createdAt,
              exactUnreadCount: (isChatActive || isFromMe) ? 0 : serverUnread,
            );
          }
        }
        break;

      case 'new_message':
        final msgData = event['message'];
        if (msgData is Map<String, dynamic>) {
          final msg = Message.fromJson(msgData);
          await DatabaseHelper.instance.insertMessage(msg);

          final trimmedText = msg.text.trim();
          if (trimmedText.startsWith('[PORTAL_GIFT]:') ||
              (trimmedText.startsWith('{') && trimmedText.contains('"type":"gift_card"'))) {
            try {
              final jsonStr = trimmedText.startsWith('[PORTAL_GIFT]:')
                  ? trimmedText.substring('[PORTAL_GIFT]:'.length).trim()
                  : trimmedText;
              final map = jsonDecode(jsonStr) as Map<String, dynamic>;
              final rId = map['recipientId'] is int
                  ? map['recipientId'] as int
                  : (int.tryParse(map['recipientId']?.toString() ?? '') ?? msg.chatId);
              final gift = UserGift.fromJson(map, fallbackUserId: rId);
              await DatabaseHelper.instance.insertUserGift(gift);
            } catch (_) {}
          }

          // Автоматически сохраняем полученные фото на диск (оффлайн кэш)
          if (msg.text.contains('[PORTAL_PHOTO]:')) {
            MediaCacheService.instance.precacheMessagePhotos(msg.text);
          }

          if (msgData['reactions'] is List) {
            final rList = (msgData['reactions'] as List)
                .map((r) => MessageReaction.fromMap(r as Map<String, dynamic>, fallbackChatId: msg.chatId))
                .toList();
            if (msg.id > 0 && rList.isNotEmpty) {
              _reactionsByMessage[msg.id] = rList;
              DatabaseHelper.instance.replaceReactionsForMessage(msg.id, rList);
            }
          }

          final currentUserId = await SecureStorageService.instance.getCurrentUserId() ?? 0;
          final isFromMe = (msg.senderId > 0 && currentUserId > 0 && msg.senderId == currentUserId);

          final isChatActive = _activeChatId != null && _activeChatId == msg.chatId;

          // Обновляем кэш сообщений в памяти для целевого чата
          final targetKey = isChatActive ? (_activeChatId ?? msg.chatId) : msg.chatId;
          if (isChatActive || _messagesByChat.containsKey(targetKey)) {
            final list = List<Message>.from(_messagesByChat[targetKey] ?? []);

            // 1. Проверяем: сообщение уже есть в списке по id?
            if (!list.any((m) => m.id == msg.id)) {
              // 2. Если это наше исходящее сообщение, ищем локальное optimistic pending-сообщение
              if (isFromMe) {
                final pendingIdx = list.indexWhere((m) =>
                    m.isPending &&
                    (m.id < 0) &&
                    (m.text.trim() == msg.text.trim() ||
                        (m.text.contains('[PORTAL_STICKER]') && msg.text.contains('[PORTAL_STICKER]')) ||
                        (m.text.contains('[PORTAL_PHOTO]') && msg.text.contains('[PORTAL_PHOTO]')) ||
                        (m.text.contains('[PORTAL_VOICE]') && msg.text.contains('[PORTAL_VOICE]'))));

                if (pendingIdx != -1) {
                  // WebSocket доставил сообщение раньше REST — заменяем pending на подтвержденное
                  list[pendingIdx] = msg;
                } else {
                  list.add(msg);
                }
              } else {
                list.add(msg);
              }

              _deduplicateMessages(list);
              _messagesByChat[targetKey] = list;
            }
          }

          if (isChatActive) {
            // ТОЛЬКО для входящих сообщений (не от нас!) помечаем как прочитанные
            if (!isFromMe) {
              if (msg.id > 0) {
                ApiService.instance.viewMessage(msg.id);
              }
              WebSocketService.instance.markChatAsRead(msg.chatId);
              if (_activeChatId != null && _activeChatId != msg.chatId) {
                WebSocketService.instance.markChatAsRead(_activeChatId!);
              }
            }
          }

          // Обновляем список чатов мгновенно в реальном времени
          // Если сообщение от нас ИЛИ чат открыт прямо сейчас — не увеличиваем unread
          final unreadDelta = (isChatActive || isFromMe) ? 0 : 1;
          await _updateChatLastMessageRealtime(
            msg.chatId,
            msg.text,
            msg.createdAt,
            unreadDelta: unreadDelta,
          );
        }
        break;

      case 'typing':
      case 'user_typing':
        final chatId = event['chat_id'] is int
            ? event['chat_id'] as int
            : int.tryParse(event['chat_id']?.toString() ?? '') ??
                (event['chatId'] is int ? event['chatId'] as int : int.tryParse(event['chatId']?.toString() ?? '') ?? 0);
        final userId = event['user_id'] is int
            ? event['user_id'] as int
            : int.tryParse(event['user_id']?.toString() ?? '') ??
                (event['userId'] is int ? event['userId'] as int : int.tryParse(event['userId']?.toString() ?? '') ?? 0);
        final isTyping = event['is_typing'] == true || event['isTyping'] == true || !event.containsKey('is_typing');

        if (chatId > 0) {
          if (isTyping) {
            _typingUsers.putIfAbsent(chatId, () => {}).add(userId > 0 ? userId : 1);
            notifyListeners();

            Timer(const Duration(milliseconds: 3500), () {
              if (_typingUsers.containsKey(chatId)) {
                _typingUsers[chatId]?.remove(userId > 0 ? userId : 1);
                notifyListeners();
              }
            });
          } else {
            _typingUsers[chatId]?.remove(userId > 0 ? userId : 1);
            notifyListeners();
          }
        }
        break;

      case 'user_block_updated':
        final rawTargetId = event['userId'] ?? event['user_id'];
        final targetId = rawTargetId is int ? rawTargetId : int.tryParse(rawTargetId?.toString() ?? '') ?? 0;
        final blocked = event['is_blocked'] == true || event['is_blocked'] == 1;
        if (targetId > 0) {
          setUserBlocked(targetId, blocked);
        }
        break;

      case 'blocked_by_user_updated':
        final rawBlockerId = event['userId'] ?? event['user_id'];
        final blockerId = rawBlockerId is int ? rawBlockerId : int.tryParse(rawBlockerId?.toString() ?? '') ?? 0;
        final isBlockedBy = event['is_blocked_by'] == true || event['is_blocked_by'] == 1;
        final isLongTimeAgo = event['is_long_time_ago'] == true || event['is_long_time_ago'] == 1 || isBlockedBy;
        final isActivityHidden = event['is_activity_hidden'] == true || event['is_activity_hidden'] == 1;
        final newAvatar = event['avatar']?.toString() ?? '';
        final newOnline = !isBlockedBy && !isActivityHidden && (event['is_online'] == true || event['is_online'] == 1);
        final newLastSeen = isBlockedBy ? '' : (event['last_seen']?.toString() ?? '');
        if (blockerId > 0) {
          _userPresence[blockerId] = newOnline;
          bool changed = false;
          for (int i = 0; i < _chats.length; i++) {
            if (!_chats[i].isChannel && !_chats[i].isGroup && (_chats[i].participantId == blockerId || _chats[i].id == blockerId)) {
              final updated = _chats[i].copyWith(
                isBlockedBy: isBlockedBy,
                isLongTimeAgo: isLongTimeAgo,
                isActivityHidden: isBlockedBy ? true : isActivityHidden,
                avatar: isBlockedBy ? '' : newAvatar,
                isOnline: newOnline,
                lastSeen: newLastSeen,
              );
              _chats[i] = updated;
              await DatabaseHelper.instance.insertChat(updated);
              changed = true;
            }
          }
          if (changed) notifyListeners();
        }
        break;

      case 'user_presence':
      case 'user_status':
      case 'status':
        final userId = event['user_id'] is int
            ? event['user_id'] as int
            : int.tryParse(event['user_id']?.toString() ?? '') ??
                (event['userId'] is int ? event['userId'] as int : int.tryParse(event['userId']?.toString() ?? '') ?? 0);
        final isOnline = event['is_online'] == true || event['is_online'] == 1 || event['status'] == 'online';
        final lastSeen = event['last_seen']?.toString();

        if (userId > 0) {
          bool isHiddenForMe = false;
          for (final c in _chats) {
            if (!c.isChannel && !c.isGroup && (c.participantId == userId || c.id == userId)) {
              if (c.isBlockedBy || c.isLongTimeAgo || c.isActivityHidden) {
                isHiddenForMe = true;
              }
              break;
            }
          }

          _userPresence[userId] = isHiddenForMe ? false : isOnline;

          if (!isHiddenForMe) {
            // 1. Сохраняем онлайн-активность в SQLite базу данных
            await DatabaseHelper.instance.updateUserPresence(
              userId: userId,
              isOnline: isOnline,
              lastSeen: lastSeen,
            );
          }

          // 2. Обновляем локальные объекты чатов в памяти (кроме каналов)
          bool changed = false;
          for (int i = 0; i < _chats.length; i++) {
            if (!_chats[i].isChannel && (_chats[i].participantId == userId || _chats[i].id == userId)) {
              if (isHiddenForMe) continue;
              _chats[i] = _chats[i].copyWith(
                isOnline: isOnline,
                lastSeen: lastSeen ?? _chats[i].lastSeen,
              );
              changed = true;
            }
          }
          if (changed) {
            notifyListeners();
          }
        }
        break;

      case 'messages_read':
      case 'read_chat':
      case 'chat_read':
        final chatId = event['chat_id'] is int
            ? event['chat_id'] as int
            : int.tryParse(event['chat_id']?.toString() ?? '') ??
                (event['chatId'] is int ? event['chatId'] as int : int.tryParse(event['chatId']?.toString() ?? '') ?? 0);
        if (chatId > 0) {
          final currentUserId = await SecureStorageService.instance.getCurrentUserId() ?? 0;
          await DatabaseHelper.instance.markOutgoingMessagesAsRead(chatId, currentUserId: currentUserId);
          final cIdx = _chats.indexWhere((c) => c.id == chatId || c.participantId == chatId);
          if (cIdx != -1) {
            _chats[cIdx] = _chats[cIdx].copyWith(unreadCount: 0);
          }
          final targetKeys = {
            chatId,
            if (_activeChatId != null && _activeChatId == chatId) _activeChatId!,
          };
          for (final key in targetKeys) {
            if (_messagesByChat.containsKey(key)) {
              final list = _messagesByChat[key]!;
              _messagesByChat[key] = list.map((m) {
                // Если это исходящее сообщение, собеседник его прочитал!
                if (currentUserId == 0 || m.senderId == currentUserId) {
                  return m.copyWith(isRead: true);
                }
                return m;
              }).toList();
            }
          }
          notifyListeners();
        }
        break;

      case 'message_deleted':
        final chatId = event['chat_id'] is int
            ? event['chat_id'] as int
            : int.tryParse(event['chat_id']?.toString() ?? '') ??
                (event['chatId'] is int ? event['chatId'] as int : int.tryParse(event['chatId']?.toString() ?? '') ?? 0);
        final messageId = event['message_id'] is int
            ? event['message_id'] as int
            : int.tryParse(event['message_id']?.toString() ?? '') ??
                (event['messageId'] is int ? event['messageId'] as int : int.tryParse(event['messageId']?.toString() ?? '') ?? 0);
        if (messageId > 0) {
          if (chatId > 0 && _messagesByChat.containsKey(chatId)) {
            _messagesByChat[chatId]?.removeWhere((m) => m.id == messageId);
          } else {
            for (final list in _messagesByChat.values) {
              list.removeWhere((m) => m.id == messageId);
            }
          }
          if (_pinnedMessages[chatId]?.id == messageId) {
            _pinnedMessages.remove(chatId);
          }
          await DatabaseHelper.instance.deleteMessage(messageId);
          notifyListeners();
        }
        break;

      case 'chat_pinned_message':
        final chatId = event['chat_id'] is int
            ? event['chat_id'] as int
            : int.tryParse(event['chat_id']?.toString() ?? '') ??
                (event['chatId'] is int ? event['chatId'] as int : int.tryParse(event['chatId']?.toString() ?? '') ?? 0);
        final isPinned = event['isPinned'] == true || event['is_pinned'] == true;
        if (chatId > 0) {
          if (isPinned && event['pinnedMessage'] != null) {
            _pinnedMessages[chatId] = Message.fromJson(event['pinnedMessage'] as Map<String, dynamic>);
          } else {
            _pinnedMessages.remove(chatId);
          }
          notifyListeners();
        }
        break;

      case 'chat_deleted':
      case 'delete_chat':
        final chatId = event['chat_id'] is int
            ? event['chat_id'] as int
            : int.tryParse(event['chat_id']?.toString() ?? '') ??
                (event['chatId'] is int ? event['chatId'] as int : int.tryParse(event['chatId']?.toString() ?? '') ?? 0);
        if (chatId > 0) {
          _chats.removeWhere((c) => c.id == chatId);
          _messagesByChat.remove(chatId);
          await DatabaseHelper.instance.deleteChat(chatId);
          notifyListeners();
        }
        break;

      case 'channel_updated':
        final chatId = event['chat_id'] is int
            ? event['chat_id'] as int
            : int.tryParse(event['chat_id']?.toString() ?? '') ??
                (event['chatId'] is int ? event['chatId'] as int : int.tryParse(event['chatId']?.toString() ?? '') ?? 0);
        final artifacts = event['artifacts'] is int
            ? event['artifacts'] as int
            : int.tryParse(event['artifacts']?.toString() ?? '');
        if (chatId > 0) {
          final idx = _chats.indexWhere((c) => c.id == chatId);
          if (idx != -1) {
            _chats[idx] = _chats[idx].copyWith(
              artifacts: artifacts ?? _chats[idx].artifacts,
            );
            notifyListeners();
          }
        }
        break;

      case 'message_edited':
        final msgData = event['message'];
        if (msgData is Map<String, dynamic>) {
          final editedMsg = Message.fromJson(msgData);
          final cId = editedMsg.chatId;
          final targetKeys = {
            if (cId > 0) cId,
          };
          for (final key in targetKeys) {
            if (_messagesByChat.containsKey(key)) {
              final list = _messagesByChat[key]!;
              final idx = list.indexWhere((m) => m.id == editedMsg.id);
              if (idx != -1) {
                list[idx] = editedMsg;
              }
            }
          }
          await DatabaseHelper.instance.insertMessage(editedMsg);
          if (_pinnedMessages[cId]?.id == editedMsg.id) {
            _pinnedMessages[cId] = editedMsg;
          }
          notifyListeners();
        }
        break;

      case 'message_viewed':
      case 'post_viewed':
        final messageId = event['message_id'] is int
            ? event['message_id'] as int
            : int.tryParse(event['message_id']?.toString() ?? '') ??
                (event['messageId'] is int ? event['messageId'] as int : int.tryParse(event['messageId']?.toString() ?? '') ?? 0);
        final viewsCount = event['views_count'] is int
            ? event['views_count'] as int
            : int.tryParse(event['views_count']?.toString() ?? '') ??
                (event['viewsCount'] is int ? event['viewsCount'] as int : int.tryParse(event['viewsCount']?.toString() ?? '') ?? 0);
        if (messageId > 0 && viewsCount > 0) {
          updateMessageViews(messageId, viewsCount);
        }
        break;

      case 'comment_added':
      case 'post_comment':
        final messageId = event['message_id'] is int
            ? event['message_id'] as int
            : int.tryParse(event['message_id']?.toString() ?? '') ??
                (event['messageId'] is int ? event['messageId'] as int : int.tryParse(event['messageId']?.toString() ?? '') ?? 0);
        final commentsCount = event['comments_count'] is int
            ? event['comments_count'] as int
            : int.tryParse(event['comments_count']?.toString() ?? '') ??
                (event['commentsCount'] is int ? event['commentsCount'] as int : int.tryParse(event['commentsCount']?.toString() ?? '') ?? 0);
        if (messageId > 0 && commentsCount > 0) {
          updateMessageCommentsCount(messageId, commentsCount);
        }
        break;

      case 'message_reaction_updated':
        final chatId = event['chatId'] is int
            ? event['chatId'] as int
            : int.tryParse(event['chatId']?.toString() ?? event['chat_id']?.toString() ?? '') ?? 0;
        final messageId = event['messageId'] is int
            ? event['messageId'] as int
            : int.tryParse(event['messageId']?.toString() ?? event['message_id']?.toString() ?? '') ?? 0;
        final rawReactions = event['reactions'];
        if (messageId > 0 && rawReactions is List) {
          final list = rawReactions
              .map((r) => MessageReaction.fromMap(r as Map<String, dynamic>, fallbackChatId: chatId))
              .toList();
          _reactionsByMessage[messageId] = list;
          await DatabaseHelper.instance.replaceReactionsForMessage(messageId, list);
          notifyListeners();
        }
        break;

      case 'message_reaction':
        final chatId = event['chat_id'] is int
            ? event['chat_id'] as int
            : int.tryParse(event['chat_id']?.toString() ?? '') ??
                (event['chatId'] is int ? event['chatId'] as int : int.tryParse(event['chatId']?.toString() ?? '') ?? 0);
        final messageId = event['message_id'] is int
            ? event['message_id'] as int
            : int.tryParse(event['message_id']?.toString() ?? '') ??
                (event['messageId'] is int ? event['messageId'] as int : int.tryParse(event['messageId']?.toString() ?? '') ?? 0);
        final userId = event['user_id'] is int
            ? event['user_id'] as int
            : int.tryParse(event['user_id']?.toString() ?? '') ??
                (event['userId'] is int ? event['userId'] as int : int.tryParse(event['userId']?.toString() ?? '') ?? 0);
        final emoji = event['emoji']?.toString() ?? '';
        final isRemoved = event['is_removed'] == true || event['is_removed'] == 1;
        final userName = event['user_name']?.toString() ?? event['sender_name']?.toString() ?? '';
        final userAvatar = event['user_avatar']?.toString() ?? event['sender_avatar']?.toString() ?? '';

        if (messageId > 0 && userId > 0) {
          final list = List<MessageReaction>.from(_reactionsByMessage[messageId] ?? []);
          list.removeWhere((r) => r.userId == userId);
          if (!isRemoved && emoji.isNotEmpty) {
            final reaction = MessageReaction(
              messageId: messageId,
              chatId: chatId,
              userId: userId,
              emoji: emoji,
              userName: userName,
              userAvatar: userAvatar,
              createdAt: DateTime.now().toIso8601String(),
            );
            list.add(reaction);
            await DatabaseHelper.instance.saveReaction(reaction);
          } else {
            await DatabaseHelper.instance.removeReaction(messageId, userId);
          }
          _reactionsByMessage[messageId] = list;
          notifyListeners();
        }
        break;
    }
  }

  @override
  void dispose() {
    _backgroundSyncTimer?.cancel();
    _wsSubscription?.cancel();
    super.dispose();
  }
}
