import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../services/call_service.dart';
import '../theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/badges.dart';

class TelegramCallRoute<T> extends PageRouteBuilder<T> {
  final bool fromTopBanner;

  TelegramCallRoute({
    required WidgetBuilder builder,
    this.fromTopBanner = false,
  }) : super(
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
            if (fromTopBanner) {
              return FadeTransition(
                opacity: curved,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, -0.18),
                    end: Offset.zero,
                  ).animate(curved),
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.92, end: 1.0).animate(curved),
                    child: child,
                  ),
                ),
              );
            }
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
    with TickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  Timer? _autoCloseTimer;
  bool _popped = false;

  // Swipe-down to minimize
  double _dragY = 0.0;
  late final AnimationController _snapBackCtrl;
  double _snapStartY = 0.0;

  // Voice blobs (1:1 Telegram BlobDrawable algorithm)
  final _TelegramBlob _outerBlob = _TelegramBlob(
    nPoints: 10,
    minRadius: 20,
    maxRadius: 44,
    speed: 1.0,
    rotationSpeed: -0.36,
    alpha: 0.15,
  );
  final _TelegramBlob _innerBlob = _TelegramBlob(
    nPoints: 8,
    minRadius: 12,
    maxRadius: 28,
    speed: 1.32,
    rotationSpeed: 0.48,
    alpha: 0.24,
  );
  double _currentAmplitude = 0.0;

  // Choreographed Microphone Mute Pill Spring State (1:1 from reference HTML)
  static const double _circleSize = 36.0;
  static const double _iconSize = 18.0;
  static const double _iconLeftCollapsed = (_circleSize - _iconSize) / 2.0;
  static const double _iconLeftExpanded = 13.0;
  static const double _textGap = 7.0;

  String _pillPhase = 'hidden'; // 'hidden' | 'entering' | 'expanded' | 'collapsing'
  double _pillPop = 0.0;
  double _pillPopVel = 0.0;
  double _pillPopTarget = 0.0;
  double _pillExpand = 0.0;
  double _pillExpandVel = 0.0;
  double _pillExpandTarget = 0.0;
  double _pillDelayTimer = 0.0;
  bool _wasAnyMuted = false;
  String _lastMuteMessage = 'Вы выключили микрофон';

  @override
  void initState() {
    super.initState();
    final call = CallService.instance;
    _wasAnyMuted = call.isMuted || call.isPeerMuted;
    if (_wasAnyMuted) {
      _lastMuteMessage = _resolveMuteMessage(call);
      _pillPhase = 'expanded';
      _pillPop = 1.0;
      _pillPopTarget = 1.0;
      _pillExpand = 1.0;
      _pillExpandTarget = 1.0;
    }

    _snapBackCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        setState(() {
          _dragY = _snapStartY * (1.0 - Curves.easeOutCubic.transform(_snapBackCtrl.value));
        });
      });

    _ticker = createTicker(_onTick)..start();
    CallService.instance.addListener(_onCallChanged);
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 0.016
        : ((elapsed - _lastTick).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    _lastTick = elapsed;

    final call = CallService.instance;
    double targetAmp = 0.0;
    if (call.state == CallState.connected) {
      targetAmp = call.audioLevel;
    } else if (call.state == CallState.ringing || call.state == CallState.connecting) {
      targetAmp = 0.14 + 0.08 * math.sin(elapsed.inMilliseconds / 420.0);
    }

    final smoothing = targetAmp > _currentAmplitude ? 11.5 : 5.2;
    _currentAmplitude += (targetAmp - _currentAmplitude) * math.min(1.0, dt * smoothing);

    _outerBlob.update(dt, _currentAmplitude);
    _innerBlob.update(dt, _currentAmplitude);
    _updateMutePill(dt);

    if (mounted) {
      setState(() {});
    }
  }

  void _setMutePillState(bool muted) {
    if (muted) {
      _pillPhase = 'entering';
      _pillPopTarget = 1.0;
      _pillExpandTarget = 0.0;
      _pillDelayTimer = 0.14;
    } else {
      _pillPhase = 'collapsing';
      _pillDelayTimer = 0.0;
      _pillExpandTarget = 0.0;
    }
  }

  List<double> _stepSpring(
    double value,
    double velocity,
    double target,
    double stiffness,
    double damping,
    double dt,
  ) {
    final force = (target - value) * stiffness;
    final accel = force - velocity * damping;
    final nextVel = velocity + accel * dt;
    final nextVal = value + nextVel * dt;
    return [nextVal, nextVel];
  }

  void _updateMutePill(double dt) {
    if (_pillPhase == 'entering') {
      _pillDelayTimer -= dt;
      if (_pillDelayTimer <= 0) {
        _pillPhase = 'expanded';
        _pillExpandTarget = 1.0;
      }
    }

    if (_pillPhase == 'collapsing') {
      if (_pillExpand < 0.12) {
        _pillPopTarget = 0.0;
      }
      if (_pillPop < 0.01 && _pillExpand < 0.01) {
        _pillPhase = 'hidden';
        _pillPop = 0.0;
        _pillPopVel = 0.0;
        _pillExpand = 0.0;
        _pillExpandVel = 0.0;
      }
    }

    final popRes = _stepSpring(_pillPop, _pillPopVel, _pillPopTarget, 300.0, 22.0, dt);
    _pillPop = popRes[0];
    _pillPopVel = popRes[1];

    final expRes = _stepSpring(_pillExpand, _pillExpandVel, _pillExpandTarget, 210.0, 23.0, dt);
    _pillExpand = expRes[0];
    _pillExpandVel = expRes[1];
  }

  String _resolveMuteMessage(CallService call) {
    if (call.isPeerMuted) {
      final name = call.peer?.name.trim() ?? '';
      return name.isNotEmpty
          ? '$name выключил микрофон'
          : 'Собеседник выключил микрофон';
    }
    return 'Вы выключили микрофон';
  }

  void _onCallChanged() {
    if (!mounted) return;
    final call = CallService.instance;
    final anyMuted = call.isMuted || call.isPeerMuted;
    if (anyMuted) {
      _lastMuteMessage = _resolveMuteMessage(call);
    }
    if (anyMuted != _wasAnyMuted) {
      _wasAnyMuted = anyMuted;
      _setMutePillState(anyMuted);
    }
    if (call.state == CallState.ended && _autoCloseTimer == null) {
      _autoCloseTimer = Timer(const Duration(milliseconds: 950), _closeScreen);
    } else if (call.state == CallState.idle && !_popped) {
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

  void _minimizeScreen() {
    if (_popped || !mounted) return;
    final state = CallService.instance.state;
    if (state == CallState.incoming || state == CallState.ended || state == CallState.idle) {
      return;
    }
    _popped = true;
    CallService.instance.minimizeCall();
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _autoCloseTimer?.cancel();
    CallService.instance.removeListener(_onCallChanged);
    _ticker.dispose();
    _snapBackCtrl.dispose();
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
    final canMinimize = !isIncoming && !isEnded && call.state != CallState.idle;

    final double visibleScale = isEnded
        ? 0.0
        : (isConnected
            ? (0.14 + _currentAmplitude * 0.92)
            : (0.20 + _currentAmplitude * 0.55));
    final double avatarScale = 1.0 + _currentAmplitude * 0.026;
    final double dragScale = (1.0 - (_dragY / 1400.0)).clamp(0.88, 1.0);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (canMinimize) {
            _minimizeScreen();
          } else {
            call.endCall();
          }
        }
      },
      child: GestureDetector(
        onVerticalDragUpdate: canMinimize
            ? (details) {
                if (details.delta.dy > 0 || _dragY > 0) {
                  setState(() {
                    _dragY = (_dragY + details.delta.dy).clamp(0.0, 420.0);
                  });
                }
              }
            : null,
        onVerticalDragEnd: canMinimize
            ? (details) {
                final vel = details.primaryVelocity ?? 0.0;
                if (_dragY > 110.0 || vel > 600.0) {
                  _minimizeScreen();
                } else {
                  _snapStartY = _dragY;
                  _snapBackCtrl.forward(from: 0.0);
                }
              }
            : null,
        child: Transform.translate(
          offset: Offset(0, _dragY),
          child: Transform.scale(
            scale: dragScale,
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
                        // Subtle top bar with drag handle & minimize button
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                          child: SizedBox(
                            height: 36,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (canMinimize)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: GestureDetector(
                                      onTap: _minimizeScreen,
                                      child: Container(
                                        width: 36,
                                        height: 36,
                                        decoration: const BoxDecoration(
                                          color: Color(0x1AFFFFFF),
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                          color: Colors.white,
                                          size: 24,
                                        ),
                                      ),
                                    ),
                                  ),
                                if (canMinimize)
                                  Container(
                                    width: 38,
                                    height: 4.5,
                                    decoration: BoxDecoration(
                                      color: const Color(0x3DFFFFFF),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),

                        const Spacer(flex: 2),

                        // Center avatar with Telegram Voice Blob Effect
                        SizedBox(
                          width: 240,
                          height: 240,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              if (!isEnded && visibleScale > 0.01)
                                Positioned.fill(
                                  child: CustomPaint(
                                    painter: _VoiceBlobPainter(
                                      outerBlob: _outerBlob,
                                      innerBlob: _innerBlob,
                                      baseRadius: 64.0,
                                      ampScale: visibleScale,
                                      blobColor: isConnected
                                          ? const Color(0xFF34E89E)
                                          : const Color(0xFF5CA6FF),
                                    ),
                                  ),
                                ),
                              Transform.scale(
                                scale: avatarScale,
                                child: Container(
                                  padding: const EdgeInsets.all(3),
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
                                    size: 128,
                                    showStoryRing: false,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 16),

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

                        const Spacer(flex: 3),

                        // Choreographed Mute Pill Toast above bottom buttons
                        SizedBox(
                          height: 40,
                          child: Center(
                            child: _buildMutePill(),
                          ),
                        ),
                        const SizedBox(height: 20),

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
          ),
        ),
      ),
    );
  }

  Widget _buildMutePill() {
    final popVal = math.max(0.0, _pillPop);
    final expVal = math.max(0.0, _pillExpand);

    if (popVal <= 0.004 && expVal <= 0.004) {
      return const SizedBox.shrink();
    }

    const TextStyle textStyle = TextStyle(
      fontFamily: AppTheme.fontText,
      fontSize: 14,
      fontWeight: FontWeight.w500,
      letterSpacing: -0.15,
      color: Colors.white,
    );
    final tp = TextPainter(
      text: TextSpan(text: _lastMuteMessage, style: textStyle),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    )..layout();
    final double expandedWidth =
        (_iconLeftExpanded + _iconSize + _textGap + tp.width + 16.0)
            .clamp(160.0, MediaQuery.of(context).size.width - 36.0);
    final double currentWidth = _circleSize + (expandedWidth - _circleSize) * expVal;
    final double scale = 0.45 + 0.55 * popVal;
    final double opacity = (popVal * 1.15).clamp(0.0, 1.0);

    final double iconLeft = _iconLeftCollapsed +
        (_iconLeftExpanded - _iconLeftCollapsed) * expVal.clamp(0.0, 1.0);
    final double glideTilt = math.sin(expVal.clamp(0.0, 1.0) * math.pi) * -0.12;

    final double textStartX = iconLeft + _iconSize + _textGap;
    final double availableTextWidth = math.max(0.0, currentWidth - textStartX - 4.0);
    final double textProgress = ((expVal - 0.06) / 0.78).clamp(0.0, 1.0);
    final double textShift = (1.0 - textProgress) * -8.0;

    return Opacity(
      opacity: opacity,
      child: Transform.scale(
        scale: scale,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              width: currentWidth,
              height: _circleSize,
              decoration: BoxDecoration(
                color: const Color(0x3DFFFFFF),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Stack(
                children: [
                  Positioned(
                    left: iconLeft,
                    top: (_circleSize - _iconSize) / 2.0,
                    width: _iconSize,
                    height: _iconSize,
                    child: Transform.rotate(
                      angle: glideTilt,
                      child: const Icon(
                        Icons.mic_off_rounded,
                        color: Colors.white,
                        size: 17,
                      ),
                    ),
                  ),
                  Positioned(
                    left: textStartX,
                    top: 0,
                    bottom: 0,
                    width: availableTextWidth,
                    child: ClipRect(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Opacity(
                          opacity: textProgress,
                          child: Transform.translate(
                            offset: Offset(textShift, 0),
                            child: Text(
                              _lastMuteMessage,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              softWrap: false,
                              style: textStyle,
                            ),
                          ),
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

class _TelegramBlob {
  final int nPoints;
  final double minRadius;
  final double maxRadius;
  final double speed;
  final double rotationSpeed;
  final double alpha;

  final math.Random _rng = math.Random();
  double rotation = 0.0;
  late final List<double> radius;
  late final List<double> radiusNext;
  late final List<double> angle;
  late final List<double> angleNext;
  late final List<double> progress;
  late final List<double> pointSpeed;

  _TelegramBlob({
    required this.nPoints,
    required this.minRadius,
    required this.maxRadius,
    required this.speed,
    required this.rotationSpeed,
    required this.alpha,
  }) {
    rotation = _rng.nextDouble() * math.pi * 2;
    radius = List<double>.filled(nPoints, 0.0);
    radiusNext = List<double>.filled(nPoints, 0.0);
    angle = List<double>.filled(nPoints, 0.0);
    angleNext = List<double>.filled(nPoints, 0.0);
    progress = List<double>.filled(nPoints, 0.0);
    pointSpeed = List<double>.filled(nPoints, 0.0);

    for (int i = 0; i < nPoints; i++) {
      _generatePoint(i, init: true);
      progress[i] = _rng.nextDouble();
    }
  }

  void _generatePoint(int i, {bool init = false}) {
    final step = (math.pi * 2) / nPoints;
    final baseAngle = i * step;
    final randAngle = baseAngle + (_rng.nextDouble() - 0.5) * step * 0.42;
    final randRadius = minRadius + _rng.nextDouble() * (maxRadius - minRadius);

    if (init) {
      radius[i] = randRadius;
      angle[i] = randAngle;
    } else {
      radius[i] = radiusNext[i];
      angle[i] = angleNext[i];
    }

    radiusNext[i] = minRadius + _rng.nextDouble() * (maxRadius - minRadius);
    angleNext[i] = baseAngle + (_rng.nextDouble() - 0.5) * step * 0.42;
    pointSpeed[i] = speed * (0.75 + _rng.nextDouble() * 0.55);
    progress[i] = 0.0;
  }

  void update(double dt, double amplitude) {
    final speedBoost = 0.65 + amplitude * 1.45;
    rotation += rotationSpeed * dt * (0.6 + amplitude * 1.1);

    for (int i = 0; i < nPoints; i++) {
      progress[i] += dt * pointSpeed[i] * speedBoost;
      if (progress[i] >= 1.0) {
        _generatePoint(i);
      }
    }
  }

  void draw(
    Canvas canvas,
    Offset center,
    double baseRadius,
    double ampScale,
    Color color,
  ) {
    final pts = <Offset>[];
    for (int i = 0; i < nPoints; i++) {
      final p = progress[i].clamp(0.0, 1.0);
      final ease = p < 0.5 ? 2 * p * p : 1.0 - math.pow(-2 * p + 2, 2) / 2.0;

      final rOffset = radius[i] + (radiusNext[i] - radius[i]) * ease;
      final ang = angle[i] + (angleNext[i] - angle[i]) * ease + rotation;

      final r = baseRadius + rOffset * ampScale;
      pts.add(Offset(
        center.dx + math.cos(ang) * r,
        center.dy + math.sin(ang) * r,
      ));
    }

    final path = Path();
    for (int i = 0; i < nPoints; i++) {
      final p0 = pts[(i - 1 + nPoints) % nPoints];
      final p1 = pts[i];
      final p2 = pts[(i + 1) % nPoints];
      final p3 = pts[(i + 2) % nPoints];

      final cp1x = p1.dx + (p2.dx - p0.dx) / 6.0;
      final cp1y = p1.dy + (p2.dy - p0.dy) / 6.0;
      final cp2x = p2.dx - (p3.dx - p1.dx) / 6.0;
      final cp2y = p2.dy - (p3.dy - p1.dy) / 6.0;

      if (i == 0) {
        path.moveTo(p1.dx, p1.dy);
      }
      path.cubicTo(cp1x, cp1y, cp2x, cp2y, p2.dx, p2.dy);
    }
    path.close();

    final paint = Paint()
      ..color = color.withOpacity(alpha)
      ..style = PaintingStyle.fill;
    canvas.drawPath(path, paint);
  }
}

class _VoiceBlobPainter extends CustomPainter {
  final _TelegramBlob outerBlob;
  final _TelegramBlob innerBlob;
  final double baseRadius;
  final double ampScale;
  final Color blobColor;

  _VoiceBlobPainter({
    required this.outerBlob,
    required this.innerBlob,
    required this.baseRadius,
    required this.ampScale,
    required this.blobColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    outerBlob.draw(canvas, center, baseRadius + 2, ampScale, blobColor);
    innerBlob.draw(canvas, center, baseRadius - 1, ampScale * 0.92, blobColor);
  }

  @override
  bool shouldRepaint(covariant _VoiceBlobPainter oldDelegate) => true;
}
