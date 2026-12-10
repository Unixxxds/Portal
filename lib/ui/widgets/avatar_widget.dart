import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../core/constants.dart';
import '../../services/story_cache_service.dart';
import '../theme.dart';

class AvatarWidget extends StatefulWidget {
  final String? avatarUrl;
  final String title;
  final double size;
  final bool isOnline;
  final bool isSaved;
  final bool isBot;
  final bool isChannel;
  final bool isGroup;
  final int? userId;
  final String verification;
  final bool showStoryRing;
  final bool preserveSize;
  final Color storyRingBackgroundColor;
  final VoidCallback? onStoryTap;

  const AvatarWidget({
    super.key,
    this.avatarUrl,
    required this.title,
    this.size = 52,
    this.isOnline = false,
    this.isSaved = false,
    this.isBot = false,
    this.isChannel = false,
    this.isGroup = false,
    this.userId,
    this.verification = 'none',
    this.showStoryRing = true,
    this.preserveSize = true,
    this.storyRingBackgroundColor = AppTheme.appBg,
    this.onStoryTap,
  });

  @override
  State<AvatarWidget> createState() => _AvatarWidgetState();
}

class _AvatarWidgetState extends State<AvatarWidget> {
  bool get _trackStories =>
      widget.showStoryRing &&
      widget.userId != null &&
      widget.userId! > 0 &&
      !widget.isGroup &&
      !widget.isChannel &&
      !widget.isSaved &&
      !widget.isBot;

  @override
  void initState() {
    super.initState();
    if (_trackStories) {
      StoryCacheService.instance.ensureLoaded(widget.userId!);
    }
  }

  @override
  void didUpdateWidget(covariant AvatarWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_trackStories && oldWidget.userId != widget.userId) {
      StoryCacheService.instance.ensureLoaded(widget.userId!);
    }
  }

  Color _getDeterministicColor(String text) {
    final colors = [
      const Color(0xFFE56555),
      const Color(0xFFF27438),
      const Color(0xFFE5884B),
      const Color(0xFF4FA04F),
      const Color(0xFF3399BB),
      const Color(0xFF4094EF),
      const Color(0xFF7562D8),
      const Color(0xFFC04AB4),
    ];
    if (text.isEmpty) return colors[0];
    final hash = text.codeUnits.fold(0, (acc, val) => acc + val);
    return colors[hash % colors.length];
  }

  String _getInitials(String text) {
    final parts = text.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts[0].isEmpty) return '?';
    if (parts.length >= 2 && parts[1].isNotEmpty) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return parts[0][0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    if (!_trackStories) {
      return _buildFrame(_buildCircle(widget.size));
    }

    return ListenableBuilder(
      listenable: StoryCacheService.instance,
      builder: (context, _) {
        final uid = widget.userId!;
        final hasStories = StoryCacheService.instance.hasStories(uid);
        if (!hasStories) {
          return _buildFrame(_buildCircle(widget.size));
        }

        final double ringWidth = widget.size >= 70
            ? 3.0
            : (widget.size >= 40 ? 2.2 : 1.7);
        final double gapWidth = widget.size >= 70
            ? 2.5
            : (widget.size >= 40 ? 1.8 : 1.3);
        final double innerSize = widget.preserveSize
            ? (widget.size - 2 * (ringWidth + gapWidth)).clamp(12.0, widget.size)
            : widget.size;

        return _buildFrame(
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (widget.onStoryTap != null) {
                widget.onStoryTap!();
              } else {
                StoryCacheService.instance.openUserStories(
                  context,
                  userId: uid,
                  userName: widget.title,
                  userAvatar: widget.avatarUrl ?? '',
                  verification: widget.verification,
                );
              }
            },
            child: Container(
              padding: EdgeInsets.all(ringWidth),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.bottomLeft,
                  end: Alignment.topRight,
                  colors: [
                    Color(0xFF2979FF),
                    Color(0xFF00C6FF),
                    Color(0xFF34E89E),
                    Color(0xFF2CE668),
                  ],
                ),
              ),
              child: Container(
                padding: EdgeInsets.all(gapWidth),
                decoration: BoxDecoration(
                  color: widget.storyRingBackgroundColor,
                  shape: BoxShape.circle,
                ),
                child: _buildCircle(innerSize),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildCircle(double circleSize) {
    // 1. Saved Messages special avatar (Graphite #191919 with white bookmark)
    final checkSaved = widget.isSaved ||
        widget.title.toLowerCase() == 'избранное' ||
        widget.title.toLowerCase().contains('сохранен');
    if (checkSaved) {
      return Container(
        width: circleSize,
        height: circleSize,
        decoration: const BoxDecoration(
          color: Color(0xFF191919),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Icon(
            Icons.bookmark_rounded,
            color: Colors.white,
            size: circleSize * 0.52,
          ),
        ),
      );
    }

    // 2. Portal Official service avatar (local asset)
    if (widget.avatarUrl == 'asset:lib/assets/portal.png') {
      return Container(
        width: circleSize,
        height: circleSize,
        decoration: const BoxDecoration(
          color: Color(0xFF191919),
          shape: BoxShape.circle,
        ),
        child: ClipOval(
          child: Image.asset(
            'lib/assets/portal.png',
            width: circleSize,
            height: circleSize,
            fit: BoxFit.cover,
          ),
        ),
      );
    }

    // 2.1 Portal Official channel special avatar
    final fullUrl = AppConstants.formatMediaUrl(widget.avatarUrl);
    final hasValidUrl = fullUrl.isNotEmpty;
    if (!hasValidUrl && widget.title.toLowerCase().contains('portal')) {
      return Container(
        width: circleSize,
        height: circleSize,
        decoration: const BoxDecoration(
          color: Color(0xFF191919),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Icon(
            Icons.door_sliding_outlined,
            color: Colors.white,
            size: circleSize * 0.54,
          ),
        ),
      );
    }

    // 3. Channel avatar if no image
    final checkChannel = widget.isChannel || widget.title.toLowerCase().contains('канал');

    if (!hasValidUrl && checkChannel) {
      return Container(
        width: circleSize,
        height: circleSize,
        decoration: const BoxDecoration(
          color: Color(0xFF191919),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Icon(
            Icons.campaign_outlined,
            color: const Color(0xFFE5E7EB),
            size: circleSize * 0.54,
          ),
        ),
      );
    }

    // 4. Bot avatar (Shield VPN, ChatGPT) if no image
    final checkBot = widget.isBot ||
        widget.title.toLowerCase().contains('bot') ||
        widget.title.toLowerCase().contains('gpt') ||
        widget.title.toLowerCase().contains('vpn');

    if (!hasValidUrl && checkBot) {
      return Container(
        width: circleSize,
        height: circleSize,
        decoration: const BoxDecoration(
          color: Color(0xFF191919),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Icon(
            Icons.smart_toy_outlined,
            color: const Color(0xFFE5E7EB),
            size: circleSize * 0.54,
          ),
        ),
      );
    }

    // 5. User Avatar with image or initials
    return Container(
      width: circleSize,
      height: circleSize,
      decoration: BoxDecoration(
        color: hasValidUrl ? const Color(0xFF191919) : _getDeterministicColor(widget.title),
        shape: BoxShape.circle,
      ),
      child: ClipOval(
        child: hasValidUrl
            ? CachedNetworkImage(
                imageUrl: fullUrl,
                fit: BoxFit.cover,
                memCacheWidth: (circleSize * 2.5).round().clamp(60, 400),
                memCacheHeight: (circleSize * 2.5).round().clamp(60, 400),
                placeholder: (context, url) => Center(
                  child: Text(
                    _getInitials(widget.title),
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: circleSize * 0.38,
                    ),
                  ),
                ),
                errorWidget: (context, url, error) => Center(
                  child: Text(
                    _getInitials(widget.title),
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: circleSize * 0.38,
                    ),
                  ),
                ),
              )
            : Center(
                child: Text(
                  _getInitials(widget.title),
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: circleSize * 0.38,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildFrame(Widget content) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        content,
        if (widget.isOnline &&
            !widget.isGroup &&
            !widget.isChannel &&
            !widget.isSaved &&
            !widget.isBot)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: widget.size * 0.28,
              height: widget.size * 0.28,
              decoration: BoxDecoration(
                color: AppTheme.statusOnline,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppTheme.appBg,
                  width: 2.2,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
