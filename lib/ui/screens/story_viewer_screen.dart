import 'dart:async';
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/constants.dart';
import '../../providers/auth_provider.dart';
import '../../services/api_service.dart';
import '../theme.dart';
import '../widgets/avatar_widget.dart';
import '../widgets/badges.dart';

/// Smooth Telegram-style scale + fade route for opening & closing stories.
class TelegramStoryRoute<T> extends PageRouteBuilder<T> {
  TelegramStoryRoute({required WidgetBuilder builder})
      : super(
          opaque: false,
          barrierColor: Colors.black54,
          transitionDuration: const Duration(milliseconds: 320),
          reverseTransitionDuration: const Duration(milliseconds: 260),
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            final scaleAnim = Tween<double>(begin: 0.86, end: 1.0).animate(curved);
            final fadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
              CurvedAnimation(
                parent: animation,
                curve: const Interval(0.0, 0.65, curve: Curves.easeOut),
                reverseCurve: Curves.easeIn,
              ),
            );
            return FadeTransition(
              opacity: fadeAnim,
              child: ScaleTransition(
                scale: scaleAnim,
                child: child,
              ),
            );
          },
        );
}

class StoryViewerScreen extends StatefulWidget {
  final List<Map<String, dynamic>> stories;
  final String userName;
  final String userAvatar;
  final String verification;

  const StoryViewerScreen({
    super.key,
    required this.stories,
    required this.userName,
    required this.userAvatar,
    this.verification = 'none',
  });

  @override
  State<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends State<StoryViewerScreen>
    with TickerProviderStateMixin {
  late List<Map<String, dynamic>> _stories;
  int _currentIndex = 0;
  late AnimationController _progressController;
  late AnimationController _snapBackController;
  double _dragY = 0.0;
  double _snapStartY = 0.0;

  @override
  void initState() {
    super.initState();
    _stories = List<Map<String, dynamic>>.from(widget.stories);
    _progressController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _nextStory();
        }
      });
    _snapBackController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        setState(() {
          _dragY = _snapStartY * (1.0 - Curves.easeOutCubic.transform(_snapBackController.value));
        });
      });
    _startCurrent();
  }

  void _startCurrent() {
    _progressController.forward(from: 0.0);
  }

  void _nextStory() {
    if (!mounted) return;
    if (_currentIndex + 1 < _stories.length) {
      setState(() => _currentIndex++);
      _startCurrent();
    } else {
      Navigator.of(context).pop();
    }
  }

  void _prevStory() {
    if (!mounted) return;
    if (_currentIndex > 0) {
      setState(() => _currentIndex--);
    }
    _startCurrent();
  }

  Future<void> _deleteCurrent() async {
    _progressController.stop();
    final story = _stories[_currentIndex];
    final id = (story['id'] as num?)?.toInt() ?? 0;
    if (id <= 0) return;

    final ok = await ApiService.instance.deleteStory(id);
    if (!mounted) return;
    if (ok) {
      _stories.removeAt(_currentIndex);
      if (_stories.isEmpty) {
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          if (_currentIndex >= _stories.length) {
            _currentIndex = _stories.length - 1;
          }
        });
        _startCurrent();
      }
    } else {
      _progressController.forward();
    }
  }

  void _onVerticalDragStart(DragStartDetails details) {
    _snapBackController.stop();
    _progressController.stop();
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    final next = (_dragY + details.delta.dy).clamp(0.0, 420.0);
    setState(() => _dragY = next);
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final vel = details.primaryVelocity ?? 0.0;
    if (_dragY > 110.0 || vel > 420.0) {
      Navigator.of(context).pop();
    } else {
      _snapStartY = _dragY;
      _snapBackController.forward(from: 0.0);
      _progressController.forward();
    }
  }

  @override
  void dispose() {
    _progressController.dispose();
    _snapBackController.dispose();
    super.dispose();
  }

  String _formatAgo(String raw) {
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'только что';
    if (diff.inHours < 1) return '${diff.inMinutes} мин. назад';
    return '${diff.inHours} ч. назад';
  }

  @override
  Widget build(BuildContext context) {
    if (_stories.isEmpty) return const SizedBox.shrink();
    final story = _stories[_currentIndex];
    final mediaUrl = AppConstants.formatMediaUrl(story['media_url']?.toString());
    final caption = (story['caption'] ?? '').toString().trim();
    final storyUserId = (story['user_id'] as num?)?.toInt() ?? 0;
    final currentUserId = context.read<AuthProvider>().currentUser?.id ?? 0;
    final isOwn = storyUserId > 0 && storyUserId == currentUserId;
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    final dragProgress = (_dragY / 320.0).clamp(0.0, 1.0);
    final dragScale = 1.0 - dragProgress * 0.14;
    final bgOpacity = (1.0 - dragProgress * 0.75).clamp(0.2, 1.0);

    return GestureDetector(
      onVerticalDragStart: _onVerticalDragStart,
      onVerticalDragUpdate: _onVerticalDragUpdate,
      onVerticalDragEnd: _onVerticalDragEnd,
      child: Scaffold(
        backgroundColor: Colors.black.withOpacity(bgOpacity),
        body: Transform.translate(
          offset: Offset(0, _dragY),
          child: Transform.scale(
            scale: dragScale,
            child: Padding(
              padding: EdgeInsets.fromLTRB(4, topPad + 6, 4, bottomPad + 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(28),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Container(color: const Color(0xFF111114)),
                    CachedNetworkImage(
                      imageUrl: mediaUrl,
                      fit: BoxFit.cover,
                      placeholder: (_, __) => const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                      errorWidget: (_, __, ___) => const Center(
                        child: Icon(Icons.broken_image_rounded, color: Colors.white54, size: 48),
                      ),
                    ),

                    // Tap left/right zones
                    Row(
                      children: [
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: _prevStory,
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onTap: _nextStory,
                            onLongPressStart: (_) => _progressController.stop(),
                            onLongPressEnd: (_) => _progressController.forward(),
                          ),
                        ),
                      ],
                    ),

                    // Top gradient + progress bars + user info
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xAA000000), Colors.transparent],
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: List.generate(_stories.length, (i) {
                                return Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 2),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(999),
                                      child: SizedBox(
                                        height: 2.8,
                                        child: i < _currentIndex
                                            ? Container(color: Colors.white)
                                            : (i > _currentIndex
                                                ? Container(color: Colors.white30)
                                                : AnimatedBuilder(
                                                    animation: _progressController,
                                                    builder: (_, __) => LinearProgressIndicator(
                                                      value: _progressController.value,
                                                      backgroundColor: Colors.white30,
                                                      valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                                                    ),
                                                  )),
                                      ),
                                    ),
                                  ),
                                );
                              }),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                AvatarWidget(
                                  avatarUrl: widget.userAvatar,
                                  title: widget.userName,
                                  size: 36,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              widget.userName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                                fontFamily: AppTheme.fontDisplay,
                                              ),
                                            ),
                                          ),
                                          if (VerificationBadge.isVerified(widget.verification)) ...[
                                            const SizedBox(width: 4),
                                            VerificationBadge(
                                              verification: widget.verification,
                                              size: 15,
                                            ),
                                          ],
                                        ],
                                      ),
                                      Text(
                                        _formatAgo((story['created_at'] ?? '').toString()),
                                        style: TextStyle(
                                          color: Colors.white.withOpacity(0.75),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isOwn)
                                  IconButton(
                                    icon: const Icon(Icons.delete_outline_rounded, color: Colors.white),
                                    onPressed: _deleteCurrent,
                                  ),
                                IconButton(
                                  icon: const Icon(Icons.close_rounded, color: Colors.white),
                                  onPressed: () => Navigator.of(context).pop(),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Caption at bottom
                    if (caption.isNotEmpty)
                      Positioned(
                        left: 14,
                        right: 14,
                        bottom: 16,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0x66000000),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: const Color(0x22FFFFFF)),
                              ),
                              child: Text(
                                caption,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  height: 1.3,
                                  fontFamily: AppTheme.fontText,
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
      ),
    );
  }
}
