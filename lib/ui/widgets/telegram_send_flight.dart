import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../theme.dart';
import 'telegram_bubble.dart';

/// Measured 1:1 Telegram iOS spring parameters from 60fps reference tracking.
class TelegramSpringConstants {
  static const double chatK = 310.0;
  static const double chatC = 33.1;

  static const double bubbleXK = 335.0;
  static const double bubbleXC = 34.8;
}

class SpringChannel {
  double val;
  double vel;

  SpringChannel(this.val, [this.vel = 0.0]);

  /// Sub-stepped semi-implicit spring integrator (100% frame-rate independent).
  void step(double target, double k, double c, double dt) {
    const double maxStep = 1.0 / 240.0;
    double remaining = math.min(dt, 0.05);
    while (remaining > 0) {
      final double h = math.min(remaining, maxStep);
      final double force = -k * (val - target) - c * vel;
      vel += force * h;
      val += vel * h;
      remaining -= h;
    }
  }
}

double telegramSmoothstep(double edge0, double edge1, double x) {
  final double t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

class FlyingMessageState {
  final String flightId;
  final String text;
  final String timeStr;
  final TextStyle textStyle;

  int? boundMsgId;
  double elapsed = 0.0;
  bool isLocalAcked = false;

  // Settled target geometry in screen coordinates (with chatPushY removed)
  final double targetLeft;
  final double targetRight;
  double targetTop;
  final double targetHeight;

  // Fixed final size (no width/height stretching); smooth X & Y spring flight
  late final SpringChannel bLeft;
  late final SpringChannel bTop;

  FlyingMessageState({
    required this.flightId,
    required this.text,
    required this.timeStr,
    required Rect originPillRect,
    required Offset originTextPos,
    required this.textStyle,
    required Rect settledBubbleRect,
  })  : targetLeft = settledBubbleRect.left,
        targetRight = settledBubbleRect.right,
        targetTop = settledBubbleRect.top,
        targetHeight = settledBubbleRect.height {
    // Keep exact final bubble width & height from frame 0 (no stretching),
    // starting slightly offset from the right of the input bar and rising smoothly.
    final double startLeft = (targetLeft - 10.0).clamp(
      originPillRect.left,
      targetLeft,
    );
    final double startTop = originPillRect.top;

    bLeft = SpringChannel(startLeft, 0.0);
    bTop = SpringChannel(startTop, 0.0);
  }

  void shiftTargetUp(double deltaY) {
    targetTop -= deltaY;
  }

  void step(double dt) {
    elapsed += dt;
    if (elapsed >= 0.18) {
      isLocalAcked = true;
    }
    bLeft.step(targetLeft, TelegramSpringConstants.bubbleXK, TelegramSpringConstants.bubbleXC, dt);
    bTop.step(targetTop, TelegramSpringConstants.chatK, TelegramSpringConstants.chatC, dt);
  }

  bool isSettled(bool chatPushActive) {
    if (elapsed > 0.65) return true;
    return elapsed > 0.22 &&
        (bTop.val - targetTop).abs() < 0.25 &&
        (bLeft.val - targetLeft).abs() < 0.25 &&
        bTop.vel.abs() < 0.9 &&
        !chatPushActive;
  }
}

class TelegramFlyingMessagesLayer extends StatelessWidget {
  final List<FlyingMessageState> flights;
  final ValueListenable<int> tickListenable;

  const TelegramFlyingMessagesLayer({
    super.key,
    required this.flights,
    required this.tickListenable,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: tickListenable,
      builder: (context, _, __) {
        if (flights.isEmpty) return const SizedBox.shrink();
        return IgnorePointer(
          child: Stack(
            children: flights.map(_buildFlightItem).toList(),
          ),
        );
      },
    );
  }

  Widget _buildFlightItem(FlyingMessageState f) {
    final tMs = f.elapsed * 1000.0;

    // Rapid smooth materialization (10ms -> 75ms)
    final bgAlpha = telegramSmoothstep(10.0, 75.0, tMs);

    final double width = math.max(36.0, f.targetRight - f.targetLeft);
    final double height = math.max(36.0, f.targetHeight);

    return Positioned(
      left: f.bLeft.val,
      top: f.bTop.val,
      width: width,
      height: height,
      child: Opacity(
        opacity: bgAlpha,
        child: TelegramBubble(
          isMe: true,
          color: TelegramBubble.defaultOutgoingColor,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: Text(
                  f.text,
                  softWrap: true,
                  overflow: TextOverflow.fade,
                  style: f.textStyle.copyWith(
                    color: Colors.white,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 1.0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      f.timeStr,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontText,
                        fontSize: 11.5,
                        color: Color(0xB8FFFFFF),
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(width: 3.5),
                    SizedBox(
                      width: 15,
                      height: 15,
                      child: Center(
                        child: f.isLocalAcked
                            ? const Icon(
                                Icons.check_rounded,
                                size: 14.5,
                                color: Color(0xB8FFFFFF),
                              )
                            : const SizedBox(
                                width: 10,
                                height: 10,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.4,
                                  color: Color(0xB8FFFFFF),
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
