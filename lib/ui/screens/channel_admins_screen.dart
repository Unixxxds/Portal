import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/user_activity_helper.dart';
import '../../models/chat.dart';
import '../../providers/chat_provider.dart';
import '../../services/api_service.dart';
import '../theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/badges.dart';
import '../widgets/telegram_chat_route.dart';
import '../widgets/telegram_profile_route.dart';
import 'user_profile_screen.dart';

class ChannelAdminsScreen extends StatefulWidget {
  final Chat channelChat;
  final bool isOwner;

  const ChannelAdminsScreen({
    super.key,
    required this.channelChat,
    required this.isOwner,
  });

  @override
  State<ChannelAdminsScreen> createState() => _ChannelAdminsScreenState();
}

class _ChannelAdminsScreenState extends State<ChannelAdminsScreen> {
  List<Map<String, dynamic>> _admins = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadAdmins();
  }

  Future<void> _loadAdmins() async {
    setState(() => _isLoading = true);
    final list =
        await ApiService.instance.getChannelAdmins(widget.channelChat.id);
    if (!mounted) return;
    setState(() {
      _admins = list;
      _isLoading = false;
    });
  }

  String _displayName(Map<String, dynamic> m) {
    final first = (m['first_name'] ?? '').toString().trim();
    final last = (m['last_name'] ?? '').toString().trim();
    final full = '$first $last'.trim();
    if (full.isNotEmpty) return full;
    final username = (m['username'] ?? '').toString().trim();
    if (username.isNotEmpty) return '@$username';
    return 'Пользователь';
  }

  void _openUserProfile(Map<String, dynamic> m) {
    final uid = int.tryParse((m['id'] ?? '').toString()) ?? 0;
    if (uid <= 0) return;
    final userChat = Chat(
      id: uid,
      type: 'private',
      participantId: uid,
      title: _displayName(m),
      avatar: (m['avatar'] ?? '').toString(),
      username: m['username']?.toString(),
      verification: (m['verification'] ?? 'none').toString(),
      isPremium: m['is_premium'] == 1 || m['is_premium'] == true,
      lastSeen: m['last_seen']?.toString(),
      isOnline: m['is_online'] == true || m['is_online'] == 1,
      lastMessageText: '',
      lastMessageTime: '',
    );
    Navigator.of(context).push(
      TelegramProfileRoute(
        builder: (_) => UserProfileScreen(chat: userChat, fromChat: false),
      ),
    );
  }

  Future<void> _openAddAdminScreen() async {
    final existingAdminIds = _admins
        .map((a) => int.tryParse((a['id'] ?? '').toString()) ?? 0)
        .where((id) => id > 0)
        .toSet();

    final updatedAdmins =
        await Navigator.of(context).push<List<Map<String, dynamic>>>(
      TelegramChatRoute(
        builder: (_) => _AddChannelAdminScreen(
          channelChat: widget.channelChat,
          existingAdminIds: existingAdminIds,
        ),
      ),
    );

    if (updatedAdmins != null && mounted) {
      setState(() {
        _admins = updatedAdmins;
      });
    } else if (mounted) {
      _loadAdmins();
    }
  }

  Future<void> _showAdminOptions(Map<String, dynamic> m) async {
    final isRowOwner = m['is_owner'] == 1 || m['is_owner'] == true;
    if (!widget.isOwner || isRowOwner) {
      _openUserProfile(m);
      return;
    }
    final name = _displayName(m);
    final uid = int.tryParse((m['id'] ?? '').toString()) ?? 0;
    if (uid <= 0) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1C1C1E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                name,
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: const Icon(Icons.person_outline_rounded, color: Colors.white),
                title: const Text(
                  'Открыть профиль',
                  style: TextStyle(color: Colors.white, fontFamily: AppTheme.fontText),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openUserProfile(m);
                },
              ),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                leading: const Icon(Icons.person_remove_outlined, color: Color(0xFFFF3B30)),
                title: const Text(
                  'Снять права администратора',
                  style: TextStyle(color: Color(0xFFFF3B30), fontFamily: AppTheme.fontText),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  try {
                    final list = await ApiService.instance
                        .removeChannelAdmin(widget.channelChat.id, uid);
                    if (mounted) {
                      setState(() => _admins = list);
                    }
                  } catch (_) {}
                },
              ),
            ],
          ),
        ),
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
            // Top bar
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
                      'Администраторы',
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

            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppTheme.accentBlue,
                        strokeWidth: 2.2,
                      ),
                    )
                  : SingleChildScrollView(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Padding(
                            padding: EdgeInsets.only(left: 14, bottom: 8),
                            child: Text(
                              'АДМИНИСТРАТОРЫ КАНАЛА',
                              style: TextStyle(
                                fontFamily: AppTheme.fontText,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFF8E8E93),
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                          Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF1C1C1E),
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.isOwner) ...[
                                  InkWell(
                                    onTap: _openAddAdminScreen,
                                    borderRadius: BorderRadius.vertical(
                                      top: const Radius.circular(18),
                                      bottom: _admins.isEmpty
                                          ? const Radius.circular(18)
                                          : Radius.zero,
                                    ),
                                    child: const Padding(
                                      padding: EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 14,
                                      ),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 42,
                                            child: Center(
                                              child: Icon(
                                                Icons.person_add_alt_1_outlined,
                                                color: Color(0xFF0A84FF),
                                                size: 22,
                                              ),
                                            ),
                                          ),
                                          SizedBox(width: 12),
                                          Text(
                                            'Добавить администратора',
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontText,
                                              color: Color(0xFF0A84FF),
                                              fontSize: 16,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (_admins.isNotEmpty)
                                    Container(
                                      height: 0.5,
                                      margin: const EdgeInsets.only(left: 70),
                                      color: const Color(0x18FFFFFF),
                                    ),
                                ],
                                ...List.generate(_admins.length, (index) {
                                  final m = _admins[index];
                                  final uid = int.tryParse(
                                          (m['id'] ?? '').toString()) ??
                                      0;
                                  final name = _displayName(m);
                                  final avatar =
                                      (m['avatar'] ?? '').toString();
                                  final verification =
                                      (m['verification'] ?? 'none').toString();
                                  final isVerified =
                                      VerificationBadge.isVerified(verification);
                                  final isPremium = m['is_premium'] == 1 ||
                                      m['is_premium'] == true;
                                  final isRowOwner = m['is_owner'] == 1 ||
                                      m['is_owner'] == true;
                                  final isOnline =
                                      chatProvider.isUserOnline(uid) ||
                                          m['is_online'] == true ||
                                          m['is_online'] == 1;
                                  final lastSeen = m['last_seen']?.toString();
                                  final promotedBy =
                                      (m['promoted_by_name'] ?? '')
                                          .toString()
                                          .trim();

                                  final subtitle = isRowOwner
                                      ? UserActivityHelper.formatActivity(
                                          isOnline: isOnline,
                                          lastSeen: lastSeen,
                                        )
                                      : (promotedBy.isNotEmpty
                                          ? 'назначил(а) $promotedBy'
                                          : 'администратор');

                                  final isLast = index == _admins.length - 1;

                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      InkWell(
                                        onTap: () => _showAdminOptions(m),
                                        borderRadius: BorderRadius.vertical(
                                          top: (!widget.isOwner && index == 0)
                                              ? const Radius.circular(18)
                                              : Radius.zero,
                                          bottom: isLast
                                              ? const Radius.circular(18)
                                              : Radius.zero,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 10,
                                          ),
                                          child: Row(
                                            children: [
                                              AvatarWidget(
                                                avatarUrl: avatar,
                                                title: name,
                                                size: 42,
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
                                                        if (isVerified) ...[
                                                          VerificationBadge(
                                                            verification:
                                                                verification,
                                                            size: 16.5,
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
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
                                                              fontSize: 15.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                            ),
                                                          ),
                                                        ),
                                                        if (isPremium) ...[
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          const PremiumBadge(
                                                            size: 16.5,
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      subtitle,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontFamily:
                                                            AppTheme.fontText,
                                                        fontSize: 13,
                                                        color: (isRowOwner &&
                                                                isOnline)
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
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 3.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: isRowOwner
                                                      ? const Color(0x33AF52DE)
                                                      : const Color(0x3334C759),
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                    999,
                                                  ),
                                                ),
                                                child: Text(
                                                  isRowOwner
                                                      ? 'владелец'
                                                      : 'админ',
                                                  style: TextStyle(
                                                    fontFamily:
                                                        AppTheme.fontText,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: isRowOwner
                                                        ? const Color(
                                                            0xFFBF5AF2,
                                                          )
                                                        : const Color(
                                                            0xFF34C759,
                                                          ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (!isLast)
                                        Container(
                                          height: 0.5,
                                          margin:
                                              const EdgeInsets.only(left: 70),
                                          color: const Color(0x18FFFFFF),
                                        ),
                                    ],
                                  );
                                }),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddChannelAdminScreen extends StatefulWidget {
  final Chat channelChat;
  final Set<int> existingAdminIds;

  const _AddChannelAdminScreen({
    required this.channelChat,
    required this.existingAdminIds,
  });

  @override
  State<_AddChannelAdminScreen> createState() => _AddChannelAdminScreenState();
}

class _AddChannelAdminScreenState extends State<_AddChannelAdminScreen> {
  List<Map<String, dynamic>> _subscribers = [];
  bool _isLoading = true;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _loadSubscribers();
  }

  Future<void> _loadSubscribers() async {
    setState(() => _isLoading = true);
    final list =
        await ApiService.instance.getChannelSubscribers(widget.channelChat.id);
    if (!mounted) return;
    setState(() {
      _subscribers = list.where((m) {
        final uid = int.tryParse((m['id'] ?? '').toString()) ?? 0;
        final isOwner = m['is_owner'] == 1 || m['is_owner'] == true;
        return uid > 0 && !isOwner && !widget.existingAdminIds.contains(uid);
      }).toList();
      _isLoading = false;
    });
  }

  String _displayName(Map<String, dynamic> m) {
    final first = (m['first_name'] ?? '').toString().trim();
    final last = (m['last_name'] ?? '').toString().trim();
    final full = '$first $last'.trim();
    if (full.isNotEmpty) return full;
    final username = (m['username'] ?? '').toString().trim();
    if (username.isNotEmpty) return '@$username';
    return 'Пользователь';
  }

  Future<void> _confirmPromote(Map<String, dynamic> m) async {
    if (_isSubmitting) return;
    final uid = int.tryParse((m['id'] ?? '').toString()) ?? 0;
    if (uid <= 0) return;
    final name = _displayName(m);

    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.68),
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF1C1C1E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
        insetPadding: const EdgeInsets.symmetric(horizontal: 28),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.admin_panel_settings_rounded,
                color: Color(0xFF0A84FF),
                size: 38,
              ),
              const SizedBox(height: 14),
              const Text(
                'Назначить администратора?',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Вы уверены, что хотите назначить «$name» администратором? Администратор сможет публиковать сообщения в канал, а также просматривать список подписчиков и администраторов.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: AppTheme.fontText,
                  color: Color(0xFFAEAEB2),
                  fontSize: 14,
                  height: 1.38,
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2C2C2E),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text(
                          'Отменить',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                        child: const Text(
                          'Назначить',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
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
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isSubmitting = true);
    try {
      HapticFeedback.mediumImpact();
      final updatedAdmins = await ApiService.instance
          .addChannelAdmin(widget.channelChat.id, uid);
      if (!mounted) return;
      Navigator.pop(context, updatedAdmins);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSubmitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Не удалось назначить администратора: $e'),
          backgroundColor: const Color(0xFFFF3B30),
        ),
      );
    }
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
                      'Выберите подписчика',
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
            Expanded(
              child: _isLoading
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: AppTheme.accentBlue,
                        strokeWidth: 2.2,
                      ),
                    )
                  : _subscribers.isEmpty
                      ? const Center(
                          child: Text(
                            'Нет доступных подписчиков',
                            style: TextStyle(
                              fontFamily: AppTheme.fontText,
                              color: Color(0xFF8E8E93),
                              fontSize: 15,
                            ),
                          ),
                        )
                      : ListView.builder(
                          physics: const BouncingScrollPhysics(
                            parent: AlwaysScrollableScrollPhysics(),
                          ),
                          padding: const EdgeInsets.only(top: 4, bottom: 32),
                          itemCount: _subscribers.length,
                          itemBuilder: (context, index) {
                            final m = _subscribers[index];
                            final uid =
                                int.tryParse((m['id'] ?? '').toString()) ?? 0;
                            final name = _displayName(m);
                            final avatar = (m['avatar'] ?? '').toString();
                            final verification =
                                (m['verification'] ?? 'none').toString();
                            final isVerified =
                                VerificationBadge.isVerified(verification);
                            final isPremium = m['is_premium'] == 1 ||
                                m['is_premium'] == true;
                            final isOnline = chatProvider.isUserOnline(uid) ||
                                m['is_online'] == true ||
                                m['is_online'] == 1;
                            final lastSeen = m['last_seen']?.toString();
                            final activityText =
                                UserActivityHelper.formatActivity(
                              isOnline: isOnline,
                              lastSeen: lastSeen,
                            );

                            return InkWell(
                              onTap: () => _confirmPromote(m),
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
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Row(
                                                children: [
                                                  if (isVerified) ...[
                                                    VerificationBadge(
                                                      verification:
                                                          verification,
                                                      size: 17,
                                                    ),
                                                    const SizedBox(width: 5),
                                                  ],
                                                  Flexible(
                                                    child: Text(
                                                      name,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontFamily: AppTheme
                                                            .fontDisplay,
                                                        color: Colors.white,
                                                        fontSize: 16,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                    ),
                                                  ),
                                                  if (isPremium) ...[
                                                    const SizedBox(width: 5),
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
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontFamily: AppTheme.fontText,
                                                  fontSize: 13.5,
                                                  color: isOnline
                                                      ? AppTheme.statusOnline
                                                      : const Color(0xFF8E8E93),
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
                                    margin: const EdgeInsets.only(left: 74),
                                    color: const Color(0x16FFFFFF),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

