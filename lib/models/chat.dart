import 'dart:convert';

class Chat {
  final int id;
  final String title;
  final String type;
  final String avatar;
  final String lastMessageText;
  final String lastMessageTime;
  final int unreadCount;
  final bool isPinned;
  final bool isChannel;
  final bool isBot;
  final bool isOnline;
  final String? lastSeen;
  final int? participantId;
  final int? ownerId;
  final String? bannerUrl;
  final String? description;
  final String? phone;
  final String? username;
  final String? verification;
  final bool isPremium;
  final List<String> secondaryUsernames;
  final int subscribersCount;
  final int membersCount;
  final bool isSubscribed;
  final int artifacts;
  final bool isActivityHidden;
  final String? privacyLastSeen;
  final String? privacyAvatar;
  final String? privacySparks;
  final bool hideSparks;
  final bool isGroupChat;
  final String? inviteCode;
  final bool isBlocked;
  final bool isBlockedBy;
  final bool isLongTimeAgo;

  Chat({
    required this.id,
    required this.title,
    required this.type,
    required this.avatar,
    this.lastMessageText = '',
    this.lastMessageTime = '',
    this.unreadCount = 0,
    this.isPinned = false,
    this.isChannel = false,
    this.isBot = false,
    this.isOnline = false,
    this.lastSeen,
    this.participantId,
    this.ownerId,
    this.bannerUrl,
    this.description,
    this.phone,
    this.username,
    this.verification,
    this.isPremium = false,
    this.secondaryUsernames = const [],
    this.subscribersCount = 0,
    this.membersCount = 0,
    this.isSubscribed = false,
    this.artifacts = 0,
    this.isActivityHidden = false,
    this.privacyLastSeen,
    this.privacyAvatar,
    this.privacySparks,
    this.hideSparks = false,
    this.isGroupChat = false,
    this.inviteCode,
    this.isBlocked = false,
    this.isBlockedBy = false,
    this.isLongTimeAgo = false,
  });

  bool get isPortalService =>
      !isGroup &&
      !isChannel &&
      (username?.toLowerCase().trim() == 'portal_service' ||
          phone?.trim() == '+811 111' ||
          avatar == 'asset:lib/assets/portal.png');

  String get effectiveVerification {
    if (isPortalService) return 'verified';
    if (verification != null) {
      final v = verification!.trim().toLowerCase();
      if (v.isNotEmpty &&
          v != 'none' &&
          v != 'null' &&
          v != 'false' &&
          v != '0') {
        return v;
      }
    }
    final u = username?.toLowerCase().trim();
    if (u == 'portal') {
      return 'verified';
    }
    if (u == 'revs') return 'dev';
    if (u == 'botfather') return 'verified';
    return 'none';
  }

  bool get isVerified {
    final v = effectiveVerification;
    return v != 'none' && v.isNotEmpty;
  }

  bool get isDev {
    return effectiveVerification == 'dev';
  }

  bool get isArtist {
    return effectiveVerification == 'artist';
  }

  String get lastMessageDate => lastMessageTime;
  bool get isSaved =>
      type == 'saved' ||
      title.toLowerCase().contains('избранное') ||
      title.toLowerCase().contains('сохранен') ||
      title.toLowerCase() == 'saved messages';
  bool get isGroup => isGroupChat || type == 'group';
  bool get isDirect =>
      !isChannel && !isSaved && !isGroup && (type == 'direct' || type == 'dialog' || type == 'private');

  String get displayLastMessage {
    final text = lastMessageText.trim();
    if (text.startsWith('[PORTAL_SYSTEM]:')) {
      return text.substring('[PORTAL_SYSTEM]:'.length).trim();
    }
    if (text.startsWith('[PORTAL_FORWARD]:') || text.contains('[PORTAL_FORWARD]:')) {
      try {
        final startIdx = text.indexOf('{');
        final endIdx = text.lastIndexOf('}');
        if (startIdx != -1 && endIdx != -1 && endIdx > startIdx) {
          final jsonStr = text.substring(startIdx, endIdx + 1);
          final map = jsonDecode(jsonStr) as Map<String, dynamic>;
          final inner = map['text']?.toString() ?? '';
          if (inner.isNotEmpty) {
            return 'Переслано: ${inner.startsWith('[PORTAL_') ? 'Медиа' : inner}';
          }
        }
      } catch (_) {}
      return 'Пересланное сообщение';
    }
    if (text.startsWith('[PORTAL_VOICE]:') || text.contains('[PORTAL_VOICE]:')) {
      return '🎤 Голосовое сообщение';
    }
    if (text.startsWith('[PORTAL_STICKER]:') || text.contains('[PORTAL_STICKER]:')) {
      return '✨ Стикер';
    }
    if (text.startsWith('[PORTAL_GIVEAWAY]:') || text.contains('[PORTAL_GIVEAWAY]:')) {
      return '🎁 Розыгрыш призов';
    }
    if (text.startsWith('[PORTAL_CALL]:') ||
        text.contains('[PORTAL_CALL]:')) {
      return '📞 Звонок';
    }
    if (text.startsWith('[PORTAL_SPARKS_TRANSFER]:') ||
        text.contains('[PORTAL_SPARKS_TRANSFER]:')) {
      return '💎 Перевод SPARKS';
    }
    if (text.startsWith('[PORTAL_GIFT]:') ||
        text.contains('[PORTAL_GIFT]:') ||
        (text.startsWith('{') && text.contains('"type":"gift_card"'))) {
      return '🎁 Подарок';
    }
    if (text.startsWith('[PORTAL_PHOTO]:') ||
        text.contains('[PORTAL_PHOTO]:')) {
      try {
        final startIdx = text.indexOf('{');
        final endIdx = text.lastIndexOf('}');
        if (startIdx != -1 && endIdx != -1 && endIdx > startIdx) {
          final jsonStr = text.substring(startIdx, endIdx + 1);
          final map = jsonDecode(jsonStr) as Map<String, dynamic>;
          final caption = map['caption']?.toString() ?? '';
          if (caption.isNotEmpty) {
            return '📷 $caption';
          }
        }
      } catch (_) {}
      final capMatch = RegExp(r'"caption"\s*:\s*"([^"]*)"').firstMatch(text);
      final cap = capMatch?.group(1);
      if (cap != null && cap.isNotEmpty) {
        return '📷 $cap';
      }
      return '📷 Фотография';
    }
    if (text.startsWith('[PORTAL_AUDIO]:') ||
        text.contains('[PORTAL_AUDIO]:')) {
      return '🎤 Голосовое сообщение';
    }
    if (text.startsWith('[PORTAL_DOCUMENT]:') ||
        text.contains('[PORTAL_DOCUMENT]:')) {
      return '📄 Документ';
    }
    return lastMessageText;
  }

  Chat copyWith({
    int? id,
    String? title,
    String? type,
    String? avatar,
    String? lastMessageText,
    String? lastMessageTime,
    int? unreadCount,
    bool? isPinned,
    bool? isChannel,
    bool? isBot,
    bool? isOnline,
    String? lastSeen,
    int? participantId,
    int? ownerId,
    String? bannerUrl,
    String? description,
    String? phone,
    String? username,
    String? verification,
    bool? isPremium,
    List<String>? secondaryUsernames,
    int? subscribersCount,
    int? membersCount,
    bool? isSubscribed,
    int? artifacts,
    bool? isActivityHidden,
    String? privacyLastSeen,
    String? privacyAvatar,
    String? privacySparks,
    bool? hideSparks,
    bool? isGroupChat,
    String? inviteCode,
    bool? isBlocked,
    bool? isBlockedBy,
    bool? isLongTimeAgo,
  }) {
    return Chat(
      id: id ?? this.id,
      title: title ?? this.title,
      type: type ?? this.type,
      avatar: avatar ?? this.avatar,
      lastMessageText: lastMessageText ?? this.lastMessageText,
      lastMessageTime: lastMessageTime ?? this.lastMessageTime,
      unreadCount: unreadCount ?? this.unreadCount,
      isPinned: isPinned ?? this.isPinned,
      isChannel: isChannel ?? this.isChannel,
      isBot: isBot ?? this.isBot,
      isOnline: isOnline ?? this.isOnline,
      lastSeen: lastSeen ?? this.lastSeen,
      participantId: participantId ?? this.participantId,
      ownerId: ownerId ?? this.ownerId,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      description: description ?? this.description,
      phone: phone ?? this.phone,
      username: username ?? this.username,
      verification: verification ?? this.verification,
      isPremium: isPremium ?? this.isPremium,
      secondaryUsernames: secondaryUsernames ?? this.secondaryUsernames,
      subscribersCount: subscribersCount ?? this.subscribersCount,
      membersCount: membersCount ?? this.membersCount,
      isSubscribed: isSubscribed ?? this.isSubscribed,
      artifacts: artifacts ?? this.artifacts,
      isActivityHidden: isActivityHidden ?? this.isActivityHidden,
      privacyLastSeen: privacyLastSeen ?? this.privacyLastSeen,
      privacyAvatar: privacyAvatar ?? this.privacyAvatar,
      privacySparks: privacySparks ?? this.privacySparks,
      hideSparks: hideSparks ?? this.hideSparks,
      isGroupChat: isGroupChat ?? this.isGroupChat,
      inviteCode: inviteCode ?? this.inviteCode,
      isBlocked: isBlocked ?? this.isBlocked,
      isBlockedBy: isBlockedBy ?? this.isBlockedBy,
      isLongTimeAgo: isLongTimeAgo ?? this.isLongTimeAgo,
    );
  }

  factory Chat.fromJson(Map<String, dynamic> json) {
    final lastMsg = json['last_message'];
    String lastText = '';
    String lastTime = '';
    if (lastMsg is Map<String, dynamic>) {
      lastText = lastMsg['text']?.toString() ?? '';
      lastTime = lastMsg['created_at']?.toString() ??
          lastMsg['createdAt']?.toString() ??
          lastMsg['time']?.toString() ??
          lastMsg['date']?.toString() ??
          '';
    } else if (json['last_message_text'] != null) {
      lastText = json['last_message_text'].toString();
      lastTime = json['last_message_time']?.toString() ?? '';
    }
    if (lastTime.isEmpty) {
      lastTime = json['last_message_time']?.toString() ??
          json['last_message_date']?.toString() ??
          json['updated_at']?.toString() ??
          json['created_at']?.toString() ??
          '';
    }

    final pId = json['participant_id'] is int
        ? json['participant_id'] as int
        : int.tryParse(json['participant_id']?.toString() ?? '') ??
            (json['user_id'] is int ? json['user_id'] as int : null);

    final oId = json['owner_id'] is int
        ? json['owner_id'] as int
        : int.tryParse(json['owner_id']?.toString() ?? '');

    final secUsers = (json['secondary_usernames'] is List)
        ? (json['secondary_usernames'] as List)
            .map((e) => e.toString().trim().replaceFirst(RegExp(r'^@+'), ''))
            .where((e) => e.isNotEmpty)
            .toList()
        : (json['secondaryUsernames'] is List)
            ? (json['secondaryUsernames'] as List)
                .map(
                    (e) => e.toString().trim().replaceFirst(RegExp(r'^@+'), ''))
                .where((e) => e.isNotEmpty)
                .toList()
            : (json['secondary_usernames'] is String &&
                    (json['secondary_usernames'] as String).isNotEmpty)
                ? (json['secondary_usernames'] as String)
                    .split(',')
                    .map((e) => e.trim().replaceFirst(RegExp(r'^@+'), ''))
                    .where((e) => e.isNotEmpty)
                    .toList()
                : const <String>[];

    final isChan = json['is_channel'] == 1 || json['is_channel'] == true;
    final isGrp = json['is_group'] == 1 || json['is_group'] == true || json['type'] == 'group';
    final isBot = json['is_bot'] == 1 ||
        json['is_bot'] == true ||
        json['type'] == 'bot' ||
        (json['username']?.toString().toLowerCase() == 'botfather');
    final invCode = json['invite_code']?.toString();
    final mCount = json['members_count'] is int
        ? json['members_count'] as int
        : (int.tryParse(json['members_count']?.toString() ?? '') ??
            (json['subscribers_count'] is int
                ? json['subscribers_count'] as int
                : int.tryParse(json['subscribers_count']?.toString() ?? '') ?? 0));

    final rawVerif = isChan
        ? (json['verification']?.toString() ?? json['channel_verification']?.toString())
        : (json['verification']?.toString() ??
            json['channel_verification']?.toString() ??
            json['sender_verification']?.toString() ??
            json['user_verification']?.toString());
    final cleanVerif =
        (rawVerif != null && rawVerif.isNotEmpty && rawVerif != 'none')
            ? rawVerif
            : null;

    final titleStr = json['title']?.toString() ??
        (json['first_name'] != null
            ? '${json['first_name']} ${json['last_name'] ?? ''}'.trim()
            : (json['name']?.toString() ?? 'Чат'));

    return Chat(
      id: json['id'] is int
          ? json['id']
          : int.tryParse(json['id'].toString()) ?? 0,
      title: titleStr,
      type: json['type']?.toString() ?? (isChan ? 'channel' : (isGrp ? 'group' : 'direct')),
      avatar: json['avatar']?.toString() ?? '',
      lastMessageText: lastText,
      lastMessageTime: lastTime,
      unreadCount: json['unread_count'] is int
          ? json['unread_count']
          : int.tryParse(json['unread_count']?.toString() ?? '0') ?? 0,
      isPinned: json['is_pinned'] == 1 || json['is_pinned'] == true,
      isChannel: isChan,
      isBot: isBot,
      isOnline: (!isBot && (json['is_online'] == true || json['is_online'] == 1)),
      lastSeen: json['last_seen']?.toString(),
      participantId: pId,
      ownerId: oId,
      bannerUrl: json['banner_url']?.toString() ?? json['banner']?.toString(),
      description: json['description']?.toString() ??
          json['about']?.toString() ??
          json['bio']?.toString(),
      phone: json['phone']?.toString() ??
          json['phone_number']?.toString() ??
          json['phoneNumber']?.toString(),
      username: json['username']?.toString(),
      verification: cleanVerif,
      isPremium: json['is_premium'] == true ||
          json['is_premium'] == 1 ||
          json['isPremium'] == true,
      secondaryUsernames: secUsers,
      subscribersCount: json['subscribers_count'] is int
          ? json['subscribers_count'] as int
          : int.tryParse(json['subscribers_count']?.toString() ?? '') ?? 0,
      membersCount: mCount,
      isSubscribed: json['is_subscribed'] == 1 || json['is_subscribed'] == true,
      artifacts: json['artifacts'] is int
          ? json['artifacts'] as int
          : int.tryParse(json['artifacts']?.toString() ?? '') ?? 0,
      isActivityHidden: json['is_activity_hidden'] == true ||
          json['is_activity_hidden'] == 1 ||
          json['isActivityHidden'] == true,
      privacyLastSeen: json['privacy_last_seen']?.toString(),
      privacyAvatar: json['privacy_avatar']?.toString(),
      privacySparks: json['privacy_sparks']?.toString(),
      hideSparks: json['hide_sparks'] == true ||
          json['hide_sparks'] == 1 ||
          json['hideSparks'] == true,
      isGroupChat: isGrp,
      inviteCode: invCode,
      isBlocked: json['is_blocked'] == true || json['is_blocked'] == 1 || json['isBlocked'] == true,
      isBlockedBy: json['is_blocked_by'] == true || json['is_blocked_by'] == 1 || json['isBlockedBy'] == true,
      isLongTimeAgo: json['is_long_time_ago'] == true || json['is_long_time_ago'] == 1 || json['isLongTimeAgo'] == true,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'type': type,
      'avatar': avatar,
      'last_message_text': lastMessageText,
      'last_message_time': lastMessageTime,
      'unread_count': unreadCount,
      'is_pinned': isPinned ? 1 : 0,
      'is_channel': isChannel ? 1 : 0,
      'is_bot': isBot ? 1 : 0,
      'is_online': isOnline ? 1 : 0,
      'last_seen': lastSeen ?? '',
      'participant_id': participantId,
      'owner_id': ownerId,
      'banner_url': bannerUrl ?? '',
      'description': description ?? '',
      'phone': phone ?? '',
      'username': username ?? '',
      'verification': verification ?? 'none',
      'is_premium': isPremium ? 1 : 0,
      'subscribers_count': subscribersCount,
      'members_count': membersCount,
      'is_group': isGroup ? 1 : 0,
      'is_subscribed': isSubscribed ? 1 : 0,
      'artifacts': artifacts,
      'invite_code': inviteCode,
      'is_blocked': isBlocked ? 1 : 0,
      'is_blocked_by': isBlockedBy ? 1 : 0,
      'is_long_time_ago': isLongTimeAgo ? 1 : 0,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  factory Chat.fromMap(Map<String, dynamic> map) {
    final rawVerif = map['verification']?.toString();
    final cleanVerif =
        (rawVerif != null && rawVerif.isNotEmpty && rawVerif != 'none')
            ? rawVerif
            : null;
    final isGrp = map['type'] == 'group' || (map['is_group'] as int? ?? 0) == 1;
    final isBot = (map['is_bot'] as int? ?? 0) == 1 ||
        (map['type'] == 'bot') ||
        (map['username']?.toString().toLowerCase() == 'botfather');
    return Chat(
      id: map['id'] as int,
      title: map['title']?.toString() ?? 'Чат',
      type: map['type']?.toString() ?? (isGrp ? 'group' : 'direct'),
      avatar: map['avatar']?.toString() ?? '',
      lastMessageText: map['last_message_text']?.toString() ?? '',
      lastMessageTime: map['last_message_time']?.toString() ?? '',
      unreadCount: map['unread_count'] as int? ?? 0,
      isPinned: (map['is_pinned'] as int? ?? 0) == 1,
      isChannel: (map['is_channel'] as int? ?? 0) == 1,
      isBot: isBot,
      isOnline: !isBot && (map['is_online'] as int? ?? 0) == 1,
      lastSeen: map['last_seen']?.toString(),
      participantId: map['participant_id'] as int?,
      ownerId: map['owner_id'] as int?,
      bannerUrl: map['banner_url']?.toString(),
      description: map['description']?.toString(),
      phone: map['phone']?.toString(),
      username: map['username']?.toString(),
      verification: cleanVerif,
      isPremium: (map['is_premium'] as int? ?? 0) == 1,
      subscribersCount: map['subscribers_count'] as int? ?? 0,
      membersCount: map['members_count'] as int? ?? (map['subscribers_count'] as int? ?? 0),
      isSubscribed: (map['is_subscribed'] as int? ?? 0) == 1,
      artifacts: map['artifacts'] as int? ?? 0,
      isActivityHidden: (map['is_activity_hidden'] as int? ?? 0) == 1,
      privacyLastSeen: map['privacy_last_seen']?.toString(),
      privacyAvatar: map['privacy_avatar']?.toString(),
      privacySparks: map['privacy_sparks']?.toString(),
      hideSparks: (map['hide_sparks'] as int? ?? 0) == 1,
      isGroupChat: isGrp,
      inviteCode: map['invite_code']?.toString(),
      isBlocked: (map['is_blocked'] as int? ?? 0) == 1,
      isBlockedBy: (map['is_blocked_by'] as int? ?? 0) == 1,
      isLongTimeAgo: (map['is_long_time_ago'] as int? ?? 0) == 1,
    );
  }
}
