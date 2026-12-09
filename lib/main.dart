import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'core/constants.dart';
import 'models/chat.dart';
import 'providers/auth_provider.dart';
import 'providers/chat_provider.dart';
import 'services/api_service.dart';
import 'services/call_service.dart';
import 'services/media_cache_service.dart';
import 'services/optimization_service.dart';
import 'services/push_notification_service.dart';
import 'ui/theme.dart';
import 'ui/screens/call_screen.dart';
import 'ui/screens/chat_screen.dart';
import 'ui/screens/login_screen.dart';
import 'ui/screens/main_screen.dart';
import 'ui/screens/user_profile_screen.dart';
import 'ui/widgets/force_update_modal.dart';
import 'ui/widgets/telegram_chat_route.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Background pre-warming of gift assets & disk cache
  MediaCacheService.instance.precacheGifts();

  // Initialize optimization settings
  await OptimizationService.instance.init();

  // Initialize push notification system
  await PushNotificationService.instance.init(navKey: rootNavigatorKey);

  // Initialize WebRTC call listener for incoming calls
  CallService.instance.init();
  CallService.instance.onIncomingCall = (_, __) {
    rootNavigatorKey.currentState?.push(
      TelegramCallRoute(builder: (_) => const CallScreen()),
    );
  };

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AuthProvider()..checkAuth()),
        ChangeNotifierProvider(create: (_) => ChatProvider()),
      ],
      child: const PortalApp(),
    ),
  );
}

class PortalApp extends StatelessWidget {
  const PortalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: rootNavigatorKey,
      title: 'Portal',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      builder: (context, child) {
        return ListenableBuilder(
          listenable: CallService.instance,
          builder: (context, _) {
            final call = CallService.instance;
            final showBanner = call.isMinimized &&
                call.peer != null &&
                call.state != CallState.idle &&
                call.state != CallState.ended;

            return Column(
              children: [
                if (showBanner) const _ActiveCallTopBanner(),
                if (child != null)
                  Expanded(
                    child: showBanner
                        ? MediaQuery.removePadding(
                            context: context,
                            removeTop: true,
                            child: child,
                          )
                        : child,
                  ),
              ],
            );
          },
        );
      },
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  static const MethodChannel _deepLinkChannel = MethodChannel('portal/deeplink');
  bool _askedPermission = false;
  bool _updateDialogShown = false;
  String? _pendingDeepLink;

  @override
  void initState() {
    super.initState();
    _checkForAppUpdate();
    _initDeepLinks();
  }

  Future<void> _initDeepLinks() async {
    if (kIsWeb || !Platform.isAndroid) return;
    _deepLinkChannel.setMethodCallHandler((call) async {
      if (call.method == 'onLink' && call.arguments is String) {
        _handleIncomingDeepLink(call.arguments as String);
      }
    });
    try {
      final initial = await _deepLinkChannel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.isNotEmpty) {
        _handleIncomingDeepLink(initial);
      }
    } catch (_) {}
  }

  void _handleIncomingDeepLink(String rawUrl) {
    if (!mounted) return;
    final auth = context.read<AuthProvider>();
    if (auth.status != AuthStatus.authenticated) {
      _pendingDeepLink = rawUrl;
      return;
    }
    _openDeepLink(rawUrl);
  }

  void _consumePendingDeepLink() {
    final pending = _pendingDeepLink;
    if (pending == null || pending.isEmpty) return;
    _pendingDeepLink = null;
    _openDeepLink(pending);
  }

  Future<void> _openDeepLink(String rawUrl) async {
    try {
      final uri = Uri.tryParse(rawUrl);
      if (uri == null) return;

      String username = (uri.queryParameters['username'] ?? uri.queryParameters['u'] ?? '').trim();
      if (username.isEmpty && uri.pathSegments.isNotEmpty) {
        username = uri.pathSegments.first.trim();
      }
      username = username.replaceFirst(RegExp(r'^@+'), '');
      if (username.isEmpty) return;

      final resolved = await ApiService.instance.resolvePublicUsername(username);
      if (!mounted || resolved == null || resolved['entity'] is! Map) return;

      final type = resolved['type']?.toString() ?? 'user';
      final entity = Map<String, dynamic>.from(resolved['entity'] as Map);
      final nav = rootNavigatorKey.currentState;
      if (nav == null) return;

      if (type == 'channel') {
        final chatId = (entity['chat_id'] as num?)?.toInt() ?? 0;
        if (chatId <= 0) return;
        final fresh = await ApiService.instance.getChannel(chatId);
        if (!mounted) return;
        final chat = Chat(
          id: chatId,
          title: (fresh?['title'] ?? entity['title'] ?? username).toString(),
          username: (fresh?['username'] ?? entity['username'] ?? username).toString(),
          avatar: (fresh?['avatar'] ?? entity['avatar'] ?? '').toString(),
          type: 'channel',
          isChannel: true,
          isSubscribed: fresh?['is_subscribed'] == true || fresh?['is_subscribed'] == 1,
          subscribersCount: (fresh?['subscribers_count'] as num?)?.toInt() ??
              (entity['subscribers_count'] as num?)?.toInt() ??
              0,
          verification: (fresh?['verification'] ?? entity['verification'] ?? 'none').toString(),
        );
        nav.push(TelegramChatRoute(builder: (_) => ChatScreen(chat: chat)));
      } else {
        final userId = (entity['id'] as num?)?.toInt() ?? 0;
        if (userId <= 0) return;
        final first = (entity['first_name'] ?? '').toString();
        final last = (entity['last_name'] ?? '').toString();
        final fullName = '$first $last'.trim();
        final uname = (entity['username'] ?? username).toString();
        final chat = Chat(
          id: 0,
          participantId: userId,
          title: fullName.isNotEmpty ? fullName : '@$uname',
          username: uname,
          avatar: (entity['avatar'] ?? '').toString(),
          type: 'direct',
          verification: (entity['verification'] ?? 'none').toString(),
          isPremium: entity['is_premium'] == true,
        );
        nav.push(TelegramChatRoute(builder: (_) => UserProfileScreen(chat: chat)));
      }
    } catch (_) {}
  }

  Future<void> _checkForAppUpdate() async {
    if (kIsWeb || !Platform.isAndroid || _updateDialogShown) return;
    try {
      final info = await PackageInfo.fromPlatform();
      final currentBuild = int.tryParse(info.buildNumber) ?? 1;

      final res = await Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
        ),
      ).get('${AppConstants.baseUrl}/api/app/version');

      if (!mounted || res.data is! Map) return;
      final data = Map<String, dynamic>.from(res.data as Map);
      final latestBuild = data['latest_build'] is int
          ? data['latest_build'] as int
          : int.tryParse(data['latest_build']?.toString() ?? '') ?? 0;
      final apkUrl = data['apk_url']?.toString().trim() ?? '';
      final version = data['version']?.toString().trim() ?? '';
      final changelog = data['changelog']?.toString() ?? '';

      if (latestBuild > currentBuild && apkUrl.isNotEmpty && !_updateDialogShown) {
        _updateDialogShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final navCtx = rootNavigatorKey.currentContext ?? context;
          if (navCtx.mounted) {
            ForceUpdateModal.show(
              navCtx,
              version: version,
              apkUrl: apkUrl,
              changelog: changelog,
            );
          }
        });
      }
    } catch (_) {}
  }

  void _checkAndRequestPush() {
    if (!_askedPermission) {
      _askedPermission = true;
      PushNotificationService.instance.requestPermissionAndRegister();
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    switch (auth.status) {
      case AuthStatus.checking:
      case AuthStatus.initial:
        return Scaffold(
          backgroundColor: AppTheme.appBg,
          body: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset(
                  'lib/assets/logo.png',
                  height: 56,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => const Icon(
                    Icons.flash_on_rounded,
                    size: 56,
                    color: AppTheme.accentBlue,
                  ),
                ),
                const SizedBox(height: 28),
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    color: AppTheme.accentBlue,
                    strokeWidth: 2,
                  ),
                ),
              ],
            ),
          ),
        );

      case AuthStatus.authenticated:
        // As requested: prompt user for push notifications as soon as they enter the app!
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _checkAndRequestPush();
          _consumePendingDeepLink();
        });
        return const MainScreen();

      case AuthStatus.unauthenticated:
        return const LoginScreen();
    }
  }
}

class _ActiveCallTopBanner extends StatelessWidget {
  const _ActiveCallTopBanner();

  @override
  Widget build(BuildContext context) {
    final call = CallService.instance;
    final peer = call.peer;
    if (peer == null) return const SizedBox.shrink();

    final topPad = MediaQuery.of(context).padding.top;
    final isConnected = call.state == CallState.connected;
    final statusText = isConnected
        ? call.formattedDuration
        : (call.state == CallState.connecting ? 'Соединение' : 'звонок');

    return Material(
      color: Colors.transparent,
      child: GestureDetector(
        onTap: () {
          HapticFeedback.lightImpact();
          call.expandCall();
          rootNavigatorKey.currentState?.push(
            TelegramCallRoute(
              builder: (_) => const CallScreen(),
              fromTopBanner: true,
            ),
          );
        },
        child: Container(
          width: double.infinity,
          height: topPad + 26,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isConnected
                  ? const [
                      Color(0xFF154E37),
                      Color(0xFF238659),
                      Color(0xFF186443),
                    ]
                  : const [
                      Color(0xFF18365A),
                      Color(0xFF24578C),
                      Color(0xFF19416B),
                    ],
            ),
          ),
          child: Stack(
            children: [
              // Subtle flowing wave glow along the bottom edge
              Positioned.fill(
                child: CustomPaint(
                  painter: _TopCallWavePainter(
                    color: isConnected
                        ? const Color(0x3858F0A5)
                        : const Color(0x3866B2FF),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6, left: 16, right: 16),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          peer.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        statusText,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontText,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: Color(0xCCFFFFFF),
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TopCallWavePainter extends CustomPainter {
  final Color color;
  _TopCallWavePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height * 0.72)
      ..quadraticBezierTo(
        size.width * 0.28,
        size.height * 0.96,
        size.width * 0.54,
        size.height * 0.76,
      )
      ..quadraticBezierTo(
        size.width * 0.80,
        size.height * 0.58,
        size.width,
        size.height * 0.82,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant _TopCallWavePainter oldDelegate) =>
      oldDelegate.color != color;
}
