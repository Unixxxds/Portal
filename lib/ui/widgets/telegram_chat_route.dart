import 'dart:math' as math;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Interactive swipe-to-back wrapper that drives a [ModalRoute]'s animation
/// controller smoothly from left-to-right drags, both from anywhere on screens
/// without competing horizontal gestures and reliably from a 44px left-edge zone.
class TelegramSwipeBackWrapper extends StatefulWidget {
  final ModalRoute<dynamic> route;
  final AnimationController? controller;
  final Widget child;

  const TelegramSwipeBackWrapper({
    super.key,
    required this.route,
    required this.controller,
    required this.child,
  });

  @override
  State<TelegramSwipeBackWrapper> createState() => _TelegramSwipeBackWrapperState();
}

class _TelegramSwipeBackWrapperState extends State<TelegramSwipeBackWrapper> {
  bool _isDragging = false;

  bool get _canSwipe {
    return widget.controller != null &&
        widget.route.isCurrent &&
        !widget.route.isFirst &&
        widget.route.popDisposition != RoutePopDisposition.doNotPop;
  }

  void _handleDragStart(DragStartDetails details) {
    _isDragging = false;
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (widget.controller == null) return;
    final primaryDelta = details.primaryDelta ?? 0.0;
    if (!_isDragging) {
      if (!_canSwipe || primaryDelta <= 0.5) return;
      _isDragging = true;
      widget.route.navigator?.didStartUserGesture();
    }
    final width = context.size?.width ?? MediaQuery.of(context).size.width;
    if (width <= 0) return;
    final delta = primaryDelta / width;
    widget.controller!.value = (widget.controller!.value - delta).clamp(0.0, 1.0);
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!_isDragging || widget.controller == null) return;
    _isDragging = false;

    final controller = widget.controller!;
    final navigator = widget.route.navigator;
    final velocity = details.primaryVelocity ?? 0.0;

    final bool shouldPop = velocity > 320.0 ||
        (velocity >= -150.0 && controller.value < 0.62);

    if (shouldPop) {
      final int ms = math.max(110, (controller.value * 240).round());
      controller
          .animateTo(
            0.0,
            duration: Duration(milliseconds: ms),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
        navigator?.didStopUserGesture();
        if (navigator != null && navigator.canPop() && widget.route.isCurrent) {
          navigator.pop();
        }
      });
    } else {
      final double remaining = 1.0 - controller.value;
      final int ms = math.max(120, (remaining * 260).round());
      controller
          .animateTo(
            1.0,
            duration: Duration(milliseconds: ms),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
        navigator?.didStopUserGesture();
      });
    }
  }

  void _handleDragCancel() {
    if (!_isDragging || widget.controller == null) return;
    _isDragging = false;
    final controller = widget.controller!;
    final navigator = widget.route.navigator;
    controller
        .animateTo(
          1.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
      navigator?.didStopUserGesture();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragStart: _handleDragStart,
          onHorizontalDragUpdate: _handleDragUpdate,
          onHorizontalDragEnd: _handleDragEnd,
          onHorizontalDragCancel: _handleDragCancel,
          child: widget.child,
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 44,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: _handleDragStart,
            onHorizontalDragUpdate: _handleDragUpdate,
            onHorizontalDragEnd: _handleDragEnd,
            onHorizontalDragCancel: _handleDragCancel,
          ),
        ),
      ],
    );
  }
}

/// Smooth Telegram-style page route for opening regular chats and channels.
///
/// Features:
/// - Snappy 290ms cubic transition matching Telegram iOS / Android
/// - Distinct physical left-edge drop shadow cast onto the underlying chat list
/// - Parallax shift and subtle dimming on secondary navigation
/// - Interactive swipe-to-back gesture support
class TelegramChatRoute<T> extends CupertinoPageRoute<T> {
  TelegramChatRoute({
    required super.builder,
    super.settings,
    super.maintainState = true,
    super.fullscreenDialog = false,
  });

  @override
  Duration get transitionDuration => const Duration(milliseconds: 290);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 260);

  @override
  bool get popGestureEnabled => false;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Parallax shift when another screen (e.g. Profile) is pushed on top of this chat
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

    // Primary entry/exit transition: linear during user gesture, cubic otherwise
    final bool isGesture = navigator?.userGestureInProgress ?? false;
    final primarySlideAnim = Tween<Offset>(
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

    // Shadow on the left edge of the opening/closing screen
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
                position: primarySlideAnim,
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
