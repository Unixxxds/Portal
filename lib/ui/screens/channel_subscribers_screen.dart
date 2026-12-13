import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import 'package:provider/provider.dart';
import '../../core/user_activity_helper.dart';
import '../../models/chat.dart';
import '../../providers/chat_provider.dart';
import '../../services/api_service.dart';
import '../theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/badges.dart';
import '../widgets/telegram_profile_route.dart';
import 'user_profile_screen.dart';

class ChannelSubscribersScreen extends StatefulWidget {
  final Chat channelChat;
  final int initialCount;

  const ChannelSubscribersScreen({
    super.key,
    required this.channelChat,
    this.initialCount = 0,
  });

  @override
  State<ChannelSubscribersScreen> createState() =>
      _ChannelSubscribersScreenState();
}

class _ChannelSubscribersScreenState extends State<ChannelSubscribersScreen> {
  List<Map<String, dynamic>> _subscribers = [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSubscribers();
  }

  Future<void> _loadSubscribers() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final list = await ApiService.instance
          .getChannelSubscribers(widget.channelChat.id);
      if (!mounted) return;
      setState(() {
        _subscribers = list;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Не удалось загрузить подписчиков';
        _isLoading = false;
      });
    }
  }

  String _subscriberDisplayName(Map<String, dynamic> m) {
    final first = (m['first_name'] ?? '').toString().trim();
    final last = (m['last_name'] ?? '').toString().trim();
    final full = '$first $last'.trim();
    if (full.isNotEmpty) return full;
    final username = (m['username'] ?? '').toString().trim();
    if (username.isNotEmpty) return '@$username';
    return 'Пользователь';
  }

  void _openSubscriberProfile(Map<String, dynamic> m) {
    final uid = int.tryParse((m['id'] ?? '').toString()) ?? 0;
    if (uid <= 0) return;
    final name = _subscriberDisplayName(m);
    final avatar = (m['avatar'] ?? '').toString();
    final username = m['username']?.toString();
    final verification = (m['verification'] ?? 'none').toString();
    final isPremium = m['is_premium'] == 1 || m['is_premium'] == true;
    final lastSeen = m['last_seen']?.toString();
    final isOnline = m['is_online'] == true || m['is_online'] == 1;

    final userChat = Chat(
      id: uid,
      type: 'private',
      participantId: uid,
      title: name,
      avatar: avatar,
      username: username,
      verification: verification,
      isPremium: isPremium,
      lastSeen: lastSeen,
      isOnline: isOnline,
      lastMessageText: '',
      lastMessageTime: '',
    );

    Navigator.of(context).push(
      TelegramProfileRoute(
        builder: (_) => UserProfileScreen(chat: userChat, fromChat: false),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final chatProvider = context.watch<ChatProvider>();

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Top bar matching reference screenshot
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.pop(context),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: Color(0xFF1C1C1E),
                        shape: BoxShape.circle,
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.chevron_left_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                    ),
                  ),
                  const Expanded(
                    child: Text(
                      'Подписчики',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 38),
                ],
              ),
            ),

            // Subscribers List
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppTheme.accentBlue,
                        strokeWidth: 2.2,
                      ),
                    )
                  : _error != null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _error!,
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontText,
                                  color: Color(0xFF8E8E93),
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextButton(
                                onPressed: _loadSubscribers,
                                child: const Text('Повторить'),
                              ),
                            ],
                          ),
                        )
                      : _subscribers.isEmpty
                          ? const Center(
                              child: Text(
                                'Нет подписчиков',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontText,
                                  color: Color(0xFF8E8E93),
                                  fontSize: 15,
                                ),
                              ),
                            )
                          : RefreshIndicator(
                              color: AppTheme.accentBlue,
                              backgroundColor: AppTheme.bgSurface2,
                              onRefresh: _loadSubscribers,
                              child: ListView.builder(
                                physics: const BouncingScrollPhysics(
                                  parent: AlwaysScrollableScrollPhysics(),
                                ),
                                padding: const EdgeInsets.only(
                                  top: 4,
                                  bottom: 32,
                                ),
                                itemCount: _subscribers.length,
                                itemBuilder: (context, index) {
                                  final m = _subscribers[index];
                                  final uid =
                                      int.tryParse((m['id'] ?? '').toString()) ??
                                          0;
                                  final name = _subscriberDisplayName(m);
                                  final avatar =
                                      (m['avatar'] ?? '').toString();
                                  final verification =
                                      (m['verification'] ?? 'none').toString();
                                  final isVerified =
                                      VerificationBadge.isVerified(verification);
                                  final isPremium = m['is_premium'] == 1 ||
                                      m['is_premium'] == true;
                                  final isFrozen = m['is_frozen'] == 1 ||
                                      m['is_frozen'] == true;
                                  final isOnline =
                                      chatProvider.isUserOnline(uid) ||
                                          m['is_online'] == true ||
                                          m['is_online'] == 1;
                                  final lastSeen = m['last_seen']?.toString();
                                  final activityText =
                                      UserActivityHelper.formatActivity(
                                    isOnline: isOnline,
                                    lastSeen: lastSeen,
                                  );

                                  return InkWell(
                                    onTap: () => _openSubscriberProfile(m),
                                    splashColor: const Color(0x0FFFFFFF),
                                    highlightColor: const Color(0x08FFFFFF),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 9,
                                          ),
                                          child: Row(
                                            children: [
                                              AvatarWidget(
                                                avatarUrl: avatar,
                                                title: name,
                                                size: 46,
                                                isOnline: false,
                                                userId: uid > 0 ? uid : null,
                                                verification: verification,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        if (isFrozen) ...[
                                                          Lottie.asset(
                                                            'lib/assets/frozen_emoji.json',
                                                            width: 18,
                                                            height: 18,
                                                            repeat: true,
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                        ],
                                                        if (isVerified) ...[
                                                          VerificationBadge(
                                                            verification:
                                                                verification,
                                                            size: 17,
                                                          ),
                                                          const SizedBox(
                                                            width: 5,
                                                          ),
                                                        ],
                                                        Flexible(
                                                          child: Text(
                                                            name,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                              fontFamily:
                                                                  AppTheme
                                                                      .fontDisplay,
                                                              color:
                                                                  Colors.white,
                                                              fontSize: 16,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                              letterSpacing:
                                                                  -0.2,
                                                            ),
                                                          ),
                                                        ),
                                                        if (isPremium) ...[
                                                          const SizedBox(
                                                            width: 5,
                                                          ),
                                                          const PremiumBadge(
                                                            size: 17,
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      activityText,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontFamily:
                                                            AppTheme.fontText,
                                                        fontSize: 13.5,
                                                        fontWeight:
                                                            FontWeight.w400,
                                                        color: isOnline
                                                            ? AppTheme
                                                                .statusOnline
                                                            : const Color(
                                                                0xFF8E8E93,
                                                              ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Container(
                                          height: 0.5,
                                          margin:
                                              const EdgeInsets.only(left: 74),
                                          color: const Color(0x16FFFFFF),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
