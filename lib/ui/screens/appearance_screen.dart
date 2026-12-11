import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../providers/auth_provider.dart';
import '../theme.dart';
import '../widgets/portal_premium_sheet.dart';

class _AppIconOption {
  final String key;
  final String title;
  final String assetPath;
  final bool requiresPremium;

  const _AppIconOption({
    required this.key,
    required this.title,
    required this.assetPath,
    this.requiresPremium = false,
  });
}

class AppearanceScreen extends StatefulWidget {
  const AppearanceScreen({super.key});

  @override
  State<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends State<AppearanceScreen> {
  static const MethodChannel _iconChannel = MethodChannel('portal/app_icon');
  static const String _prefsKey = 'selected_app_icon';

  static const List<_AppIconOption> _icons = [
    _AppIconOption(
      key: 'default',
      title: 'Основная',
      assetPath: 'lib/assets/portal.png',
    ),
    _AppIconOption(
      key: 'white',
      title: 'Эстетика',
      assetPath: 'lib/assets/portal-white.jpeg',
    ),
    _AppIconOption(
      key: 'winter',
      title: 'Winter',
      assetPath: 'lib/assets/portal-winter.jpeg',
      requiresPremium: true,
    ),
    _AppIconOption(
      key: 'minecraft',
      title: 'MineCraft',
      assetPath: 'lib/assets/portal-minecraft.png',
      requiresPremium: true,
    ),
  ];

  String _selectedIconKey = 'default';
  bool _isSwitching = false;

  @override
  void initState() {
    super.initState();
    _loadCurrentIcon();
  }

  Future<void> _loadCurrentIcon() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKey);
      String? nativeIcon;
      try {
        nativeIcon = await _iconChannel.invokeMethod<String>('getAppIcon');
      } catch (_) {}

      final resolved = (nativeIcon != null && nativeIcon.isNotEmpty)
          ? nativeIcon
          : (saved ?? 'default');
      if (mounted && _icons.any((e) => e.key == resolved)) {
        setState(() => _selectedIconKey = resolved);
      }
    } catch (_) {}
  }

  Future<void> _selectIcon(_AppIconOption option, bool isPremium) async {
    if (_isSwitching) return;
    if (option.requiresPremium && !isPremium) {
      HapticFeedback.lightImpact();
      PortalPremiumSheet.show(context);
      return;
    }
    if (_selectedIconKey == option.key) return;

    HapticFeedback.mediumImpact();
    final previousKey = _selectedIconKey;
    setState(() {
      _selectedIconKey = option.key;
      _isSwitching = true;
    });

    try {
      await _iconChannel.invokeMethod('setAppIcon', {'icon': option.key});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, option.key);
    } on MissingPluginException {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, option.key);
    } catch (e) {
      if (mounted) {
        setState(() => _selectedIconKey = previousKey);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось изменить иконку приложения')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSwitching = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPremium =
        context.watch<AuthProvider>().currentUser?.isPremium ?? false;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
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
                          width: 36,
                          height: 36,
                          decoration: const BoxDecoration(
                            color: Color(0xFF1C1C1E),
                            shape: BoxShape.circle,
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
                        'Оформление',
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

            const SizedBox(height: 16),

            // Section label
            const Padding(
              padding: EdgeInsets.only(left: 32, bottom: 8),
              child: Text(
                'ИКОНКА ПРИЛОЖЕНИЯ',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF8E8E93),
                  letterSpacing: 0.5,
                ),
              ),
            ),

            // Rounded card with 4 app icons
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
              decoration: BoxDecoration(
                color: const Color(0xFF1C1C1E),
                borderRadius: BorderRadius.circular(26),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: List.generate(_icons.length, (index) {
                  final option = _icons[index];
                  final isSelected = _selectedIconKey == option.key;
                  final isLocked = option.requiresPremium && !isPremium;

                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: index == 0 ? 0 : 6,
                        right: index == _icons.length - 1 ? 0 : 6,
                      ),
                      child: GestureDetector(
                        onTap: () => _selectIcon(option, isPremium),
                        behavior: HitTestBehavior.opaque,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Container(
                                  padding: EdgeInsets.all(isSelected ? 2.5 : 0),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    border: isSelected
                                        ? Border.all(
                                            color: const Color(0xFF3390EC),
                                            width: 2.2,
                                          )
                                        : null,
                                  ),
                                  child: AspectRatio(
                                    aspectRatio: 1,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(15),
                                      child: Image.asset(
                                        option.assetPath,
                                        fit: BoxFit.cover,
                                      ),
                                    ),
                                  ),
                                ),
                                if (isLocked)
                                  Positioned(
                                    top: -4,
                                    right: -4,
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withOpacity(0.35),
                                            blurRadius: 4,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      child: const Center(
                                        child: Icon(
                                          Icons.lock_rounded,
                                          size: 13,
                                          color: Colors.black,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              option.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: AppTheme.fontText,
                                fontSize: 12.5,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: isSelected
                                    ? const Color(0xFF3390EC)
                                    : Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

