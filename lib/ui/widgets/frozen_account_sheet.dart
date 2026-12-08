import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../theme.dart';

class FrozenAccountSheet extends StatefulWidget {
  const FrozenAccountSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withOpacity(0.75),
      builder: (_) => const FrozenAccountSheet(),
    );
  }

  @override
  State<FrozenAccountSheet> createState() => _FrozenAccountSheetState();
}

class _FrozenAccountSheetState extends State<FrozenAccountSheet> {
  bool _isLoggingOut = false;

  String _formatUntil(String? rawUntil) {
    if (rawUntil == null || rawUntil.trim().isEmpty) {
      return 'Ограничение действует до момента снятия блокировки администрацией.';
    }
    final parsed = DateTime.tryParse(rawUntil.trim());
    if (parsed == null) {
      return 'Ограничение действует до ${rawUntil.trim()}.';
    }
    final formatted = DateFormat('d MMMM yyyy, HH:mm', 'ru').format(parsed.toLocal());
    return 'Ограничение действует до $formatted.';
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;

    // Auto-dismiss if account was unfrozen while modal is open
    if (user != null && !user.isFrozen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context, rootNavigator: true).canPop()) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      });
    }

    final reasonText = (user?.frozenReason != null && user!.frozenReason!.trim().isNotEmpty)
        ? user.frozenReason!.trim()
        : 'Ваш аккаунт был временно заморожен администрацией за нарушение правил сообщества Portal.';
    final untilText = _formatUntil(user?.frozenUntil);

    return PopScope(
      canPop: false,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: const Color(0xFF1A1D24),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: const Color(0x1AFFFFFF),
                width: 0.8,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x99000000),
                  blurRadius: 32,
                  offset: Offset(0, 12),
                ),
              ],
            ),
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Top handle
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0x3DFFFFFF),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 22),

                // Frozen account illustration
                Image.asset(
                  'lib/assets/frozen-account.png',
                  width: 92,
                  height: 92,
                  fit: BoxFit.contain,
                ),
                const SizedBox(height: 18),

                const Text(
                  'Ваш аккаунт временно заморожен',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 22),

                _FrozenInfoRow(
                  icon: CupertinoIcons.exclamationmark_shield,
                  iconColor: const Color(0xFFFF453A),
                  iconBg: const Color(0x26FF453A),
                  title: 'Нарушение условий',
                  description: reasonText,
                ),
                const SizedBox(height: 16),

                const _FrozenInfoRow(
                  icon: CupertinoIcons.lock,
                  iconColor: Color(0xFF0A84FF),
                  iconBg: Color(0x260A84FF),
                  title: 'Доступ ограничен',
                  description:
                      'Использование мессенджера, отправка сообщений, создание групп и каналов заблокированы.',
                ),
                const SizedBox(height: 16),

                _FrozenInfoRow(
                  icon: CupertinoIcons.hourglass,
                  iconColor: const Color(0xFFBF5AF2),
                  iconBg: const Color(0x26BF5AF2),
                  title: 'Снятие ограничений',
                  description: untilText,
                ),
                const SizedBox(height: 24),

                // Logout button only (no appeal button)
                TextButton.icon(
                  onPressed: _isLoggingOut
                      ? null
                      : () async {
                          setState(() => _isLoggingOut = true);
                          if (Navigator.of(context, rootNavigator: true).canPop()) {
                            Navigator.of(context, rootNavigator: true).pop();
                          }
                          await auth.logout(context: context);
                        },
                  icon: _isLoggingOut
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF8E8E93),
                          ),
                        )
                      : const Icon(
                          Icons.logout_rounded,
                          size: 18,
                          color: Color(0xFFAEAEB2),
                        ),
                  label: const Text(
                    'Выйти из аккаунта',
                    style: TextStyle(
                      fontFamily: AppTheme.fontText,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFFAEAEB2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FrozenInfoRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color iconBg;
  final String title;
  final String description;

  const _FrozenInfoRow({
    required this.icon,
    required this.iconColor,
    required this.iconBg,
    required this.title,
    required this.description,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: iconBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: iconColor.withOpacity(0.35), width: 0.8),
          ),
          child: Icon(icon, color: iconColor, size: 18),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontFamily: AppTheme.fontText,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                description,
                style: const TextStyle(
                  fontFamily: AppTheme.fontText,
                  fontSize: 13.5,
                  height: 1.35,
                  color: Color(0xFF8E8E93),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

