import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/optimization_service.dart';
import '../theme.dart';

class OptimizationScreen extends StatefulWidget {
  const OptimizationScreen({super.key});

  @override
  State<OptimizationScreen> createState() => _OptimizationScreenState();
}

class _OptimizationScreenState extends State<OptimizationScreen> {
  @override
  void initState() {
    super.initState();
    OptimizationService.instance.init();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Colors.white,
            size: 20,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Оптимизация',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 60),
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 14, bottom: 8),
            child: Text(
              'ВИЗУАЛЬНЫЕ ЭФФЕКТЫ',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF8E8E93),
                letterSpacing: 0.3,
              ),
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1C1C1E),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0x1AFFFFFF),
                width: 0.8,
              ),
            ),
            child: ValueListenableBuilder<bool>(
              valueListenable: OptimizationService.instance.giftBubblesEnabled,
              builder: (context, enabled, _) {
                return InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    OptimizationService.instance.setGiftBubblesEnabled(!enabled);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Color(0xFFFF9500),
                                Color(0xFFFF5E3A),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.bubble_chart_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Пузыри подарков',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontText,
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w500,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Пузыри с подарками вокруг аватарки в профилях',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontText,
                                  color: Color(0xFF8E8E93),
                                  fontSize: 12.5,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        CupertinoSwitch(
                          value: enabled,
                          activeColor: const Color(0xFF34C759),
                          trackColor: const Color(0xFF39393D),
                          thumbColor: Colors.white,
                          onChanged: (val) {
                            HapticFeedback.selectionClick();
                            OptimizationService.instance.setGiftBubblesEnabled(val);
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Text(
              'Отключение визуальных эффектов снижает нагрузку на устройство и экономит заряд аккумулятора при просмотре профилей.',
              style: TextStyle(
                fontFamily: AppTheme.fontText,
                fontSize: 12.5,
                color: Color(0xFF8E8E93),
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
