import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/global_voice_player_service.dart';
import '../theme.dart';

class GlobalVoiceTopBanner extends StatefulWidget {
  const GlobalVoiceTopBanner({super.key});

  @override
  State<GlobalVoiceTopBanner> createState() => _GlobalVoiceTopBannerState();
}

class _GlobalVoiceTopBannerState extends State<GlobalVoiceTopBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late final Animation<double> _sizeAnim;
  late final Animation<double> _fadeAnim;
  late final Animation<Offset> _slideAnim;

  String _lastSenderName = '';
  double _lastProgress = 0.0;
  double _lastRate = 1.0;
  bool _lastIsPlaying = false;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      reverseDuration: const Duration(milliseconds: 220),
    );
    final curved = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _sizeAnim = curved;
    _fadeAnim = curved;
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, -0.3),
      end: Offset.zero,
    ).animate(curved);

    final voice = GlobalVoicePlayerService.instance;
    if (voice.hasActiveVoice) {
      _syncSnapshot(voice);
      _animController.value = 1.0;
    }
    voice.addListener(_onVoiceChanged);
  }

  void _syncSnapshot(GlobalVoicePlayerService voice) {
    _lastSenderName = voice.senderName;
    _lastProgress = voice.progress;
    _lastRate = voice.playbackRate;
    _lastIsPlaying = voice.isPlaying;
  }

  void _onVoiceChanged() {
    if (!mounted) return;
    final voice = GlobalVoicePlayerService.instance;
    if (voice.hasActiveVoice) {
      _syncSnapshot(voice);
      if (_animController.status != AnimationStatus.forward &&
          _animController.status != AnimationStatus.completed) {
        _animController.forward();
      }
    } else {
      if (_animController.status != AnimationStatus.reverse &&
          _animController.status != AnimationStatus.dismissed) {
        _animController.reverse();
      }
    }
    setState(() {});
  }

  @override
  void dispose() {
    GlobalVoicePlayerService.instance.removeListener(_onVoiceChanged);
    _animController.dispose();
    super.dispose();
  }

  String _formatRate(double rate) {
    if (rate >= 1.9) return '2X';
    if (rate >= 1.4) return '1,5X';
    return '1X';
  }

  @override
  Widget build(BuildContext context) {
    final voice = GlobalVoicePlayerService.instance;
    final isVisible = voice.hasActiveVoice || !_animController.isDismissed;
    if (!isVisible) return const SizedBox.shrink();

    final senderName = voice.hasActiveVoice ? voice.senderName : _lastSenderName;
    final isPlaying = voice.hasActiveVoice ? voice.isPlaying : _lastIsPlaying;
    final isLoading = voice.hasActiveVoice && voice.isLoading;
    final rate = voice.hasActiveVoice ? voice.playbackRate : _lastRate;
    final progress = voice.hasActiveVoice ? voice.progress : _lastProgress;

    return SizeTransition(
      sizeFactor: _sizeAnim,
      axisAlignment: -1.0,
      child: FadeTransition(
        opacity: _fadeAnim,
        child: SlideTransition(
          position: _slideAnim,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xBA1E1F24),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.12),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: 46,
                      child: Row(
                        children: [
                          // Left: Pause / Play
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              voice.togglePlayPause();
                            },
                            behavior: HitTestBehavior.opaque,
                            child: SizedBox(
                              width: 48,
                              height: 46,
                              child: Center(
                                child: isLoading
                                    ? const SizedBox(
                                        width: 17,
                                        height: 17,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.0,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Icon(
                                        isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 24,
                                      ),
                              ),
                            ),
                          ),

                          // Center: Sender name + "Голосовое сообщение"
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Text(
                                  senderName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                    height: 1.15,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 1),
                                const Text(
                                  'Голосовое сообщение',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontText,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w400,
                                    color: Color(0xFF9A9AA0),
                                    height: 1.15,
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Right: Speed selector (1X -> 1,5X -> 2X) + Close (X)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  voice.cyclePlaybackRate();
                                },
                                behavior: HitTestBehavior.opaque,
                                child: Container(
                                  height: 36,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  alignment: Alignment.center,
                                  child: CustomPaint(
                                    painter: _DashedRatePainter(
                                      color: const Color(0xFF9A9AA0),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 2.5,
                                      ),
                                      child: AnimatedSwitcher(
                                        duration:
                                            const Duration(milliseconds: 160),
                                        child: Text(
                                          _formatRate(rate),
                                          key: ValueKey(_formatRate(rate)),
                                          style: const TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFFAEAEB2),
                                            letterSpacing: 0.2,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  voice.stopAndClear();
                                },
                                behavior: HitTestBehavior.opaque,
                                child: const SizedBox(
                                  width: 42,
                                  height: 46,
                                  child: Center(
                                    child: Icon(
                                      Icons.close_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Neat white timeline at bottom
                    SizedBox(
                      height: 2.2,
                      width: double.infinity,
                      child: Stack(
                        children: [
                          Container(
                            color: Colors.white.withOpacity(0.12),
                          ),
                          FractionallySizedBox(
                            widthFactor: progress,
                            alignment: Alignment.centerLeft,
                            child: Container(
                              color: Colors.white,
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
    );
  }
}

class _DashedRatePainter extends CustomPainter {
  final Color color;
  _DashedRatePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withOpacity(0.75)
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round;

    const dashWidth = 4.0;
    const dashGap = 3.0;
    double x = 0;
    while (x < size.width) {
      final endX = (x + dashWidth).clamp(0.0, size.width);
      canvas.drawLine(Offset(x, 0), Offset(endX, 0), paint);
      canvas.drawLine(Offset(x, size.height), Offset(endX, size.height), paint);
      x += dashWidth + dashGap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRatePainter oldDelegate) =>
      oldDelegate.color != color;
}
