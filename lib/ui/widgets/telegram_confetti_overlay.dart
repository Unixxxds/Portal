import 'dart:math' as math;
import 'package:flutter/material.dart';

class TelegramConfettiOverlay extends StatefulWidget {
  final VoidCallback? onCompleted;

  const TelegramConfettiOverlay({super.key, this.onCompleted});

  @override
  State<TelegramConfettiOverlay> createState() => _TelegramConfettiOverlayState();
}

class _TelegramConfettiOverlayState extends State<TelegramConfettiOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_ConfettiPiece> _pieces;

  static const _colors = [
    Color(0xFFFF3B30),
    Color(0xFFFF9500),
    Color(0xFFFFCC00),
    Color(0xFF34C759),
    Color(0xFF00C7BE),
    Color(0xFF0A84FF),
    Color(0xFFAF52DE),
    Color(0xFFFF2D55),
  ];

  @override
  void initState() {
    super.initState();
    final rng = math.Random();
    _pieces = List.generate(72, (i) {
      final angle = -math.pi / 2 + (rng.nextDouble() - 0.5) * math.pi * 1.1;
      final speed = 260.0 + rng.nextDouble() * 440.0;
      return _ConfettiPiece(
        startX: 0.2 + rng.nextDouble() * 0.6,
        startY: 0.38 + rng.nextDouble() * 0.16,
        vx: math.cos(angle) * speed,
        vy: math.sin(angle) * speed - 120.0,
        rotation: rng.nextDouble() * math.pi * 2,
        rotSpeed: (rng.nextDouble() - 0.5) * 14.0,
        width: 6.0 + rng.nextDouble() * 6.0,
        height: 4.0 + rng.nextDouble() * 5.0,
        color: _colors[i % _colors.length],
        isCircle: i % 5 == 0,
      );
    });

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onCompleted?.call();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return CustomPaint(
            painter: _ConfettiPainter(
              progress: _controller.value,
              pieces: _pieces,
            ),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _ConfettiPiece {
  final double startX;
  final double startY;
  final double vx;
  final double vy;
  final double rotation;
  final double rotSpeed;
  final double width;
  final double height;
  final Color color;
  final bool isCircle;

  const _ConfettiPiece({
    required this.startX,
    required this.startY,
    required this.vx,
    required this.vy,
    required this.rotation,
    required this.rotSpeed,
    required this.width,
    required this.height,
    required this.color,
    required this.isCircle,
  });
}

class _ConfettiPainter extends CustomPainter {
  final double progress;
  final List<_ConfettiPiece> pieces;

  const _ConfettiPainter({required this.progress, required this.pieces});

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress * 2.2; // seconds
    const gravity = 520.0;
    final fade = progress > 0.72 ? (1.0 - (progress - 0.72) / 0.28).clamp(0.0, 1.0) : 1.0;

    for (final p in pieces) {
      final x = p.startX * size.width + p.vx * t * 0.75;
      final y = p.startY * size.height + p.vy * t + 0.5 * gravity * t * t;
      if (y > size.height + 30) continue;

      final paint = Paint()..color = p.color.withOpacity(fade);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p.rotation + p.rotSpeed * t);
      if (p.isCircle) {
        canvas.drawCircle(Offset.zero, p.width * 0.45, paint);
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: Offset.zero, width: p.width, height: p.height),
            const Radius.circular(1.5),
          ),
          paint,
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
