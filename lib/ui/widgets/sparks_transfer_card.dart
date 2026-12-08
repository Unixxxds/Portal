import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import '../theme.dart';
import 'sparks_balance_card.dart';

class SparksTransferCard extends StatelessWidget {
  final int amount;
  final String senderName;
  final String recipientName;
  final String walletAddress;
  final bool isMe;

  const SparksTransferCard({
    super.key,
    required this.amount,
    required this.senderName,
    required this.recipientName,
    required this.walletAddress,
    required this.isMe,
  });

  List<String> _splitAddressLines(String address) {
    final clean = address.trim();
    if (clean.isEmpty) return const ['', ''];
    final mid = (clean.length / 2).ceil();
    return [
      _groupChunks(clean.substring(0, mid)),
      _groupChunks(clean.substring(mid)),
    ];
  }

  String _groupChunks(String s) {
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && i % 4 == 0 && s[i] != '_' && s[i - 1] != '_') {
        buf.write(' ');
      }
      buf.write(s[i]);
    }
    return buf.toString();
  }

  @override
  Widget build(BuildContext context) {
    final formattedAmount = SparksBalancePill.formatSparks(amount);
    final usdStr = (amount * 0.0060).toStringAsFixed(2);
    final cleanRecipient =
        recipientName.trim().isNotEmpty ? recipientName.trim() : 'Пользователь';
    final cleanSender =
        senderName.trim().isNotEmpty ? senderName.trim() : 'Пользователь';
    final addrLines = _splitAddressLines(walletAddress);

    final topText = isMe
        ? 'Вы отправили $cleanRecipient $formattedAmount SPARKS (\$$usdStr)'
        : '$cleanSender отправил(а) вам $formattedAmount SPARKS (\$$usdStr)';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Top pill above card
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0x8A171C24),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: const Color(0x1FFFFFFF), width: 0.6),
          ),
          child: Text(
            topText,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: AppTheme.fontText,
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: Color(0xEBF4F7FA),
            ),
          ),
        ),

        // Metallic transfer card
        GestureDetector(
          onTap: () {
            if (walletAddress.trim().isEmpty) return;
            HapticFeedback.selectionClick();
            Clipboard.setData(ClipboardData(text: walletAddress.trim()));
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                behavior: SnackBarBehavior.floating,
                backgroundColor: Color(0xFF1F2934),
                content: Text(
                  'Адрес кошелька скопирован',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            );
          },
          child: Container(
            width: 282,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(
                begin: Alignment(-0.9, -0.9),
                end: Alignment(0.9, 0.9),
                colors: [
                  Color(0xFF6B7077),
                  Color(0xFF565A61),
                  Color(0xFF43474D),
                ],
                stops: [0.0, 0.5, 1.0],
              ),
              border: Border.all(color: const Color(0x40FFFFFF), width: 0.9),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x55000000),
                  blurRadius: 20,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Stack(
                children: [
                  // Conical metallic sheen
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: SweepGradient(
                          center: Alignment.center,
                          colors: [
                            Color(0x18FFFFFF),
                            Color(0x00000000),
                            Color(0x22FFFFFF),
                            Color(0x00000000),
                            Color(0x18FFFFFF),
                          ],
                          stops: [0.0, 0.25, 0.5, 0.75, 1.0],
                        ),
                      ),
                    ),
                  ),

                  // Subtle repeating emblem watermark
                  Positioned.fill(
                    child: Opacity(
                      opacity: 0.14,
                      child: CustomPaint(
                        painter: _TransferCardWatermarkPainter(),
                      ),
                    ),
                  ),

                  // Main centered content
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 70,
                          height: 70,
                          child: Lottie.asset(
                            'lib/assets/sparks.json',
                            fit: BoxFit.contain,
                            repeat: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              isMe ? '-$formattedAmount' : '+$formattedAmount',
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'SPARKS',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                                color: Color(0xB3FFFFFF),
                                letterSpacing: -0.2,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          cleanRecipient.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.7,
                            color: Color(0xE6FFFFFF),
                          ),
                        ),
                        if (walletAddress.trim().isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            '${addrLines[0]}\n${addrLines[1]}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              height: 1.35,
                              color: Color(0xB3101418),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Top-right green corner ribbon "отправлено"
                  Positioned(
                    top: 15,
                    right: -30,
                    child: Transform.rotate(
                      angle: math.pi / 4,
                      child: Container(
                        width: 112,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xFF19D440), Color(0xFF0BB832)],
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Color(0x40000000),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                        child: const Text(
                          'отправлено',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                            letterSpacing: 0.1,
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
      ],
    );
  }
}

class _TransferCardWatermarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF1D2024)
      ..style = PaintingStyle.fill;

    const tileW = 80.0;
    const tileH = 60.0;

    for (double y = -16; y < size.height + tileH; y += tileH) {
      for (double x = -16; x < size.width + tileW; x += tileW) {
        _drawDiamond(canvas, Offset(x + 20, y + 20), paint);
        _drawDiamond(canvas, Offset(x + 60, y + 50), paint);
      }
    }
  }

  void _drawDiamond(Canvas canvas, Offset center, Paint paint) {
    final cx = center.dx;
    final cy = center.dy;
    final path = Path()
      ..moveTo(cx, cy - 8)
      ..lineTo(cx + 8, cy)
      ..lineTo(cx, cy + 8)
      ..lineTo(cx - 8, cy)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

