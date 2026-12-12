import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/chat_provider.dart';
import '../../services/websocket_service.dart';
import '../theme.dart';
import '../widgets/frozen_account_sheet.dart';
import '../widgets/liquid_glass_tab_bar.dart';
import 'tabs/chats_tab.dart';
import 'tabs/contacts_tab.dart';
import 'tabs/calls_tab.dart';
import 'tabs/feed_tab.dart';
import 'tabs/settings_tab.dart';
import 'tabs/profile_tab.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  int _activeTabIndex = 3; // Default to Chats tab (index 3)
  late final PageController _pageController;
  bool _isFrozenSheetOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pageController = PageController(initialPage: _activeTabIndex);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chatProvider = context.read<ChatProvider>();
      final authProvider = context.read<AuthProvider>();
      chatProvider.init(onUserLoaded: (user) {
        authProvider.setCurrentUser(user);
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      WebSocketService.instance.ensureConnected();
      final chatProvider = context.read<ChatProvider>();
      final authProvider = context.read<AuthProvider>();
      chatProvider.syncBootstrap(
        silent: true,
        onUserLoaded: (user) => authProvider.setCurrentUser(user),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    super.dispose();
  }

  void _onTabSelected(int index) {
    if (_activeTabIndex != index) {
      setState(() => _activeTabIndex = index);
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final chatProvider = context.watch<ChatProvider>();
    final isFrozen = context.watch<AuthProvider>().currentUser?.isFrozen ?? false;
    final totalUnread = chatProvider.chats.fold<int>(0, (acc, c) => acc + c.unreadCount);

    if (isFrozen && !_isFrozenSheetOpen) {
      _isFrozenSheetOpen = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await FrozenAccountSheet.show(context);
        if (mounted) {
          _isFrozenSheetOpen = false;
        }
      });
    }

    return Scaffold(
      backgroundColor: AppTheme.appBg,
      body: Stack(
        children: [
          // 6 Tab Panes with PageView
          PageView(
            controller: _pageController,
            physics: const NeverScrollableScrollPhysics(), // tab navigation via bottom bar
            children: [
              const ContactsTab(),
              const FeedTab(),
              const CallsTab(),
              ChatsTab(onOpenProfile: () => _onTabSelected(5)),
              SettingsTab(onOpenProfile: () => _onTabSelected(5)),
              const ProfileTab(),
            ],
          ),

          // Floating Apple iOS Liquid Glass Tab Bar at the bottom
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: LiquidGlassTabBar(
                selectedIndex: _activeTabIndex,
                onTabSelected: _onTabSelected,
                totalUnreadCount: totalUnread,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

