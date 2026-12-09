import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/call_service.dart';
import '../theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/badges.dart';

class TelegramCallRoute<T> extends PageRouteBuilder<T> {
  TelegramCallRoute({required WidgetBuilder builder})
      : super(
          opaque: false,
          barrierColor: Colors.black87,
          transitionDuration: const Duration(milliseconds: 340),
          reverseTransitionDuration: const Duration(milliseconds: 260),
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return FadeTransition(
              opacity: curved,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
                child: child,
              ),
            );
          },
        );
}

class CallScreen extends StatefulWidget {
  const CallScreen({super.key});

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;
  Timer? _autoCloseTimer;
  bool _popped = false;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();
    CallService.instance.addListener(_onCallChanged);
  }

  void _onCallChanged() {
    if (!mounted) return;
    final state = CallService.instance.state;
    if (state == CallState.ended && _autoCloseTimer == null) {
      _autoCloseTimer = Timer(const Duration(milliseconds: 950), _closeScreen);
    } else if (state == CallState.idle && !_popped) {
      _closeScreen();
    }
    setState(() {});
  }

  void _closeScreen() {
    if (_popped || !mounted) return;
    _popped = true;
    _autoCloseTimer?.cancel();
    CallService.instance.resetToIdle();
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _autoCloseTimer?.cancel();
    CallService.instance.removeListener(_onCallChanged);
    _pulseController.dispose();
    super.dispose();
  }

  String _statusLabel(CallService call) {
    switch (call.state) {
      case CallState.ringing:
        return 'звонок';
      case CallState.incoming:
        return 'входящий звонок';
      case CallState.connecting:
        return 'Соединение';
      case CallState.connected:
        return call.formattedDuration;
      case CallState.ended:
        return call.endReasonText;
      case CallState.idle:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final call = CallService.instance;
    final peer = call.peer;
    if (peer == null) {
      return const SizedBox.shrink();
    }

    final isConnected = call.state == CallState.connected;
    final isIncoming = call.state == CallState.incoming;
    final isEnded = call.state == CallState.ended;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          call.endCall();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0A0C10),
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Ambient animated gradient background
            AnimatedContainer(
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0.0, -0.25),
                  radius: 1.15,
                  colors: isConnected
                      ? const [
                          Color(0xFF132A24),
                          Color(0xFF0D1419),
                          Color(0xFF08090C),
                        ]
                      : isEnded
                          ? const [
                              Color(0xFF1B1416),
                              Color(0xFF0D0E12),
                              Color(0xFF08090C),
                            ]
                          : const [
                              Color(0xFF162133),
                              Color(0xFF0E121B),
                              Color(0xFF08090C),
                            ],
                ),
              ),
            ),

            SafeArea(
              child: Column(
                children: [
                  const Spacer(flex: 3),

                  // Center avatar with smooth pulsing waves
                  SizedBox(
                    width: 220,
                    height: 220,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (!isEnded)
                          AnimatedBuilder(
                            animation: _pulseController,
                            builder: (context, _) {
                              return Stack(
                                alignment: Alignment.center,
                                children: [
                                  _buildPulseRing(
                                    progress: _pulseController.value,
                                    isConnected: isConnected,
                                  ),
                                  _buildPulseRing(
                                    progress: (_pulseController.value + 0.5) % 1.0,
                                    isConnected: isConnected,
                                  ),
                                ],
                              );
                            },
                          ),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: isConnected
                                  ? const Color(0x5534E89E)
                                  : const Color(0x2EFFFFFF),
                              width: 1.5,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x66000000),
                                blurRadius: 30,
                                offset: Offset(0, 10),
                              ),
                            ],
                          ),
                          child: AvatarWidget(
                            avatarUrl: peer.avatar,
                            title: peer.name,
                            size: 124,
                            showStoryRing: false,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  // User name
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (VerificationBadge.isVerified(peer.verification)) ...[
                          VerificationBadge(
                            verification: peer.verification,
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            peer.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 27,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.4,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 8),

                  // Animated call status ("звонок" -> "Соединение" -> "00:00")
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    transitionBuilder: (child, anim) {
                      return FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0, 0.15),
                            end: Offset.zero,
                          ).animate(anim),
                          child: child,
                        ),
                      );
                    },
                    child: Text(
                      _statusLabel(call),
                      key: ValueKey('${call.state}_${isConnected ? "timer" : "txt"}'),
                      style: TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 16,
                        fontWeight: isConnected ? FontWeight.w600 : FontWeight.w400,
                        color: isConnected
                            ? const Color(0xFF4BE39E)
                            : const Color(0xB3FFFFFF),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),

                  const Spacer(flex: 4),

                  // Bottom call controls
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 0, 28, 34),
                    child: isIncoming
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _buildCircleControl(
                                icon: Icons.call_end_rounded,
                                label: 'Отклонить',
                                backgroundColor: const Color(0xFFFF3B30),
                                iconColor: Colors.white,
                                onTap: () {
                                  HapticFeedback.mediumImpact();
                                  call.declineIncomingCall();
                                },
                              ),
                              _buildCircleControl(
                                icon: Icons.call_rounded,
                                label: 'Ответить',
                                backgroundColor: const Color(0xFF34C759),
                                iconColor: Colors.white,
                                onTap: () {
                                  HapticFeedback.mediumImpact();
                                  call.acceptIncomingCall();
                                },
                              ),
                            ],
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _buildCircleControl(
                                icon: call.isSpeakerOn
                                    ? Icons.volume_up_rounded
                                    : Icons.volume_down_rounded,
                                label: 'Динамик',
                                backgroundColor: call.isSpeakerOn
                                    ? Colors.white
                                    : const Color(0x1EFFFFFF),
                                iconColor: call.isSpeakerOn
                                    ? Colors.black
                                    : Colors.white,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  call.toggleSpeaker();
                                },
                              ),
                              _buildCircleControl(
                                icon: call.isMuted
                                    ? Icons.mic_off_rounded
                                    : Icons.mic_rounded,
                                label: call.isMuted ? 'Вкл. микр.' : 'Микрофон',
                                backgroundColor: call.isMuted
                                    ? Colors.white
                                    : const Color(0x1EFFFFFF),
                                iconColor: call.isMuted
                                    ? Colors.black
                                    : Colors.white,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  call.toggleMute();
                                },
                              ),
                              _buildCircleControl(
                                icon: Icons.call_end_rounded,
                                label: 'Завершить',
                                backgroundColor: const Color(0xFFFF3B30),
                                iconColor: Colors.white,
                                onTap: () {
                                  HapticFeedback.mediumImpact();
                                  call.endCall();
                                },
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPulseRing({
    required double progress,
    required bool isConnected,
  }) {
    final scale = 0.62 + progress * 0.42;
    final opacity = (1.0 - progress) * (isConnected ? 0.22 : 0.38);
    final color = isConnected
        ? const Color(0xFF34E89E)
        : const Color(0xFF5CA6FF);

    return Transform.scale(
      scale: scale,
      child: Container(
        width: 210,
        height: 210,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: color.withOpacity(opacity.clamp(0.0, 1.0)),
            width: 2.0,
          ),
          color: color.withOpacity((opacity * 0.22).clamp(0.0, 1.0)),
        ),
      ),
    );
  }

  Widget _buildCircleControl({
    required IconData icon,
    required String label,
    required Color backgroundColor,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTap: onTap,
          child: ClipOval(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: backgroundColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  color: iconColor,
                  size: 28,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(
            fontFamily: AppTheme.fontText,
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: Color(0xB3FFFFFF),
          ),
        ),
      ],
    );
  }
}

