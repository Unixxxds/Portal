import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../theme.dart';
import 'badges.dart';

class PortalPremiumSheet extends StatelessWidget {
  const PortalPremiumSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => const PortalPremiumSheet(),
    );
  }

  static String _formatNextPaymentDate(String? rawUntil) {
    if (rawUntil == null || rawUntil.trim().isEmpty) {
      return 'по расписанию';
    }
    final parsed = DateTime.tryParse(rawUntil.trim());
    if (parsed == null) {
      return rawUntil.trim();
    }
    if (parsed.year >= 2099) {
      return 'Бессрочно';
    }
    final local = parsed.toLocal();
    const months = [
      'января',
      'февраля',
      'марта',
      'апреля',
      'мая',
      'июня',
      'июля',
      'августа',
      'сентября',
      'октября',
      'ноября',
      'декабря',
    ];
    return '${local.day} ${months[local.month - 1]} ${local.year} г.';
  }

  Future<void> _openPortalSite(BuildContext context) async {
    HapticFeedback.mediumImpact();
    final uri = Uri.parse('https://portalmsg.ru');
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось открыть portalmsg.ru')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final bool isPremium = user?.isPremium ?? false;
    final screenHeight = MediaQuery.of(context).size.height;

    const benefits = <_PremiumBenefit>[
      _PremiumBenefit(
        icon: CupertinoIcons.layers_alt_fill,
        iconBg: Color(0xFF007AFF),
        title: 'x2 лимиты',
        description:
            'Более 1000 каналов в списке чатов, создание до 8 каналов, 20 ботов и 10 закреплённых чатов.',
      ),
      _PremiumBenefit(
        icon: CupertinoIcons.waveform_path_ecg,
        iconBg: Color(0xFFAF52DE),
        title: 'Распознавание голоса',
        description: 'Мгновенная расшифровка голосовых сообщений в текст.',
      ),
      _PremiumBenefit(
        icon: CupertinoIcons.star_fill,
        iconBg: Color(0xFFFF9F0A),
        title: 'Значок премиума около ника',
        description:
            'Эксклюзивная звезда Portal Premium рядом с вашим именем в профиле и чатах.',
      ),
      _PremiumBenefit(
        icon: CupertinoIcons.photo_fill_on_rectangle_fill,
        iconBg: Color(0xFF30B0C7),
        title: 'Установка баннеров в свой профиль',
        description: 'Персональные обложки и баннеры в шапке вашего профиля.',
      ),
      _PremiumBenefit(
        icon: CupertinoIcons.paintbrush_fill,
        iconBg: Color(0xFFFF2D55),
        title: 'Цвет профиля',
        description:
            'Индивидуальная цветовая гамма профиля и кастомные шрифты.',
      ),
      _PremiumBenefit(
        icon: CupertinoIcons.eye_slash_fill,
        iconBg: Color(0xFF34C759),
        title: 'Отключение рекламы',
        description: 'Чистый интерфейс без рекламных блоков и объявлений.',
      ),
    ];

    return Container(
      height: screenHeight * 0.92,
      color: Colors.black,
      child: Column(
        children: [
          // Top drag handle & close button
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: Row(
              children: [
                const SizedBox(width: 36),
                Expanded(
                  child: Center(
                    child: Container(
                      width: 40,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: const Color(0x4DFFFFFF),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                ),
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      color: Color(0xFF1C1C1E),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      CupertinoIcons.xmark,
                      color: Color(0xFFAEAEB2),
                      size: 17,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Centered scrollable grey card on pure black background
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 22),
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1C1C1E),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(
                        color: const Color(0x1AFFFFFF),
                        width: 0.9,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(20, 26, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          const PremiumBadge(size: 56),
                          const SizedBox(height: 14),
                          const Text(
                            'Portal Premium',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.5,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Откройте расширенные лимиты, расшифровку голоса и полное оформление профиля',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: AppTheme.fontText,
                              fontSize: 14,
                              height: 1.38,
                              color: Color(0xFF8E8E93),
                            ),
                          ),
                          const SizedBox(height: 22),

                          // Benefits list
                          for (int i = 0; i < benefits.length; i++) ...[
                            _BenefitRow(benefit: benefits[i]),
                            if (i < benefits.length - 1)
                              const Padding(
                                padding: EdgeInsets.only(left: 52, top: 12, bottom: 12),
                                child: Divider(
                                  height: 1,
                                  thickness: 0.6,
                                  color: Color(0x14FFFFFF),
                                ),
                              ),
                          ],

                          const SizedBox(height: 26),

                          // Bottom action / active status
                          if (!isPremium)
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: () => _openPortalSite(context),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: Colors.black,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(vertical: 16),
                                  shape: const StadiumBorder(),
                                  textStyle: const TextStyle(
                                    fontFamily: AppTheme.fontText,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                child: const Text('Подключить'),
                              ),
                            )
                          else
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 16,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0x1F34C759),
                                borderRadius: BorderRadius.circular(22),
                                border: Border.all(
                                  color: const Color(0x4D34C759),
                                  width: 1,
                                ),
                              ),
                              child: Column(
                                children: [
                                  const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        CupertinoIcons.checkmark_seal_fill,
                                        color: Color(0xFF34C759),
                                        size: 20,
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        'Ваша подписка активна',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontText,
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Дата следующего платежа: ${_formatNextPaymentDate(user?.premiumUntil)}',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontText,
                                      fontSize: 13.5,
                                      color: Color(0xFFAEAEB2),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PremiumBenefit {
  final IconData icon;
  final Color iconBg;
  final String title;
  final String description;

  const _PremiumBenefit({
    required this.icon,
    required this.iconBg,
    required this.title,
    required this.description,
  });
}

class _BenefitRow extends StatelessWidget {
  final _PremiumBenefit benefit;

  const _BenefitRow({required this.benefit});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: benefit.iconBg,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(
            benefit.icon,
            color: Colors.white,
            size: 20,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                benefit.title,
                style: const TextStyle(
                  fontFamily: AppTheme.fontText,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                benefit.description,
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

