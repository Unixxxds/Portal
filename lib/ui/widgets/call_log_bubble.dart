import 'package:flutter/material.dart';
import '../theme.dart';

class CallLogBubble extends StatelessWidget {
  final bool isMe;
  final String status;
  final int durationSeconds;
  final String timeStr;
  final VoidCallback? onCallBack;

  const CallLogBubble({
    super.key,
    required this.isMe,
    required this.status,
    required this.durationSeconds,
    required this.timeStr,
    this.onCallBack,
  });

  String _pluralSeconds(int n) {
    final mod10 = n % 10;
    final mod100 = n % 100;
    if (mod10 == 1 && mod100 != 11) return '$n секунда';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$n секунды';
    }
    return '$n секунд';
  }

  String _pluralMinutes(int n) {
    final mod10 = n % 10;
    final mod100 = n % 100;
    if (mod10 == 1 && mod100 != 11) return '$n минута';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$n минуты';
    }
    return '$n минут';
  }

  String _formatDuration(int totalSeconds) {
    if (totalSeconds <= 0) return '';
    if (totalSeconds < 60) {
      return _pluralSeconds(totalSeconds);
    }
    final mins = totalSeconds ~/ 60;
    final secs = totalSeconds % 60;
    if (secs == 0) {
      return _pluralMinutes(mins);
    }
    return '${_pluralMinutes(mins)} ${_pluralSeconds(secs)}';
  }

  @override
  Widget build(BuildContext context) {
    final bool isCompleted = durationSeconds > 0 || status == 'completed';
    final String title = isMe
        ? (isCompleted ? 'Исходящий звонок' : 'Отменённый звонок')
        : (isCompleted ? 'Входящий звонок' : 'Пропущенный звонок');

    final Color arrowColor = isCompleted
        ? const Color(0xFF34C759)
        : (isMe ? const Color(0xFFFF6B6B) : const Color(0xFFFF453A));

    final String durationText = isCompleted ? _formatDuration(durationSeconds) : '';
    final String subtitleText = durationText.isNotEmpty
        ? '$timeStr, $durationText'
        : timeStr;

    final Color bubbleColor = isMe
        ? const Color(0xFF565CE8)
        : const Color(0xFF1E1E22);

    return GestureDetector(
      onTap: onCallBack,
      child: Container(
        constraints: const BoxConstraints(minWidth: 208, maxWidth: 280),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: bubbleColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(18),
            topRight: const Radius.circular(18),
            bottomLeft: Radius.circular(isMe ? 18 : 6),
            bottomRight: Radius.circular(isMe ? 6 : 18),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isMe
                            ? Icons.call_made_rounded
                            : Icons.call_received_rounded,
                        size: 14,
                        color: arrowColor,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          subtitleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontText,
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: isMe
                                ? const Color(0xCCFFFFFF)
                                : const Color(0xFF9CA3AF),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Icon(
              Icons.call_outlined,
              size: 22,
              color: isMe ? Colors.white : const Color(0xFF4EA4F6),
            ),
          ],
        ),
      ),
    );
  }
}

