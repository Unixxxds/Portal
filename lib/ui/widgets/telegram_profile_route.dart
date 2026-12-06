import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'telegram_chat_route.dart';

/// Smooth Telegram-style page route for opening user and channel profiles.
/// Includes smooth slide, shadow, parallax, and interactive swipe-to-back support.
class TelegramProfileRoute<T> extends CupertinoPageRoute<T> {
  TelegramProfileRoute({
    required super.builder,
    super.settings,
  });

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final bool isGesture = navigator?.userGestureInProgress ?? false;

    final secondarySlideAnim = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.20, 0.0),
    ).animate(CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    ));

    final secondaryDimAnim = Tween<double>(
      begin: 0.0,
      end: 0.20,
    ).animate(secondaryAnimation);

    final slideAnim = Tween<Offset>(
      begin: const Offset(1.0, 0.0),
      end: Offset.zero,
    ).animate(
      isGesture
          ? animation
          : CurvedAnimation(
              parent: animation,
              curve: const Cubic(0.2, 0.0, 0.0, 1.0),
              reverseCurve: Curves.easeOutCubic,
            ),
    );

    final shadowAnim = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: animation,
      curve: const Interval(0.0, 0.6, curve: Curves.easeOut),
    ));

    return AnimatedBuilder(
      animation: secondaryAnimation,
      builder: (context, _) {
        return SlideTransition(
          position: secondarySlideAnim,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              SlideTransition(
                position: slideAnim,
                child: AnimatedBuilder(
                  animation: shadowAnim,
                  builder: (context, innerChild) {
                    return Container(
                      decoration: BoxDecoration(
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.35 * shadowAnim.value),
                            blurRadius: 20.0,
                            spreadRadius: 2.0,
                            offset: const Offset(-6, 0),
                          ),
                        ],
                      ),
                      child: innerChild,
                    );
                  },
                  child: TelegramSwipeBackWrapper(
                    route: this,
                    controller: controller,
                    child: child,
                  ),
                ),
              ),
              if (secondaryDimAnim.value > 0.0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      color: Colors.black.withOpacity(secondaryDimAnim.value),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
