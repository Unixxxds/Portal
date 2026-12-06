import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';
import '../../core/constants.dart';
import '../../models/chat.dart';
import '../../services/api_service.dart';
import '../screens/chat_screen.dart';
import '../theme.dart';
import 'avatar_widget.dart';
import 'telegram_chat_route.dart';

class GiveawayCardWidget extends StatefulWidget {
  final Map<String, dynamic> initialPayload;

  const GiveawayCardWidget({
    super.key,
    required this.initialPayload,
  });

  @override
  State<GiveawayCardWidget> createState() => _GiveawayCardWidgetState();
}

class _GiveawayCardWidgetState extends State<GiveawayCardWidget> {
  Map<String, dynamic>? _liveGiveaway;
  bool _isParticipating = false;
  bool _isSubmitting = false;

  int get _giveawayId {
    final v = _liveGiveaway?['id'] ?? widget.initialPayload['giveawayId'];
    if (v is int) return v;
    return int.tryParse(v?.toString() ?? '') ?? 0;
  }

  @override
  void initState() {
    super.initState();
    _loadLiveState();
  }

  Future<void> _loadLiveState() async {
    final id = _giveawayId;
    if (id <= 0) return;
    final data = await ApiService.instance.getGiveaway(id);
    if (!mounted || data == null) return;
    setState(() {
      _liveGiveaway = data;
      _isParticipating = data['is_participating'] == true;
    });
  }

  Future<void> _handleParticipate() async {
    final id = _giveawayId;
    if (id <= 0 || _isSubmitting || _isParticipating) return;

    setState(() => _isSubmitting = true);
    try {
      final res = await ApiService.instance.participateInGiveaway(id);
      if (!mounted) return;
      final giveaway = res['giveaway'] is Map
          ? Map<String, dynamic>.from(res['giveaway'] as Map)
          : null;
      setState(() {
        if (giveaway != null) {
          _liveGiveaway = giveaway;
          _isParticipating = giveaway['is_participating'] == true;
        } else {
          _isParticipating = true;
        }
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _openRequiredChannel() async {
    final reqChannel = _liveGiveaway?['required_channel'] is Map
        ? Map<String, dynamic>.from(_liveGiveaway!['required_channel'] as Map)
        : null;

    final chatIdRaw = reqChannel?['chat_id'] ?? widget.initialPayload['requiredChannelChatId'];
    final chatId = chatIdRaw is int ? chatIdRaw : int.tryParse(chatIdRaw?.toString() ?? '') ?? 0;
    if (chatId <= 0) return;

    final fresh = await ApiService.instance.getChannel(chatId);
    if (!mounted) return;

    final title = (fresh?['title'] ??
            reqChannel?['title'] ??
            widget.initialPayload['requiredChannelTitle'] ??
            'Канал')
        .toString();
    final username = (fresh?['username'] ??
            reqChannel?['username'] ??
            widget.initialPayload['requiredChannelUsername'] ??
            '')
        .toString();
    final avatar = (fresh?['avatar'] ??
            reqChannel?['avatar'] ??
            widget.initialPayload['requiredChannelAvatar'] ??
            '')
        .toString();

    final targetChat = Chat(
      id: chatId,
      title: title,
      username: username,
      avatar: avatar,
      type: 'channel',
      isChannel: true,
      isSubscribed: fresh?['is_subscribed'] == true || fresh?['is_subscribed'] == 1,
      subscribersCount: (fresh?['subscribers_count'] as num?)?.toInt() ?? 0,
    );

    Navigator.of(context).push(
      TelegramChatRoute(builder: (_) => ChatScreen(chat: targetChat)),
    );
  }

  String _prizeText() {
    final source = _liveGiveaway ?? widget.initialPayload;
    final type = (source['prize_type'] ?? source['prizeType'] ?? '').toString();
    final winners = int.tryParse(
          (source['winner_count'] ?? source['winnerCount'] ?? 1).toString(),
        ) ??
        1;

    if (type == 'premium') {
      final months = int.tryParse(
            (source['premium_months'] ?? source['premiumMonths'] ?? 1).toString(),
          ) ??
          1;
      final durationStr = months == 12
          ? '1 год'
          : (months == 1 ? '1 месяц' : '$months месяца');
      final subWord = winners == 1
          ? 'подписка'
          : (winners >= 2 && winners <= 4 ? 'подписки' : 'подписок');
      return '$winners $subWord Portal Premium на $durationStr.';
    } else if (type == 'sparks') {
      final amount = source['sparks_amount'] ?? source['sparksAmount'] ?? 0;
      return '$amount Sparks ($winners ${_winnerWord(winners)}).';
    } else if (type == 'gift') {
      final gName = (source['gift_name'] ?? source['giftName'] ?? 'Подарок').toString();
      return '$winners × подарок «$gName».';
    }
    return 'Призовой розыгрыш';
  }

  String _winnerWord(int count) {
    final mod10 = count % 10;
    final mod100 = count % 100;
    if (mod10 == 1 && mod100 != 11) return 'победитель';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return 'победителя';
    return 'победителей';
  }

  String _formatEndDate() {
    final source = _liveGiveaway ?? widget.initialPayload;
    final raw = (source['ends_at'] ?? source['endsAt'] ?? '').toString();
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return '';
    const months = [
      'янв', 'фев', 'мар', 'апр', 'май', 'июн',
      'июл', 'авг', 'сен', 'окт', 'ноя', 'дек'
    ];
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]} в $h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final source = _liveGiveaway ?? widget.initialPayload;
    final winnersCount = int.tryParse(
          (source['winner_count'] ?? source['winnerCount'] ?? 1).toString(),
        ) ??
        1;
    final status = (source['status'] ?? 'active').toString();
    final isCompleted = status == 'completed';
    final isWinner = _liveGiveaway?['is_winner'] == true;

    final reqChannel = _liveGiveaway?['required_channel'] is Map
        ? Map<String, dynamic>.from(_liveGiveaway!['required_channel'] as Map)
        : null;
    final channelTitle = (reqChannel?['title'] ??
            widget.initialPayload['requiredChannelTitle'] ??
            'Канал')
        .toString();
    final channelAvatar = AppConstants.formatMediaUrl(
      (reqChannel?['avatar'] ?? widget.initialPayload['requiredChannelAvatar'] ?? '').toString(),
    );

    final customTitle = (source['title'] ?? '').toString().trim();
    final customDesc = (source['description'] ?? '').toString().trim();
    final customCond = (source['conditions_text'] ?? source['conditionsText'] ?? '').toString().trim();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
              decoration: BoxDecoration(
                color: const Color(0x6B1C1E26),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: const Color(0x2BFFFFFF),
                  width: 1.0,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Top animation + xN badge
                  Stack(
                    alignment: Alignment.bottomCenter,
                    clipBehavior: Clip.none,
                    children: [
                      SizedBox(
                        width: 112,
                        height: 112,
                        child: Lottie.asset(
                          'lib/assets/giveaway.json',
                          repeat: !isCompleted,
                          fit: BoxFit.contain,
                        ),
                      ),
                      Positioned(
                        bottom: 2,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF2B8AEF),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'x$winnersCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              fontFamily: AppTheme.fontDisplay,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  const Text(
                    'Розыгрыш призов',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700,
                      fontFamily: AppTheme.fontDisplay,
                    ),
                  ),
                  if (customTitle.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      customTitle,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    _prizeText(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.9),
                      fontSize: 14.5,
                      height: 1.3,
                    ),
                  ),
                  if (customDesc.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      customDesc,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.72),
                        fontSize: 13.5,
                        height: 1.3,
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),
                  const Text(
                    'Участники',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      fontFamily: AppTheme.fontDisplay,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Все подписчики канала:',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.85),
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Blurred maximally rounded channel pill
                  GestureDetector(
                    onTap: _openRequiredChannel,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(6, 5, 14, 5),
                          decoration: BoxDecoration(
                            color: const Color(0x30FFFFFF),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0x38FFFFFF),
                              width: 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AvatarWidget(
                                avatarUrl: channelAvatar,
                                title: channelTitle,
                                size: 28,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  channelTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  if (customCond.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      customCond,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.72),
                        fontSize: 13,
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),
                  const Text(
                    'Дата объявления победителей',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      fontFamily: AppTheme.fontDisplay,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _formatEndDate(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.9),
                      fontSize: 14.5,
                    ),
                  ),

                  if (isCompleted && isWinner) ...[
                    const SizedBox(height: 10),
                    const Text(
                      '🎉 Поздравляем! Вы победили!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Color(0xFF34C759),
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),

                  // Maximally rounded Participate button
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton(
                      onPressed: (isCompleted || _isParticipating || _isSubmitting)
                          ? null
                          : _handleParticipate,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isCompleted
                            ? const Color(0x33FFFFFF)
                            : (_isParticipating
                                ? const Color(0xFF34C759).withOpacity(0.28)
                                : const Color(0xFF0A84FF)),
                        disabledBackgroundColor: isCompleted
                            ? const Color(0x28FFFFFF)
                            : const Color(0xFF34C759).withOpacity(0.28),
                        elevation: 0,
                        shape: const StadiumBorder(),
                      ),
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              isCompleted
                                  ? 'Розыгрыш завершён'
                                  : (_isParticipating ? 'Вы участвуете' : 'Участвовать'),
                              style: TextStyle(
                                color: isCompleted
                                    ? Colors.white70
                                    : (_isParticipating ? const Color(0xFF34C759) : Colors.white),
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                fontFamily: AppTheme.fontDisplay,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
