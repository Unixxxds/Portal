import 'dart:convert';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/constants.dart';
import '../../../models/chat.dart';
import '../../../services/api_service.dart';
import '../../theme.dart';
import '../../widgets/avatar_widget.dart';
import '../../widgets/badges.dart';
import '../../widgets/telegram_chat_route.dart';
import '../chat_screen.dart';

class _FeedPost {
  final int id;
  final int chatId;
  final int senderId;
  final String text;
  final String createdAt;
  final int channelId;
  final String channelTitle;
  final String channelUsername;
  final String channelAvatar;
  final String channelDescription;
  final String channelVerification;
  final int channelOwnerId;
  final int subscribersCount;
  final bool isSubscribed;
  final int viewsCount;

  const _FeedPost({
    required this.id,
    required this.chatId,
    required this.senderId,
    required this.text,
    required this.createdAt,
    required this.channelId,
    required this.channelTitle,
    required this.channelUsername,
    required this.channelAvatar,
    required this.channelDescription,
    required this.channelVerification,
    required this.channelOwnerId,
    required this.subscribersCount,
    required this.isSubscribed,
    required this.viewsCount,
  });

  factory _FeedPost.fromJson(Map<String, dynamic> json) {
    int toInt(dynamic v, [int fallback = 0]) =>
        v is int ? v : (int.tryParse(v?.toString() ?? '') ?? fallback);

    return _FeedPost(
      id: toInt(json['id']),
      chatId: toInt(json['chat_id']),
      senderId: toInt(json['sender_id']),
      text: json['text']?.toString() ?? '',
      createdAt: json['created_at']?.toString() ?? '',
      channelId: toInt(json['channel_id']),
      channelTitle: json['channel_title']?.toString() ?? 'Канал',
      channelUsername: json['channel_username']?.toString() ?? '',
      channelAvatar: json['channel_avatar']?.toString() ?? '',
      channelDescription: json['channel_description']?.toString() ?? '',
      channelVerification: json['channel_verification']?.toString() ?? 'none',
      channelOwnerId: toInt(json['channel_owner_id']),
      subscribersCount: toInt(json['subscribers_count']),
      isSubscribed: json['is_subscribed'] == true || json['is_subscribed'] == 1,
      viewsCount: toInt(json['views_count']),
    );
  }

  Chat toChannelChat() {
    return Chat(
      id: chatId,
      title: channelTitle,
      type: 'channel',
      avatar: channelAvatar,
      isChannel: true,
      ownerId: channelOwnerId,
      description: channelDescription,
      username: channelUsername,
      verification: channelVerification,
      subscribersCount: subscribersCount,
      isSubscribed: isSubscribed,
    );
  }
}

class FeedTab extends StatefulWidget {
  const FeedTab({super.key});

  @override
  State<FeedTab> createState() => _FeedTabState();
}

class _FeedTabState extends State<FeedTab> with AutomaticKeepAliveClientMixin {
  int _selectedTab = 0; // 0 = Для вас, 1 = Подписки
  final List<_FeedPost> _forYouPosts = [];
  final List<_FeedPost> _subPosts = [];
  bool _isLoadingForYou = true;
  bool _isLoadingSubs = true;
  bool _isLoadingMore = false;
  bool _hasMoreForYou = true;
  bool _hasMoreSubs = true;
  final Set<int> _expandedPostIds = {};
  final ScrollController _scrollController = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadFeed(tabIndex: 0, refresh: true);
    _loadFeed(tabIndex: 1, refresh: true);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 300) {
      _loadMore();
    }
  }

  Future<void> _loadFeed({required int tabIndex, bool refresh = false}) async {
    final tabKey = tabIndex == 1 ? 'subscriptions' : 'for_you';
    if (refresh) {
      if (mounted) {
        setState(() {
          if (tabIndex == 0) {
            _isLoadingForYou = _forYouPosts.isEmpty;
          } else {
            _isLoadingSubs = _subPosts.isEmpty;
          }
        });
      }
    }

    final raw = await ApiService.instance.getFeed(
      tab: tabKey,
      limit: 30,
      offset: 0,
    );
    if (!mounted) return;
    final parsed = raw.map(_FeedPost.fromJson).toList();
    setState(() {
      if (tabIndex == 0) {
        _forYouPosts
          ..clear()
          ..addAll(parsed);
        _isLoadingForYou = false;
        _hasMoreForYou = parsed.length >= 30;
      } else {
        _subPosts
          ..clear()
          ..addAll(parsed);
        _isLoadingSubs = false;
        _hasMoreSubs = parsed.length >= 30;
      }
    });
  }

  Future<void> _loadMore() async {
    if (_isLoadingMore) return;
    final tabIndex = _selectedTab;
    final hasMore = tabIndex == 0 ? _hasMoreForYou : _hasMoreSubs;
    if (!hasMore) return;

    final list = tabIndex == 0 ? _forYouPosts : _subPosts;
    if (list.isEmpty) return;

    setState(() => _isLoadingMore = true);
    final raw = await ApiService.instance.getFeed(
      tab: tabIndex == 1 ? 'subscriptions' : 'for_you',
      limit: 30,
      offset: list.length,
    );
    if (!mounted) return;
    final parsed = raw.map(_FeedPost.fromJson).toList();
    setState(() {
      list.addAll(parsed);
      if (tabIndex == 0) {
        _hasMoreForYou = parsed.length >= 30;
      } else {
        _hasMoreSubs = parsed.length >= 30;
      }
      _isLoadingMore = false;
    });
  }

  String _formatCompactCount(int count) {
    if (count >= 1000000) {
      final v = (count / 1000000).toStringAsFixed(1);
      return '${v.endsWith('.0') ? v.substring(0, v.length - 2) : v}M';
    }
    if (count >= 1000) {
      final v = (count / 1000).toStringAsFixed(1);
      return '${v.endsWith('.0') ? v.substring(0, v.length - 2) : v}K';
    }
    return count.toString();
  }

  String _formatRelativeTime(String raw) {
    if (raw.trim().isEmpty) return '';
    try {
      var s = raw.trim();
      if (RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}').hasMatch(s)) {
        s = '${s.replaceFirst(' ', 'T')}Z';
      } else if (RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$').hasMatch(s)) {
        s = '${s}Z';
      }
      final dt = DateTime.parse(s).toLocal();
      final diff = DateTime.now().difference(dt);
      if (diff.inMinutes < 1) return 'сейчас';
      if (diff.inMinutes < 60) return '${diff.inMinutes}м';
      if (diff.inHours < 24) return '${diff.inHours}ч';
      if (diff.inDays < 7) return '${diff.inDays}д';
      const months = [
        'янв', 'фев', 'мар', 'апр', 'мая', 'июн',
        'июл', 'авг', 'сен', 'окт', 'ноя', 'дек',
      ];
      return '${dt.day} ${months[dt.month - 1]}';
    } catch (_) {
      return '';
    }
  }

  _ParsedPostContent _parsePostContent(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('[PORTAL_PHOTO]:')) {
      try {
        final jsonStr = trimmed.substring('[PORTAL_PHOTO]:'.length).trim();
        final map = jsonDecode(jsonStr) as Map<String, dynamic>;
        final caption = map['caption']?.toString() ?? '';
        final List<String> urls = [];
        if (map['urls'] is List) {
          for (final u in (map['urls'] as List)) {
            final formatted = AppConstants.formatMediaUrl(u.toString());
            if (formatted.isNotEmpty) urls.add(formatted);
          }
        }
        final singleUrl = map['url']?.toString() ?? '';
        if (urls.isEmpty && singleUrl.isNotEmpty) {
          final formatted = AppConstants.formatMediaUrl(singleUrl);
          if (formatted.isNotEmpty) urls.add(formatted);
        }
        return _ParsedPostContent(text: caption, photoUrls: urls);
      } catch (_) {}
    }
    if (trimmed.startsWith('[PORTAL_VOICE]:')) {
      return const _ParsedPostContent(text: '🎤 Голосовое сообщение');
    }
    if (trimmed.startsWith('[PORTAL_STICKER]:')) {
      return const _ParsedPostContent(text: '🎨 Стикер');
    }
    if (trimmed.startsWith('[PORTAL_GIFT]:')) {
      return const _ParsedPostContent(text: '🎁 Подарок');
    }
    if (trimmed.startsWith('[PORTAL_GIVEAWAY]:')) {
      return const _ParsedPostContent(text: '🎉 Розыгрыш призов');
    }
    if (trimmed.startsWith('[PORTAL_FORWARD]:')) {
      try {
        final idx = trimmed.indexOf('{');
        if (idx != -1) {
          final map = jsonDecode(trimmed.substring(idx)) as Map<String, dynamic>;
          final inner = map['text']?.toString() ?? '';
          if (inner.isNotEmpty) return _parsePostContent(inner);
        }
      } catch (_) {}
    }
    return _ParsedPostContent(text: trimmed);
  }

  void _openPostInChannel(_FeedPost post) {
    HapticFeedback.selectionClick();
    final channelChat = post.toChannelChat();
    Navigator.of(context, rootNavigator: true).push(
      TelegramChatRoute(
        builder: (_) => ChatScreen(
          chat: channelChat,
          initialMessageId: post.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final posts = _selectedTab == 0 ? _forYouPosts : _subPosts;
    final isLoading = _selectedTab == 0 ? _isLoadingForYou : _isLoadingSubs;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Top segmented pill ("Для вас" | "Подписки")
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: Center(
                child: Container(
                  width: 244,
                  height: 38,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1C1C1E),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Stack(
                    children: [
                      AnimatedAlign(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        alignment: _selectedTab == 0
                            ? Alignment.centerLeft
                            : Alignment.centerRight,
                        child: FractionallySizedBox(
                          widthFactor: 0.5,
                          heightFactor: 1.0,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF2C2C2E),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                if (_selectedTab != 0) {
                                  HapticFeedback.selectionClick();
                                  setState(() => _selectedTab = 0);
                                }
                              },
                              behavior: HitTestBehavior.opaque,
                              child: Center(
                                child: Text(
                                  'Для вас',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: _selectedTab == 0
                                        ? Colors.white
                                        : const Color(0xFF8E8E93),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                if (_selectedTab != 1) {
                                  HapticFeedback.selectionClick();
                                  setState(() => _selectedTab = 1);
                                  _loadFeed(tabIndex: 1, refresh: true);
                                }
                              },
                              behavior: HitTestBehavior.opaque,
                              child: Center(
                                child: Text(
                                  'Подписки',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: _selectedTab == 1
                                        ? Colors.white
                                        : const Color(0xFF8E8E93),
                                  ),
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
            ),

            // Feed posts list
            Expanded(
              child: isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: AppTheme.accentBlue,
                      ),
                    )
                  : posts.isEmpty
                      ? RefreshIndicator(
                          onRefresh: () => _loadFeed(
                            tabIndex: _selectedTab,
                            refresh: true,
                          ),
                          color: AppTheme.accentBlue,
                          backgroundColor: const Color(0xFF1C1C1E),
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              SizedBox(
                                height:
                                    MediaQuery.of(context).size.height * 0.55,
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 32,
                                    ),
                                    child: Text(
                                      _selectedTab == 1
                                          ? 'Вы пока не подписаны ни на один канал с постами'
                                          : 'В каналах пока нет публикаций',
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        fontFamily: AppTheme.fontText,
                                        fontSize: 15,
                                        color: Color(0xFF8E8E93),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: () => _loadFeed(
                            tabIndex: _selectedTab,
                            refresh: true,
                          ),
                          color: AppTheme.accentBlue,
                          backgroundColor: const Color(0xFF1C1C1E),
                          child: ListView.separated(
                            controller: _scrollController,
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.only(bottom: 105),
                            itemCount: posts.length + (_isLoadingMore ? 1 : 0),
                            separatorBuilder: (_, __) => Divider(
                              height: 1,
                              thickness: 0.5,
                              color: Colors.white.withOpacity(0.08),
                            ),
                            itemBuilder: (context, index) {
                              if (index >= posts.length) {
                                return const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 18),
                                  child: Center(
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppTheme.accentBlue,
                                    ),
                                  ),
                                );
                              }
                              return _buildPostCard(posts[index]);
                            },
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPostCard(_FeedPost post) {
    final parsed = _parsePostContent(post.text);
    final isExpanded = _expandedPostIds.contains(post.id);
    final isVerified = post.channelVerification != 'none' &&
        post.channelVerification.isNotEmpty;
    final subCountLabel =
        '${_formatCompactCount(post.subscribersCount)} подписчиков';
    final viewsLabel = _formatCompactCount(post.viewsCount);
    final timeLabel = _formatRelativeTime(post.createdAt);
    final isLongText = parsed.text.length > 210 ||
        '\n'.allMatches(parsed.text).length >= 5;

    return InkWell(
      onTap: () => _openPostInChannel(post),
      splashColor: const Color(0x14FFFFFF),
      highlightColor: const Color(0x0AFFFFFF),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Channel Header Row
            Row(
              children: [
                AvatarWidget(
                  avatarUrl: post.channelAvatar,
                  title: post.channelTitle,
                  size: 40,
                  isChannel: true,
                  verification: post.channelVerification,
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
                              post.channelTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          if (isVerified) ...[
                            const SizedBox(width: 4),
                            VerificationBadge(
                              verification: post.channelVerification,
                              size: 16,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subCountLabel,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 12.5,
                          color: Color(0xFF8E8E93),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.remove_red_eye_rounded,
                      size: 14,
                      color: Color(0xFF8E8E93),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      viewsLabel,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 12.5,
                        color: Color(0xFF8E8E93),
                      ),
                    ),
                    if (timeLabel.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Text(
                        timeLabel,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 12.5,
                          color: Color(0xFF8E8E93),
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: Color(0xFF8E8E93),
                    ),
                  ],
                ),
              ],
            ),

            // Post Text Body
            if (parsed.text.isNotEmpty) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(left: 50),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      parsed.text,
                      maxLines: isExpanded ? null : 6,
                      overflow: isExpanded
                          ? TextOverflow.visible
                          : TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 15,
                        height: 1.38,
                        color: Colors.white,
                      ),
                    ),
                    if (isLongText && !isExpanded) ...[
                      const SizedBox(height: 4),
                      GestureDetector(
                        onTap: () {
                          setState(() => _expandedPostIds.add(post.id));
                        },
                        child: const Text(
                          'Показать ещё',
                          style: TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: Color(0xFF8E8E93),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            // Post Media Preview
            if (parsed.photoUrls.isNotEmpty) ...[
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.only(left: 50),
                child: parsed.photoUrls.length == 1
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: CachedNetworkImage(
                          imageUrl: parsed.photoUrls.first,
                          width: double.infinity,
                          height: 220,
                          fit: BoxFit.cover,
                          placeholder: (_, __) => Container(
                            height: 220,
                            color: const Color(0xFF1C1C1E),
                          ),
                          errorWidget: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      )
                    : SizedBox(
                        height: 210,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: parsed.photoUrls.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: CachedNetworkImage(
                                imageUrl: parsed.photoUrls[idx],
                                width: 175,
                                height: 210,
                                fit: BoxFit.cover,
                                placeholder: (_, __) => Container(
                                  width: 175,
                                  height: 210,
                                  color: const Color(0xFF1C1C1E),
                                ),
                                errorWidget: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ParsedPostContent {
  final String text;
  final List<String> photoUrls;

  const _ParsedPostContent({
    required this.text,
    this.photoUrls = const [],
  });
}

