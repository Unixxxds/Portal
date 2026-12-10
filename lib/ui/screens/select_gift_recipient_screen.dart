import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../core/user_activity_helper.dart';
import '../../models/chat.dart';
import '../../models/user_gift.dart';
import '../../providers/auth_provider.dart';
import '../../providers/chat_provider.dart';
import '../../services/api_service.dart';
import '../theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/badges.dart';
import '../widgets/gift_visuals.dart';

class SelectGiftRecipientScreen extends StatefulWidget {
  final UserGift gift;

  const SelectGiftRecipientScreen({
    super.key,
    required this.gift,
  });

  @override
  State<SelectGiftRecipientScreen> createState() =>
      _SelectGiftRecipientScreenState();
}

class _SelectGiftRecipientScreenState extends State<SelectGiftRecipientScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmAndTransfer(Chat targetChat) async {
    final targetUserId = targetChat.participantId ?? 0;
    if (targetUserId <= 0) return;

    HapticFeedback.selectionClick();
    final giftNumber =
        widget.gift.nftNumber > 0 ? widget.gift.nftNumber : widget.gift.id;
    final giftLabel = widget.gift.modelName.isNotEmpty
        ? '${widget.gift.giftName} ($giftNumber)'
        : '${widget.gift.giftName} #$giftNumber';

    final currentSparks = context.read<AuthProvider>().currentUser?.sparks ?? 0;
    final hasEnoughSparks = currentSparks >= 50;
    bool isTransferring = false;

    final transferred = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withOpacity(0.68),
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return Dialog(
              backgroundColor: Colors.transparent,
              insetPadding: const EdgeInsets.symmetric(horizontal: 28),
              child: Container(
                padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
                decoration: BoxDecoration(
                  color: const Color(0xFF16181F),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.12),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.45),
                      blurRadius: 28,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 78,
                      height: 78,
                      decoration: GiftVisuals.getBackdropDecoration(
                        backdropName: widget.gift.backdropName,
                        backdropGradient: widget.gift.backdropGradient,
                        giftName: widget.gift.giftName,
                        giftId: widget.gift.giftId,
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Center(
                        child: GiftModelWidget(
                          gift: widget.gift,
                          size: 62,
                          animate: true,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Передать NFT?',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Вы передадите $giftLabel пользователю ${targetChat.title}.\nКомиссия за передачу: 50 Sparks.\nПосле подтверждения вернуть подарок будет невозможно.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 14,
                        height: 1.38,
                        color: Colors.white.withOpacity(0.76),
                      ),
                    ),
                    if (!hasEnoughSparks) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Недостаточно Sparks (баланс: $currentSparks, требуется 50)',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFFF453A),
                        ),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              onPressed: isTransferring
                                  ? null
                                  : () => Navigator.of(dialogCtx).pop(false),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFFF3B30),
                                foregroundColor: Colors.white,
                                disabledBackgroundColor:
                                    const Color(0xFFFF3B30).withOpacity(0.5),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              child: const Text(
                                'Отмена',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              onPressed: (isTransferring || !hasEnoughSparks)
                                  ? null
                                  : () async {
                                      setDialogState(() {
                                        isTransferring = true;
                                      });
                                      final res =
                                          await ApiService.instance.transferGift(
                                        giftRecordId: widget.gift.id,
                                        recipientId: targetUserId,
                                      );
                                      if (!dialogCtx.mounted) return;
                                      if (res['success'] == true) {
                                        if (mounted) {
                                          context.read<AuthProvider>().deductSparks(50);
                                        }
                                        HapticFeedback.mediumImpact();
                                        Navigator.of(dialogCtx).pop(true);
                                      } else {
                                        setDialogState(() {
                                          isTransferring = false;
                                        });
                                        final errMsg = (res['error'] ??
                                                'Не удалось передать подарок')
                                            .toString();
                                        if (mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(content: Text(errMsg)),
                                          );
                                        }
                                      }
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.black,
                                disabledBackgroundColor:
                                    Colors.white.withOpacity(0.7),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              child: isTransferring
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.black,
                                      ),
                                    )
                                  : const Text(
                                      'Передать',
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
            );
          },
        );
      },
    );

    if (transferred == true && mounted) {
      await context.read<ChatProvider>().syncBootstrap(silent: true);
      if (!mounted) return;
      Navigator.of(context).pop(targetChat);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUserId = context.watch<AuthProvider>().currentUser?.id ?? 0;
    final chatProvider = context.watch<ChatProvider>();

    final directUsers = chatProvider.chats.where((c) {
      if (!c.isDirect || c.isPortalService || c.isBot) return false;
      final pid = c.participantId ?? 0;
      if (pid <= 0 || pid == currentUserId) return false;
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase().replaceFirst(RegExp(r'^@+'), '');
      return c.title.toLowerCase().contains(q) ||
          (c.username != null && c.username!.toLowerCase().contains(q));
    }).toList();

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Header matching ChatsTab
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: SizedBox(
                height: 36,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).pop(),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1D24),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withOpacity(0.1),
                              width: 1,
                            ),
                          ),
                          child: const Center(
                            child: Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const Center(
                      child: Text(
                        'Выберите пользователя',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Search bar matching ChatsTab
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              child: Container(
                height: 38,
                decoration: BoxDecoration(
                  color: const Color(0xFF1C1C1E),
                  borderRadius: BorderRadius.circular(19),
                ),
                child: TextField(
                  controller: _searchController,
                  onChanged: (val) => setState(() => _searchQuery = val.trim()),
                  style: const TextStyle(
                    fontFamily: AppTheme.fontText,
                    fontSize: 15,
                    color: Colors.white,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Поиск',
                    hintStyle: const TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 15,
                      color: Color(0xFF8E8E93),
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: Color(0xFF8E8E93),
                      size: 20,
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? GestureDetector(
                            onTap: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                            child: const Icon(
                              Icons.close_rounded,
                              color: Color(0xFF8E8E93),
                              size: 18,
                            ),
                          )
                        : null,
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 9),
                  ),
                ),
              ),
            ),

            // Users list
            Expanded(
              child: directUsers.isEmpty
                  ? Center(
                      child: Text(
                        _searchQuery.isNotEmpty
                            ? 'Пользователи не найдены'
                            : 'Нет доступных чатов с пользователями',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 15,
                          color: Color(0xFF8E8E93),
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: directUsers.length,
                      separatorBuilder: (_, __) => Padding(
                        padding: const EdgeInsets.only(left: 78),
                        child: Divider(
                          height: 0.5,
                          thickness: 0.5,
                          color: Colors.white.withOpacity(0.08),
                        ),
                      ),
                      itemBuilder: (context, index) {
                        final chat = directUsers[index];
                        final verification = chat.effectiveVerification;
                        final isVerified =
                            verification != 'none' && verification.isNotEmpty;
                        final subtitle = (chat.username != null &&
                                chat.username!.trim().isNotEmpty)
                            ? (chat.username!.startsWith('@')
                                ? chat.username!
                                : '@${chat.username!}')
                            : UserActivityHelper.formatActivity(
                                isOnline: chat.isOnline,
                                lastSeen: chat.lastSeen,
                                isActivityHidden: chat.isActivityHidden,
                                isLongTimeAgo: chat.isLongTimeAgo,
                              );

                        return InkWell(
                          onTap: () => _confirmAndTransfer(chat),
                          splashColor: const Color(0x1AFFFFFF),
                          highlightColor: const Color(0x0FFFFFFF),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                AvatarWidget(
                                  avatarUrl: chat.avatar,
                                  title: chat.title,
                                  size: 50,
                                  isOnline: chat.isOnline,
                                  userId: chat.participantId,
                                  verification: verification,
                                ),
                                const SizedBox(width: 14),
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
                                              verification: verification,
                                              size: 18.5,
                                            ),
                                            const SizedBox(width: 5),
                                          ],
                                          Flexible(
                                            child: Text(
                                              chat.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontFamily:
                                                    AppTheme.fontDisplay,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -0.2,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                          if (chat.isPremium) ...[
                                            const SizedBox(width: 5),
                                            const PremiumBadge(size: 18.5),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontText,
                                          fontSize: 13.5,
                                          color: chat.isOnline &&
                                                  (chat.username == null ||
                                                      chat.username!.isEmpty)
                                              ? const Color(0xFF3390EC)
                                              : const Color(0xFF8E8E93),
                                        ),
                                      ),
                                    ],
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
    );
  }
}
